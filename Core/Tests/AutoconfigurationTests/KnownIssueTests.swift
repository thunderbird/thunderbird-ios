// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Autoconfiguration
import Foundation
import Testing

// Tests for behavior that is known to be wrong today. Each one states what should happen and is expected to fail
// until its issue is fixed.
//
// `withKnownIssue` records the failure as a known issue, so the suite stays green. When a fix lands the expectation
// starts to pass, the test then fails with "known issue was not encountered", and the `withKnownIssue` wrapper
// has to be removed. The `.bug` trait links each test to its issue.
struct KnownIssueTests {
    //Expect: Send a `state` parameter.
    //Case: When building the authorization URL for a sign-in (RFC 8252, section 8.9).
    @Test(.bug("https://github.com/thunderbird/thunderbird-ios/issues/663", "OAuth: the sign-in callback isn't validated (no state, redirect URI not compared, error ignored)"))
    func authURL_includesState_whenBuildingAuthorizationRequest() throws {
        // Arrange
        let configuration = try OAuth2.Configuration(
            authURI: "https://example.com/auth",
            tokenURI: "https://example.com/token",
            redirectURI: "com.example:/oauth2redirect",
            responseType: "code",
            scope: ["mail"],
            clientID: "client"
        )

        // Act
        let url = configuration.authURL(pkce: OAuth2.PKCE())
        let actual = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "state" && !($0.value ?? "").isEmpty }

        // Assert
        withKnownIssue("Tracked in #663") {
            #expect(actual == true)
        }
    }
}
