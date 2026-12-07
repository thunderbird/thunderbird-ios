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
    /// Returns the stored credential unless it is an OAuth token that expires within ``refreshMargin``, or is the
    /// token in `rejected`. Such a token is refreshed, stored in the keychain and returned, along with the new refresh
    /// token if the server issued one. A credential that isn't OAuth, or an OAuth credential without a refresh token,
    /// is returned as stored.
    ///
    /// - Parameters:
    ///   - account: The account to sign in to.
    ///   - rejected: The access token a server just rejected, if any. It is refreshed even if it hasn't expired,
    ///     unless the stored token has already changed, for example because another connection refreshed it.
    /// - Throws: An error from looking up the account's OAuth configuration, ``TokenError``, or a `DecodingError`
    ///   if the token endpoint's response isn't a valid token response.
    public func authorization(for account: Account, rejected: String? = nil) async throws -> Authorization {
        try await authorization(
            id: account.id,
            stored: account.authorization,
            user: account.incomingServer?.username,
            rejected: rejected,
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

    /// ``authorization(for:rejected:)`` with its account's storage passed in, so tests can run it without a keychain.
    ///
    /// - Parameters:
    ///   - id: Identifies the account, so that concurrent requests for it share a refresh.
    ///   - stored: The account's stored credential.
    ///   - user: The user name to sign in as; `nil` keeps the stored credential's user.
    ///   - rejected: The access token a server just rejected, if any.
    ///   - configuration: Looks up the account's OAuth configuration; only called to refresh.
    ///   - save: Stores a refreshed credential.
    func authorization(
        id: UUID,
        stored: Authorization,
        user: String?,
        rejected: String?,
        configuration: @escaping @Sendable () async throws -> OAuth2.Configuration,
        save: @escaping @Sendable (Authorization) -> Void
    ) async throws -> Authorization {
        guard case .oauth(let storedUser, let token, let refreshToken) = stored, !refreshToken.value.isEmpty else {
            return stored  // Nothing to refresh
        }
        let isRejected: Bool = rejected != nil && rejected == token.value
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
                user: user ?? storedUser,
                response: response,
                refreshToken: refreshToken.value,
                date: now()
            )
            save(authorization)
            return authorization
        }
        refreshes[id] = refreshing
        defer { refreshes[id] = nil }
        return try await refreshing.value
    }

    private let now: @Sendable () -> Date
    private let refresh: Refresh
    private var refreshes: [UUID: Task<Authorization, Error>] = [:]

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
