// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Autoconfiguration
import Foundation
import Testing

struct TokenErrorTests {
    //Expect: Treat the failure as temporary, so it's retried and the stored sign-in is kept.
    //Case: When the network fails, the server is down or rate-limits, or reports a temporary error code. Unlike
    //  AppAuth on Android, which treats only network failures as temporary, an outage doesn't sign the user out.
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
    //Case: When the grant or client is rejected, or the request is invalid. A rejected grant stays rejected even
    //  with a 5xx status.
    @Test(arguments: [
        TokenError.server(code: "invalid_grant", description: nil, statusCode: 400),
        .server(code: "invalid_grant", description: nil, statusCode: 503),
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
