// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Successful OAuth2 token response, for an authorization-code exchange or a refresh-token exchange
/// (`access_token`, `expires_in`, `refresh_token`).
///
/// `access_token` and `token_type` are required; the value of `token_type` isn't checked, as in AppAuth on Android.
public struct TokenResponse: Decodable {
    /// Bearer token used to authenticate to the mail server.
    public let accessToken: String
    /// Access token lifetime in seconds, or `nil` if the server didn't say; see ``expiration(from:)``.
    public let expiresIn: Int?
    /// Token used to obtain a new access token, or `nil` if the server didn't issue one.
    ///
    /// In a refresh-token exchange it replaces the refresh token that was sent, and `nil` means that one stays in use:
    /// the server "MAY issue a new refresh token"
    /// ([RFC 6749, section 6](https://www.rfc-editor.org/rfc/rfc6749#section-6)).
    public let refreshToken: String?

    /// When the access token expires, counting ``expiresIn`` from `date`.
    ///
    /// - Returns: `Date.distantFuture` when ``expiresIn`` is `nil`, so the token is used until a server rejects it.
    public func expiration(from date: Date = Date()) -> Date {
        expiresIn.map { date.addingTimeInterval(TimeInterval($0)) } ?? .distantFuture
    }

    // MARK: Decodable
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        _ = try container.decode(String.self, forKey: .tokenType)  // Required, but its value isn't checked
        accessToken = try container.decode(String.self, forKey: .accessToken)
        expiresIn = try container.decodeIfPresent(Int.self, forKey: .expiresIn)
        refreshToken = try container.decodeIfPresent(String.self, forKey: .refreshToken)
    }
}

/// OAuth2 token response for a refresh-token exchange, which has the same fields as any other ``TokenResponse``.
public typealias RefreshTokenResponse = TokenResponse

/// Snake-case keys of the OAuth2 token response.
private enum Key: String, CodingKey {
    case accessToken = "access_token"
    case expiresIn = "expires_in"
    case refreshToken = "refresh_token"
    case tokenType = "token_type"
}
