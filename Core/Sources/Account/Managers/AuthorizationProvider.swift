// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Autoconfiguration
import Foundation

/// Hands out an account's credential for signing in, refreshing an OAuth access token first when it has expired, is
/// about to, or was just rejected by a server.
///
/// Every sign-in asks for its credential here instead of reading the stored ``Account/authorization``, so a token
/// refreshed for one connection reaches the others. A connection can outlive its token, and "the client MAY request a
/// new access token for each connection to a resource server, but it SHOULD cache and reuse valid credentials"
/// ([RFC 7628, section 5](https://www.rfc-editor.org/rfc/rfc7628#section-5)): this keeps the stored token while it is
/// valid and refreshes it only when needed.
///
/// Concurrent requests for the same account share one refresh, so connections that find the token expired at the same
/// time make one request to the token endpoint, not one each.
///
/// thunderbird-android does the same in `RealOAuth2TokenProvider.getToken`, which every sign-in calls.
public actor AuthorizationProvider {
    /// The instance the app uses.
    public static let shared: AuthorizationProvider = AuthorizationProvider()

    /// How long before its expiry an access token is refreshed, so that it doesn't expire between being handed out
    /// and reaching the server. AppAuth, which thunderbird-android uses, uses the same 60 seconds.
    public static let refreshMargin: TimeInterval = 60

    /// Exchanges a refresh token for a new access token at the provider's token endpoint.
    typealias Refresh = @Sendable (_ configuration: OAuth2.Configuration, _ refreshToken: String) async throws -> TokenResponse

    /// - Parameters:
    ///   - now: The current time; injected by tests.
    ///   - refresh: Sends the refresh request; injected by tests. Defaults to `URLSession.shared`.
    init(now: @escaping @Sendable () -> Date = { Date() }, refresh: @escaping Refresh = AuthorizationProvider.sendRefresh) {
        self.now = now
        self.refresh = refresh
    }

    /// The credential to sign in to `account` with.
    ///
    /// Returns the stored credential unless it is an OAuth token that expires within ``refreshMargin``, or that a
    /// server rejected (see ``invalidate(_:for:)``). Such a token is refreshed, stored in the keychain and returned,
    /// along with the new refresh token if the server issued one. A credential that isn't OAuth, or an OAuth credential
    /// without a refresh token, is returned as stored.
    ///
    /// The credential can change while the refresh request is out: the user can sign out, delete the account or sign
    /// in again. A refresh only replaces the credential it started from, so it doesn't sign a user back in, leave a
    /// deleted account's tokens in the keychain, or overwrite newer tokens. When the stored credential has changed,
    /// that one is returned instead.
    ///
    /// - Parameter account: The account to sign in to.
    /// - Throws: An error from looking up the account's OAuth configuration, ``TokenError``, or a `DecodingError`
    ///   if the token endpoint's response isn't a valid token response.
    public func authorization(for account: Account) async throws -> Authorization {
        try await authorization(
            id: account.id,
            load: { account.authorization },
            configuration: {
                guard let configuration: OAuth2.Configuration = try await account.authConfig else {
                    throw URLError(.unsupportedURL)
                }
                return configuration
            },
            save: { authorization in
                var account: Account = account
                account.authorization = authorization
            }
        )
    }

    /// Record that a server rejected `token`, so that the next ``authorization(for:)`` for `account` refreshes it even
    /// if it hasn't expired.
    ///
    /// Only the rejected token is refreshed: if the stored token has changed by then, for example because another
    /// connection already refreshed it, the stored one is returned as is. The record is kept until a refresh succeeds,
    /// so a refresh that fails is tried again on the next request.
    ///
    /// thunderbird-android does the same in `RealOAuth2TokenProvider.invalidateToken`, which its IMAP connection calls
    /// whenever a server rejects a token.
    ///
    /// - Parameters:
    ///   - token: The access token a server rejected.
    ///   - account: The account it belongs to.
    public func invalidate(_ token: String, for account: Account) {
        invalidate(token, id: account.id)
    }

    /// ``invalidate(_:for:)`` by account identifier, for tests.
    func invalidate(_ token: String, id: UUID) {
        rejected[id] = token
    }

    /// ``authorization(for:)`` with its account's storage passed in, so tests can run it without a keychain.
    ///
    /// - Parameters:
    ///   - id: Identifies the account, so that concurrent requests for it share a refresh.
    ///   - load: Reads the account's stored credential: once to decide whether to refresh, and again when a refresh
    ///     comes back, to check that it hasn't changed in the meantime. A refreshed credential keeps its user.
    ///   - configuration: Looks up the account's OAuth configuration; only called to refresh.
    ///   - save: Stores a refreshed credential.
    func authorization(
        id: UUID,
        load: @escaping @Sendable () -> Authorization,
        configuration: @escaping @Sendable () async throws -> OAuth2.Configuration,
        save: @escaping @Sendable (Authorization) -> Void
    ) async throws -> Authorization {
        let stored: Authorization = load()
        guard case .oauth(let user, let token, let refreshToken) = stored, !refreshToken.value.isEmpty else {
            return stored  // Nothing to refresh
        }
        let isRejected: Bool = rejected[id] == token.value
        let expiresSoon: Bool = token.tokenExpiration.map { $0 <= now().addingTimeInterval(Self.refreshMargin) } ?? true
        guard isRejected || expiresSoon else {
            return stored
        }
        if let refreshing: Task<Authorization, Error> = refreshes[id] {
            return try await refreshing.value  // Another sign-in is already refreshing this account's token
        }
        let refreshing: Task<Authorization, Error> = Task { [refresh, now] in
            let response: TokenResponse = try await Self.refresh(
                using: refresh,
                configuration: try await configuration(),
                refreshToken: refreshToken.value
            )
            let authorization: Authorization = Authorization(
                user: user,  // The email address, as stored; not the server's username, which may be empty
                response: response,
                refreshToken: refreshToken.value,
                date: now()
            )
            // Signed out, deleted or signed in again during the request: keep that, and don't write over it
            let current: Authorization = load()
            guard current.refreshToken == refreshToken.value else {
                return current
            }
            save(authorization)
            return authorization
        }
        refreshes[id] = refreshing
        defer { refreshes[id] = nil }
        let authorization: Authorization = try await refreshing.value
        if rejected[id] == token.value {
            rejected[id] = nil  // Replaced; a failed refresh keeps it, so the next request tries again
        }
        return authorization
    }

    private let now: @Sendable () -> Date
    private let refresh: Refresh
    private var refreshes: [UUID: Task<Authorization, Error>] = [:]
    private var rejected: [UUID: String] = [:]  // Access token a server rejected, by account; see `invalidate`

    /// Send a refresh request, retrying only temporary failures (``TokenError/isTemporary``); a rejected refresh
    /// token is thrown at once.
    ///
    /// - Parameter attempts: The number of times to retry a temporary failure. Defaults to 2.
    private static func refresh(
        using refresh: Refresh,
        configuration: OAuth2.Configuration,
        refreshToken: String,
        retry attempts: Int = 2
    ) async throws -> TokenResponse {
        do {
            return try await refresh(configuration, refreshToken)
        } catch let error as TokenError where error.isTemporary && attempts > 0 {
            return try await Self.refresh(using: refresh, configuration: configuration, refreshToken: refreshToken, retry: attempts - 1)
        }
    }

    private static let sendRefresh: Refresh = { configuration, refreshToken in
        try await URLSession.shared.token(try .refreshToken(configuration, refreshToken: refreshToken))
    }
}
