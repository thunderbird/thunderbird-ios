// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Autoconfiguration
import Foundation
import Testing

struct TokenResponseTests {
    //Expect: Decode the access token.
    //Case: When the response has every field.
    @Test func tokenResponse_decodesAccessToken_whenResponseIsComplete() throws {
        // Arrange
        let input = #"{"access_token":"A","expires_in":3600,"refresh_token":"R","token_type":"Bearer"}"#
        let expected = "A"

        // Act
        let actual = try JSONDecoder().decode(TokenResponse.self, from: Data(input.utf8)).accessToken

        // Assert
        #expect(actual == expected)
    }

    //Expect: Accept the response, with no refresh token.
    //Case: When the response has no `refresh_token` (RFC 6749, section 5.1: OPTIONAL).
    @Test func tokenResponse_decodesNilRefreshToken_whenRefreshTokenIsMissing() throws {
        // Arrange
        let input = #"{"access_token":"A","expires_in":3600,"token_type":"Bearer"}"#

        // Act
        let actual = try JSONDecoder().decode(TokenResponse.self, from: Data(input.utf8)).refreshToken

        // Assert
        #expect(actual == nil)
    }

    //Expect: Accept the response, with no expiry.
    //Case: When the response has no `expires_in` (RFC 6749, section 5.1: RECOMMENDED).
    @Test func tokenResponse_decodesNilExpiresIn_whenExpiresInIsMissing() throws {
        // Arrange
        let input = #"{"access_token":"A","refresh_token":"R","token_type":"Bearer"}"#

        // Act
        let actual = try JSONDecoder().decode(TokenResponse.self, from: Data(input.utf8)).expiresIn

        // Assert
        #expect(actual == nil)
    }

    //Expect: Accept the response without checking the token type.
    //Case: When `token_type` is present, whatever its value.
    //Source: https://github.com/openid/AppAuth-Android/blob/5966cc7efc1c7cacf78598ecae45b5e7d9365f9c/library/java/net/openid/appauth/TokenResponse.java#L216
    @Test(arguments: [
        #"{"access_token":"A","token_type":"Bearer"}"#,
        #"{"access_token":"A","token_type":"bearer"}"#,
        #"{"access_token":"A","token_type":"mac"}"#
    ])
    func tokenResponse_decodes_whenTokenTypeIsPresent(input: String) throws {
        // Arrange
        let expected = "A"

        // Act
        let actual = try JSONDecoder().decode(TokenResponse.self, from: Data(input.utf8)).accessToken

        // Assert
        #expect(actual == expected)
    }

    //Expect: Throw a decoding error.
    //Case: When the response has no `token_type` (RFC 6749, section 5.1: REQUIRED).
    //Source: https://github.com/openid/AppAuth-Android/blob/5966cc7efc1c7cacf78598ecae45b5e7d9365f9c/library/java/net/openid/appauth/TokenResponse.java#L216
    @Test func tokenResponse_throwsDecodingError_whenTokenTypeIsMissing() {
        // Arrange
        let input = #"{"access_token":"A","expires_in":3600,"refresh_token":"R"}"#

        // Act & Assert
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(TokenResponse.self, from: Data(input.utf8))
        }
    }

    //Expect: Throw a decoding error.
    //Case: When a refresh response has no `token_type`.
    @Test func refreshTokenResponse_throwsDecodingError_whenTokenTypeIsMissing() {
        // Arrange
        let input = #"{"access_token":"A","expires_in":3600}"#

        // Act & Assert
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(RefreshTokenResponse.self, from: Data(input.utf8))
        }
    }

    //Expect: Accept the refresh response, with no expiry.
    //Case: When a refresh response has no `expires_in`.
    @Test func refreshTokenResponse_decodesNilExpiresIn_whenExpiresInIsMissing() throws {
        // Arrange
        let input = #"{"access_token":"A","token_type":"Bearer"}"#

        // Act
        let actual = try JSONDecoder().decode(RefreshTokenResponse.self, from: Data(input.utf8)).expiresIn

        // Assert
        #expect(actual == nil)
    }

    //Expect: Count `expires_in` seconds from the given date.
    //Case: When the response has `expires_in`.
    @Test func expiration_addsExpiresIn_whenExpiresInIsPresent() throws {
        // Arrange
        let input = #"{"access_token":"A","expires_in":3600,"token_type":"Bearer"}"#
        let date = Date(timeIntervalSince1970: 1_000_000)
        let expected = Date(timeIntervalSince1970: 1_003_600)

        // Act
        let actual = try JSONDecoder().decode(TokenResponse.self, from: Data(input.utf8)).expiration(from: date)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Never expire, so the token is used until a server rejects it.
    //Case: When the response has no `expires_in`.
    //Source: https://github.com/openid/AppAuth-Android/blob/5966cc7efc1c7cacf78598ecae45b5e7d9365f9c/library/java/net/openid/appauth/AuthState.java#L353-L357
    @Test func expiration_returnsDistantFuture_whenExpiresInIsMissing() throws {
        // Arrange
        let input = #"{"access_token":"A","token_type":"Bearer"}"#
        let expected = Date.distantFuture

        // Act
        let actual = try JSONDecoder().decode(RefreshTokenResponse.self, from: Data(input.utf8)).expiration()

        // Assert
        #expect(actual == expected)
    }
}

struct TokenEndpointResponseTests {
    //Expect: Throw a server error carrying the `error` code, description and status.
    //Case: When the server returns an RFC 6749 error response with HTTP 400.
    @Test func decodeToken_throwsServerError_whenResponseIsInvalidGrant() throws {
        // Arrange
        let input = Data(#"{"error":"invalid_grant","error_description":"Token has been expired or revoked."}"#.utf8)
        let expected = TokenError.server(code: "invalid_grant", description: "Token has been expired or revoked.", statusCode: 400)

        // Act & Assert
        #expect(throws: expected) {
            let _: RefreshTokenResponse = try URLSession.decodeToken(input, response: try Self.response(400))
        }
    }

    //Expect: Throw a server error rather than decode the body as a token.
    //Case: When an error response comes back with HTTP 200.
    //Source: https://github.com/openid/AppAuth-Android/blob/5966cc7efc1c7cacf78598ecae45b5e7d9365f9c/library/java/net/openid/appauth/AuthorizationService.java#L667-L684
    @Test func decodeToken_throwsServerError_whenErrorResponseHasStatus200() throws {
        // Arrange
        let input = Data(#"{"error":"invalid_request"}"#.utf8)
        let expected = TokenError.server(code: "invalid_request", description: nil, statusCode: 200)

        // Act & Assert
        #expect(throws: expected) {
            let _: RefreshTokenResponse = try URLSession.decodeToken(input, response: try Self.response(200))
        }
    }

    //Expect: Throw an HTTP status error.
    //Case: When a non-2xx response isn't an RFC 6749 error response.
    @Test func decodeToken_throwsHTTPStatus_whenBodyIsNotAnErrorResponse() throws {
        // Arrange
        let input = Data("<html>Service Unavailable</html>".utf8)
        let expected = TokenError.httpStatus(503)

        // Act & Assert
        #expect(throws: expected) {
            let _: RefreshTokenResponse = try URLSession.decodeToken(input, response: try Self.response(503))
        }
    }

    //Expect: Decode the token.
    //Case: When the server returns a token with HTTP 200.
    @Test func decodeToken_returnsAccessToken_whenResponseIsSuccessful() throws {
        // Arrange
        let input = Data(#"{"access_token":"A","expires_in":3600,"token_type":"Bearer"}"#.utf8)
        let expected = "A"

        // Act
        let response: RefreshTokenResponse = try URLSession.decodeToken(input, response: try Self.response(200))
        let actual = response.accessToken

        // Assert
        #expect(actual == expected)
    }

    //Expect: Throw a decoding error.
    //Case: When a 2xx response is neither a token nor an error response.
    @Test func decodeToken_throwsDecodingError_whenSuccessBodyIsMalformed() throws {
        // Arrange
        let input = Data("not json".utf8)

        // Act & Assert
        #expect(throws: DecodingError.self) {
            let _: RefreshTokenResponse = try URLSession.decodeToken(input, response: try Self.response(200))
        }
    }

    private static func response(_ statusCode: Int) throws -> HTTPURLResponse {
        try #require(HTTPURLResponse(url: URL(string: "https://example.com/token")!, statusCode: statusCode, httpVersion: nil, headerFields: nil))
    }
}

struct TokenErrorTests {
    //Expect: Treat the failure as temporary, so it's retried and the stored sign-in is kept.
    //Case: When the network fails, the server is down or rate-limits, or reports a temporary error code. Unlike
    //AppAuth on Android, which treats only network failures as temporary, an outage doesn't sign the user out.
    @Test(arguments: [
        TokenError.network(URLError(.notConnectedToInternet)),
        .httpStatus(500),
        .httpStatus(503),
        .httpStatus(429),
        .server(code: "temporarily_unavailable", description: nil, statusCode: 400),
        .server(code: "server_error", description: nil, statusCode: 400),
        .server(code: "invalid_request", description: nil, statusCode: 500)
    ])
    func isTemporary_returnsTrue_whenFailureMightPassOnRetry(input: TokenError) {
        // Act
        let actual = input.isTemporary

        // Assert
        #expect(actual)
    }

    //Expect: Treat the failure as permanent, so it isn't retried.
    //Case: When the grant or client is rejected, or the request is invalid.
    @Test(arguments: [
        TokenError.server(code: "invalid_grant", description: nil, statusCode: 400),
        .server(code: "invalid_client", description: nil, statusCode: 401),
        .httpStatus(400),
        .httpStatus(404)
    ])
    func isTemporary_returnsFalse_whenFailureWouldRepeat(input: TokenError) {
        // Act
        let actual = input.isTemporary

        // Assert
        #expect(!actual)
    }

    //Expect: Ask the user to sign in again.
    //Case: When the server reports `invalid_grant` (RFC 6749, section 5.2).
    @Test func requiresSignIn_returnsTrue_whenCodeIsInvalidGrant() {
        // Arrange
        let input = TokenError.server(code: "invalid_grant", description: nil, statusCode: 400)

        // Act
        let actual = input.requiresSignIn

        // Assert
        #expect(actual)
    }

    //Expect: Don't ask the user to sign in again.
    //Case: When the failure is temporary or isn't about the grant.
    @Test(arguments: [
        TokenError.network(URLError(.timedOut)),
        .httpStatus(503),
        .server(code: "invalid_client", description: nil, statusCode: 401)
    ])
    func requiresSignIn_returnsFalse_whenCodeIsNotInvalidGrant(input: TokenError) {
        // Act
        let actual = input.requiresSignIn

        // Assert
        #expect(!actual)
    }
}
