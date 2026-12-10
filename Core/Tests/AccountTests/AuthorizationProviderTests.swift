// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Account
import Autoconfiguration
import Foundation
import Synchronization
import Testing

struct AuthorizationProviderTests {
    //Expect: Return the stored token without refreshing it.
    //Case: When it expires after the 60-second refresh margin, even by a millisecond.
    //Source: https://github.com/openid/AppAuth-Android/blob/8c14f01d1739d3f8510a8adffd9b6039668b15b4/library/javatests/net/openid/appauth/AuthStateTest.java#L337
    //Source: https://github.com/openid/AppAuth-Android/blob/8c14f01d1739d3f8510a8adffd9b6039668b15b4/library/javatests/net/openid/appauth/AuthStateTest.java#L401
    @Test(arguments: [3600, 61, 60.001])
    func authorization_returnsStoredToken_whenTokenExpiresAfterMargin(expiresIn: TimeInterval) async throws {
        // Arrange
        let input = Self.stored(expiresIn: expiresIn)
        let expected = input

        // Act
        let actual = try await Self.authorization(stored: input).authorization

        // Assert
        #expect(actual == expected)
    }

    //Expect: Refresh the token.
    //Case: When it expires within the 60-second refresh margin, at its edge, or has expired.
    //Source: https://github.com/openid/AppAuth-Android/blob/8c14f01d1739d3f8510a8adffd9b6039668b15b4/library/javatests/net/openid/appauth/AuthStateTest.java#L337
    @Test(arguments: [60, 59, 0, -1])
    func authorization_refreshesToken_whenTokenExpiresWithinMargin(expiresIn: TimeInterval) async throws {
        // Arrange
        let input = Self.stored(expiresIn: expiresIn)
        let expected = 1

        // Act
        let actual = try await Self.authorization(stored: input).refreshes

        // Assert
        #expect(actual == expected)
    }

    //Expect: Send the stored refresh token.
    //Case: When the token is refreshed.
    //Source: https://github.com/openid/AppAuth-Android/blob/8c14f01d1739d3f8510a8adffd9b6039668b15b4/library/javatests/net/openid/appauth/AuthStateTest.java#L439
    @Test func authorization_sendsStoredRefreshToken_whenTokenIsRefreshed() async throws {
        // Arrange
        let input = Self.stored(expiresIn: -1)
        let sent = Mutex<[String]>([])
        let provider = AuthorizationProvider(now: { Self.now }) { _, refreshToken in
            sent.withLock { $0.append(refreshToken) }
            return try Self.response()
        }
        let expected = ["REFRESH"]

        // Act
        _ = try await Self.authorization(provider, stored: input)
        let actual = sent.withLock { $0 }

        // Assert
        #expect(actual == expected)
    }

    //Expect: Keep the stored credential's user.
    //Case: When the token is refreshed.
    @Test func authorization_keepsStoredUser_whenTokenIsRefreshed() async throws {
        // Arrange
        let input: Authorization = .oauth(
            user: "other@example.com",
            token: .bearer("OLD", Self.now.addingTimeInterval(-1)),
            refresh: .refresh("REFRESH")
        )
        let expected = "other@example.com"

        // Act
        let actual = try await Self.authorization(stored: input).authorization.user

        // Assert
        #expect(actual == expected)
    }

    //Expect: Refresh the token.
    //Case: When it has expired.
    //Source: https://github.com/openid/AppAuth-Android/blob/8c14f01d1739d3f8510a8adffd9b6039668b15b4/library/javatests/net/openid/appauth/AuthStateTest.java#L439
    @Test func authorization_refreshesToken_whenTokenHasExpired() async throws {
        // Arrange
        let input = Self.stored(expiresIn: -3600)
        let expected = Self.refreshed

        // Act
        let actual = try await Self.authorization(stored: input).authorization

        // Assert
        #expect(actual == expected)
    }

    //Expect: Refresh the token, though it hasn't expired.
    //Case: When a server rejected it.
    //Source: https://github.com/openid/AppAuth-Android/blob/8c14f01d1739d3f8510a8adffd9b6039668b15b4/library/javatests/net/openid/appauth/AuthStateTest.java#L377
    @Test func authorization_refreshesToken_whenServerRejectedIt() async throws {
        // Arrange
        let input = Self.stored(expiresIn: 3600)
        let expected = Self.refreshed

        // Act
        let actual = try await Self.authorization(stored: input, rejected: "OLD").authorization

        // Assert
        #expect(actual == expected)
    }

    //Expect: Return the stored token without refreshing it.
    //Case: When a server rejected a token that has since been replaced, for example by another connection.
    @Test func authorization_returnsStoredToken_whenRejectedTokenWasAlreadyReplaced() async throws {
        // Arrange
        let input = Self.stored(expiresIn: 3600)
        let expected = 0

        // Act
        let actual = try await Self.authorization(stored: input, rejected: "OLDER").refreshes

        // Assert
        #expect(actual == expected)
    }

    //Expect: Refresh the rejected token again on the next request.
    //Case: When the first refresh after the rejection fails.
    @Test func authorization_refreshesRejectedTokenAgain_whenPreviousRefreshFailed() async throws {
        // Arrange
        let input = Self.stored(expiresIn: 3600)
        let count = Mutex(0)
        let provider = AuthorizationProvider(now: { Self.now }) { _, _ in
            let attempt: Int = count.withLock { count in
                count += 1
                return count
            }
            guard attempt > 1 else { throw TokenError.httpStatus(400) }  // Not temporary, so not retried at once
            return try Self.response()
        }
        let expected = Self.refreshed
        _ = try? await Self.authorization(provider, stored: input, rejected: "OLD")

        // Act
        let actual = try await Self.authorization(provider, stored: input)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Store the refreshed token.
    //Case: When the token is refreshed.
    @Test func authorization_savesRefreshedToken_whenTokenIsRefreshed() async throws {
        // Arrange
        let input = Self.stored(expiresIn: -1)
        let expected = [Self.refreshed]

        // Act
        let actual = try await Self.authorization(stored: input).saved

        // Assert
        #expect(actual == expected)
    }

    //Expect: Store nothing.
    //Case: When the user signs out, or deletes the account, while the token is being refreshed.
    @Test func authorization_savesNothing_whenSignedOutDuringRefresh() async throws {
        // Arrange
        let input: Authorization = .none
        let expected: [Authorization] = []

        // Act
        let actual = try await Self.authorization(changingTo: input).saved

        // Assert
        #expect(actual == expected)
    }

    //Expect: Return no credential, so the sign-in doesn't go ahead.
    //Case: When the user signs out, or deletes the account, while the token is being refreshed.
    @Test func authorization_returnsNone_whenSignedOutDuringRefresh() async throws {
        // Arrange
        let input: Authorization = .none
        let expected: Authorization = .none

        // Act
        let actual = try await Self.authorization(changingTo: input).authorization

        // Assert
        #expect(actual == expected)
    }

    //Expect: Return the new sign-in's credential, and leave it stored.
    //Case: When the user signs in again while the token is being refreshed.
    @Test func authorization_returnsNewSignIn_whenSignedInAgainDuringRefresh() async throws {
        // Arrange
        let input: Authorization = .oauth(
            user: "user@example.com",
            token: .bearer("SIGNED_IN", Self.now.addingTimeInterval(3600)),
            refresh: .refresh("NEW_REFRESH")
        )
        let expected = (authorization: input, saved: [Authorization]())

        // Act
        let actual = try await Self.authorization(changingTo: input)

        // Assert
        #expect(actual.authorization == expected.authorization && actual.saved == expected.saved)
    }

    //Expect: Store the new refresh token in place of the old one.
    //Case: When the refresh response includes a new refresh token (RFC 6749, section 6).
    @Test func authorization_keepsNewRefreshToken_whenRefreshReturnsOne() async throws {
        // Arrange
        let input = Self.stored(expiresIn: -1)
        let provider = AuthorizationProvider(now: { Self.now }) { _, _ in
            try JSONDecoder().decode(
                TokenResponse.self,
                from: Data(#"{"access_token":"NEW","token_type":"Bearer","expires_in":3600,"refresh_token":"ROTATED"}"#.utf8)
            )
        }
        let expected = "ROTATED"

        // Act
        let actual = try await Self.authorization(provider, stored: input).refreshToken

        // Assert
        #expect(actual == expected)
    }

    //Expect: Return the stored credential without refreshing.
    //Case: When there is no refresh token, a password, or no credential.
    @Test(arguments: [
        Authorization.oauth(user: "user@example.com", token: .bearer("OLD", Date(timeIntervalSince1970: 0)), refresh: .refresh("")),
        .basic(user: "user@example.com", password: "password"),
        .none
    ])
    func authorization_returnsStoredCredential_whenNothingCanBeRefreshed(input: Authorization) async throws {
        // Arrange
        let expected = input

        // Act
        let actual = try await Self.authorization(stored: input).authorization

        // Assert
        #expect(actual == expected)
    }

    //Expect: Make one refresh request for both.
    //Case: When two sign-ins find the token expired at the same time.
    //Source: https://github.com/openid/AppAuth-Android/blob/8c14f01d1739d3f8510a8adffd9b6039668b15b4/library/javatests/net/openid/appauth/AuthStateTest.java#L507
    @Test(.timeLimit(.minutes(1)))
    func authorization_sharesOneRefresh_whenRequestedConcurrently() async throws {
        // Arrange
        let expected = 1

        // Act
        let actual = await Self.requestTwiceDuringRefresh().refreshes

        // Assert
        #expect(actual == expected)
    }

    //Expect: Return the refreshed token to both.
    //Case: When two sign-ins share one refresh.
    //Source: https://github.com/openid/AppAuth-Android/blob/8c14f01d1739d3f8510a8adffd9b6039668b15b4/library/javatests/net/openid/appauth/AuthStateTest.java#L507
    @Test(.timeLimit(.minutes(1)))
    func authorization_returnsRefreshedTokenToBoth_whenRequestedConcurrently() async throws {
        // Arrange
        let expected = [Self.refreshed, Self.refreshed]

        // Act
        let actual = await Self.requestTwiceDuringRefresh().results.map { try? $0.get() }

        // Assert
        #expect(actual == expected)
    }

    //Expect: Throw the error to both.
    //Case: When two sign-ins share one refresh, and it fails.
    @Test(.timeLimit(.minutes(1)))
    func authorization_throwsToBoth_whenSharedRefreshFails() async throws {
        // Arrange
        let input = TokenError.server(code: "invalid_grant", description: nil, statusCode: 400)
        let expected = [input, input]

        // Act
        let actual = await Self.requestTwiceDuringRefresh(failingWith: input).results.map { result in
            guard case .failure(let error) = result else { return nil as TokenError? }
            return error as? TokenError
        }

        // Assert
        #expect(actual == expected)
    }

    //Expect: Refresh the token again on the next request.
    //Case: When the previous refresh failed.
    @Test func authorization_refreshesAgain_whenPreviousRefreshFailed() async throws {
        // Arrange
        let input = Self.stored(expiresIn: -1)
        let count = Mutex(0)
        let provider = AuthorizationProvider(now: { Self.now }) { _, _ in
            let attempt: Int = count.withLock { count in
                count += 1
                return count
            }
            guard attempt > 1 else { throw TokenError.httpStatus(400) }  // Not temporary, so not retried at once
            return try Self.response()
        }
        let expected = Self.refreshed
        _ = try? await Self.authorization(provider, stored: input)

        // Act
        let actual = try await Self.authorization(provider, stored: input)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Retry the refresh request.
    //Case: When it fails temporarily, then succeeds.
    @Test func authorization_retriesRefresh_whenFailureIsTemporary() async throws {
        // Arrange
        let input = Self.stored(expiresIn: -1)
        let count = Mutex(0)
        let provider = AuthorizationProvider(now: { Self.now }) { _, _ in
            let attempt: Int = count.withLock { count in
                count += 1
                return count
            }
            guard attempt > 1 else { throw TokenError.httpStatus(503) }
            return try Self.response()
        }
        let expected = Self.refreshed

        // Act
        let actual = try await Self.authorization(provider, stored: input)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Throw without retrying.
    //Case: When the refresh token is rejected (`invalid_grant`).
    @Test func authorization_throwsWithoutRetrying_whenRefreshTokenIsRejected() async throws {
        // Arrange
        let input = Self.stored(expiresIn: -1)
        let count = Mutex(0)
        let provider = AuthorizationProvider(now: { Self.now }) { _, _ in
            count.withLock { $0 += 1 }
            throw TokenError.server(code: "invalid_grant", description: nil, statusCode: 400)
        }
        let expected = 1

        // Act
        _ = try? await Self.authorization(provider, stored: input)
        let actual = count.withLock { $0 }

        // Assert
        #expect(actual == expected)
    }

    // MARK: Helpers

    private static let now = Date(timeIntervalSince1970: 1_000_000)

    /// What a refresh returns: the response's access token, expiring 3600 seconds after ``now``, and the old refresh token.
    private static let refreshed: Authorization = .oauth(
        user: "user@example.com",
        token: .bearer("NEW", now.addingTimeInterval(3600)),
        refresh: .refresh("REFRESH")
    )

    private static func stored(expiresIn seconds: TimeInterval) -> Authorization {
        .oauth(user: "user@example.com", token: .bearer("OLD", now.addingTimeInterval(seconds)), refresh: .refresh("REFRESH"))
    }

    private static func response() throws -> TokenResponse {
        try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"NEW","token_type":"Bearer","expires_in":3600}"#.utf8))
    }

    private static func configuration() throws -> OAuth2.Configuration {
        try OAuth2.Configuration(
            authURI: "https://example.com/auth",
            tokenURI: "https://example.com/token",
            redirectURI: "com.example:/oauth2redirect",
            responseType: "code",
            scope: ["mail"],
            clientID: "client"
        )
    }

    /// Ask a provider whose refresh always succeeds; returns the result, the number of refreshes and what was saved.
    private static func authorization(
        stored: Authorization,
        rejected: String? = nil
    ) async throws -> (authorization: Authorization, refreshes: Int, saved: [Authorization]) {
        let count = Mutex(0)
        let provider = AuthorizationProvider(now: { now }) { _, _ in
            count.withLock { $0 += 1 }
            return try response()
        }
        let saved = Mutex<[Authorization]>([])
        let authorization = try await authorization(provider, stored: stored, rejected: rejected) { authorization in
            saved.withLock { $0.append(authorization) }
        }
        return (authorization, count.withLock { $0 }, saved.withLock { $0 })
    }

    /// Ask for an expired token twice, the second time while the first request's refresh is still running.
    ///
    /// No sleeps: the refresh waits until the second request has read the clock to check the token's expiry. From
    /// there to joining the running refresh, the provider doesn't suspend, so the second request can't miss it.
    ///
    /// - Parameter error: What the refresh throws; `nil` to succeed.
    /// - Returns: Both requests' results, in order, and the number of refresh requests sent.
    private static func requestTwiceDuringRefresh(
        failingWith error: TokenError? = nil
    ) async -> (results: [Result<Authorization, Error>], refreshes: Int) {
        let input = stored(expiresIn: -1)
        let started = Gate()
        let release = Gate()
        let clockReads = Mutex(0)
        let count = Mutex(0)
        let provider = AuthorizationProvider(now: {
            let reads: Int = clockReads.withLock { reads in
                reads += 1
                return reads
            }
            if reads == 2 {
                release.open()  // The second request has checked the expiry, and joins the refresh next
            }
            return now
        }) { _, _ in
            count.withLock { $0 += 1 }
            started.open()
            await release.wait()
            if let error { throw error }
            return try response()
        }
        async let first: Result<Authorization, Error> = result { try await authorization(provider, stored: input) }
        await started.wait()
        let second: Result<Authorization, Error> = await result { try await authorization(provider, stored: input) }
        return ([await first, second], count.withLock { $0 })
    }

    /// Refresh an expired token while the stored credential changes to `credential`, as a sign-out or a new sign-in
    /// would change it during the request.
    ///
    /// - Returns: What the provider returned, and what it saved.
    private static func authorization(
        changingTo credential: Authorization
    ) async throws -> (authorization: Authorization, saved: [Authorization]) {
        let store = Mutex(stored(expiresIn: -1))
        let saved = Mutex<[Authorization]>([])
        let provider = AuthorizationProvider(now: { now }) { _, _ in
            store.withLock { $0 = credential }
            return try response()
        }
        let authorization = try await provider.authorization(
            id: id,
            load: { store.withLock { $0 } },
            configuration: { try configuration() },
            save: { authorization in saved.withLock { $0.append(authorization) } }
        )
        return (authorization, saved.withLock { $0 })
    }

    private static func result<T>(_ body: () async throws -> T) async -> Result<T, Error> {
        do {
            return .success(try await body())
        } catch {
            return .failure(error)
        }
    }

    private static let id = UUID()

    private static func authorization(
        _ provider: AuthorizationProvider,
        stored: Authorization,
        rejected: String? = nil,
        save: @escaping @Sendable (Authorization) -> Void = { _ in }
    ) async throws -> Authorization {
        if let rejected {
            await provider.invalidate(rejected, id: id)
        }
        return try await provider.authorization(
            id: id,
            load: { stored },
            configuration: { try configuration() },
            save: save
        )
    }
}

/// Holds every caller of ``wait()`` until ``open()`` is called; once open, ``wait()`` returns at once.
private final class Gate: Sendable {
    func open() {
        let waiters: [CheckedContinuation<Void, Never>] = state.withLock { state in
            state.isOpen = true
            defer { state.waiters = [] }
            return state.waiters
        }
        for waiter in waiters {
            waiter.resume()
        }
    }

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isOpen: Bool = state.withLock { state in
                if !state.isOpen {
                    state.waiters.append(continuation)
                }
                return state.isOpen
            }
            if isOpen {
                continuation.resume()
            }
        }
    }

    private let state: Mutex<(isOpen: Bool, waiters: [CheckedContinuation<Void, Never>])> = Mutex((false, []))
}
