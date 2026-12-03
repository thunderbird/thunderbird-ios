// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Autoconfiguration
import Foundation
import Testing

struct RefreshTokenResponseTests {
    //Expect: Decode the new refresh token.
    //Case: When the server rotates the refresh token (https://www.rfc-editor.org/rfc/rfc6749#section-6).
    @Test(.bug("https://github.com/thunderbird/thunderbird-ios/issues/659", "OAuth: a new refresh token returned by a refresh is discarded"))
    func refreshTokenResponseInit_decodesRefreshToken_whenResponseIncludesOne() throws {
        // Arrange
        let input = Data(#"{"access_token":"ACCESS","token_type":"Bearer","expires_in":3600,"refresh_token":"NEW"}"#.utf8)
        let expected = "NEW"

        // Act
        let actual = try JSONDecoder().decode(RefreshTokenResponse.self, from: input).refreshToken

        // Assert
        #expect(actual == expected)
    }

    //Expect: Decode the response with no refresh token.
    //Case: When the server doesn't issue a new refresh token, which it "MAY" do (https://www.rfc-editor.org/rfc/rfc6749#section-6).
    @Test func refreshTokenResponseInit_decodesNilRefreshToken_whenResponseHasNone() throws {
        // Arrange
        let input = Data(#"{"access_token":"ACCESS","token_type":"Bearer","expires_in":3600}"#.utf8)

        // Act
        let actual = try JSONDecoder().decode(RefreshTokenResponse.self, from: input).refreshToken

        // Assert
        #expect(actual == nil)
    }
}
