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
    //Case: When it expires after the refresh margin.
    @Test func authorization_returnsStoredToken_whenTokenExpiresAfterMargin() async throws {
        // Arrange
        let input = Self.stored(expiresIn: 61)
        let expected = input

        // Act
        let actual = try await Self.authorization(stored: input).authorization

        // Assert
        #expect(actual == expected)
    }

    //Expect: Refresh the token.
    //Case: When it expires within the 60-second refresh margin.
    @Test func authorization_refreshesToken_whenTokenExpiresWithinMargin() async throws {
        // Arrange
        let input = Self.stored(expiresIn: 59)
        let expected = 1

        // Act
        let actual = try await Self.authorization(stored: input).refreshes

        // Assert
        #expect(actual == expected)
    }

    //Expect: Refresh the token.
    //Case: When it has expired.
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
    @Test func authorization_sharesOneRefresh_whenRequestedConcurrently() async throws {
        // Arrange
        let input = Self.stored(expiresIn: -1)
        let count = Mutex(0)
        let provider = AuthorizationProvider(now: { Self.now }) { _, _ in
            count.withLock { $0 += 1 }
            try await Task.sleep(for: .milliseconds(100))  // Keep the first refresh running while the second asks
            return try Self.response()
        }
        let expected = 1

        // Act
        async let first = Self.authorization(provider, stored: input)
        async let second = Self.authorization(provider, stored: input)
        _ = try await (first, second)
        let actual = count.withLock { $0 }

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

    private static let id = UUID()

    private static func authorization(
        _ provider: AuthorizationProvider,
        stored: Authorization,
        rejected: String? = nil,
        save: @escaping @Sendable (Authorization) -> Void = { _ in }
    ) async throws -> Authorization {
        try await provider.authorization(
            id: id,
            stored: stored,
            user: nil,
            rejected: rejected,
            configuration: { try configuration() },
            save: save
        )
    }
}
