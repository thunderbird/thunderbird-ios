// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Account
import Testing
import Foundation

struct AuthorizationTests {
    let testExpirDate = Date(timeIntervalSince1970: 0)
    @Test func user() {
        #expect(Authorization.basic(user: "user@example.com IMAP:E621E1F8", password: "").user == "user@example.com IMAP:E621E1F8")
        #expect(
            Authorization
                .oauth(
                    user: "user@example.com IMAP:E621E1F8",
                    token:
                        .bearer("fmu1-1e911257e86b1f194daa-0-a89faae5c11f", testExpirDate),
                    refresh: .refresh("fakeRefreshToken")
                ).user == "user@example.com IMAP:E621E1F8"
        )
        #expect(Authorization.none.user == "")
    }

    @Test func value() {
        #expect(Authorization.basic(user: "user@example.com", password: "P@$sW0rd!").value == "Basic dXNlckBleGFtcGxlLmNvbTpQQCRzVzByZCE=")
        #expect(
            Authorization
                .oauth(
                    user: "user@example.com IMAP:E621E1F8",
                    token: .bearer("fmu1-1e911257e86b1f194daa-0-a89faae5c11f", testExpirDate),
                    refresh: .refresh("fakeRefreshToken")
                ).value == "Bearer Zm11MS0xZTkxMTI1N2U4NmIxZjE5NGRhYS0wLWE4OWZhYWU1YzExZjowLjA6ZmFrZVJlZnJlc2hUb2tlbg=="
        )
        #expect(Authorization.none.value == "")
    }

    @Test func password() {
        #expect(Authorization.basic(user: "user@example.com", password: "P@$sW0rd!").password == "dXNlckBleGFtcGxlLmNvbTpQQCRzVzByZCE=")
        #expect(
            Authorization
                .oauth(
                    user: "user@example.com",
                    token:
                        .bearer("fmu1-1e911257e86b1f194daa-0-a89faae5c11f", testExpirDate),
                    refresh: .refresh("fakeRefreshToken")
                ).password == "Zm11MS0xZTkxMTI1N2U4NmIxZjE5NGRhYS0wLWE4OWZhYWU1YzExZjowLjA6ZmFrZVJlZnJlc2hUb2tlbg=="
        )
        #expect(Authorization.none.password == "")
    }

    @Test func userInit() {
        #expect(Authorization(user: "user@example.com", password: "dXNlckBleGFtcGxlLmNvbTpQQCRzVzByZCE=") == .basic(user: "user@example.com", password: "P@$sW0rd!"))
        #expect(
            Authorization(user: "user@example.com", password: "Zm11MS0xZTkxMTI1N2U4NmIxZjE5NGRhYS0wLWE4OWZhYWU1YzExZjowLjA6ZmFrZVJlZnJlc2hUb2tlbg==")
                == .oauth(
                    user: "user@example.com",
                    token: .bearer(
                        "fmu1-1e911257e86b1f194daa-0-a89faae5c11f",
                        testExpirDate
                    ),
                    refresh: .refresh("fakeRefreshToken")
                )
        )
    }

    //Expect: Replace the stored refresh token with the new one.
    //Case: When the refresh response carries a new refresh token; "the client MUST discard the old refresh token and
    //  replace it with the new refresh token" (https://www.rfc-editor.org/rfc/rfc6749#section-6).
    @Test func authorizationInit_usesNewRefreshToken_whenRefreshResponseIncludesOne() throws {
        // Arrange
        let input = try JSONDecoder().decode(
            RefreshTokenResponse.self,
            from: Data(#"{"access_token":"ACCESS","token_type":"Bearer","expires_in":3600,"refresh_token":"NEW"}"#.utf8)
        )
        let expected: Authorization = .oauth(
            user: "user@example.com",
            token: .bearer("ACCESS", testExpirDate.addingTimeInterval(3600)),
            refresh: .refresh("NEW")
        )

        // Act
        let actual = Authorization(user: "user@example.com", response: input, refreshToken: "OLD", date: testExpirDate)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Keep the current refresh token.
    //Case: When the refresh response has no refresh token, since the server only "MAY issue a new refresh token"
    //  (https://www.rfc-editor.org/rfc/rfc6749#section-6).
    @Test func authorizationInit_keepsCurrentRefreshToken_whenRefreshResponseHasNone() throws {
        // Arrange
        let input = try JSONDecoder().decode(
            RefreshTokenResponse.self,
            from: Data(#"{"access_token":"ACCESS","token_type":"Bearer","expires_in":3600}"#.utf8)
        )
        let expected: Authorization = .oauth(
            user: "user@example.com",
            token: .bearer("ACCESS", testExpirDate.addingTimeInterval(3600)),
            refresh: .refresh("OLD")
        )

        // Act
        let actual = Authorization(user: "user@example.com", response: input, refreshToken: "OLD", date: testExpirDate)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Never expire the access token, so it's used until a server rejects it.
    //Case: When the refresh response has no `expires_in` (RFC 6749, section 5.1: RECOMMENDED).
    @Test func authorizationInit_neverExpires_whenRefreshResponseHasNoExpiresIn() throws {
        // Arrange
        let input = try JSONDecoder().decode(
            RefreshTokenResponse.self,
            from: Data(#"{"access_token":"ACCESS","token_type":"Bearer"}"#.utf8)
        )
        let expected: Authorization = .oauth(
            user: "user@example.com",
            token: .bearer("ACCESS", .distantFuture),
            refresh: .refresh("OLD")
        )

        // Act
        let actual = Authorization(user: "user@example.com", response: input, refreshToken: "OLD", date: testExpirDate)

        // Assert
        #expect(actual == expected)
    }
}
