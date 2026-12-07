// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Successful OAuth2 token response for an authorization-code exchange (`access_token`, `expires_in`, `refresh_token`).
///
/// `access_token` and `token_type` are required; the value of `token_type` isn't checked, as in AppAuth on Android.
public struct TokenResponse: Decodable {
    /// Bearer token used to authenticate to the mail server.
    public let accessToken: String
    /// Access token lifetime in seconds, or `nil` if the server didn't say; see ``expiration(from:)``.
    public let expiresIn: Int?
    /// Token used to obtain a new access token, or `nil` if the server didn't issue one; see ``RefreshTokenResponse``.
    public let refreshToken: String?

    /// When the access token expires, counting ``expiresIn`` from `date`.
    ///
    /// - Returns: `Date.distantFuture` when ``expiresIn`` is `nil`, so the token is used until a server rejects it.
    public func expiration(from date: Date = Date()) -> Date {
        Date(expiresIn: expiresIn, from: date)
    }

    // MARK: Decodable
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        try container.requireTokenType()
        accessToken = try container.decode(String.self, forKey: .accessToken)
        expiresIn = try container.decodeIfPresent(Int.self, forKey: .expiresIn)
        refreshToken = try container.decodeIfPresent(String.self, forKey: .refreshToken)
    }
}

/// OAuth2 token response for a refresh-token exchange.
///
/// A refresh token in the response replaces the one that was sent; the server "MAY issue a new refresh token"
/// ([RFC 6749, section 6](https://www.rfc-editor.org/rfc/rfc6749#section-6)).
public struct RefreshTokenResponse: Decodable {
    /// Bearer token used to authenticate to the mail server.
    public let accessToken: String
    /// Access token lifetime in seconds, or `nil` if the server didn't say; see ``expiration(from:)``.
    public let expiresIn: Int?
    /// The refresh token to use from now on; `nil` when the server didn't issue a new one.
    public let refreshToken: String?

    /// When the access token expires, counting ``expiresIn`` from `date`.
    ///
    /// - Returns: `Date.distantFuture` when ``expiresIn`` is `nil`, so the token is used until a server rejects it.
    public func expiration(from date: Date = Date()) -> Date {
        Date(expiresIn: expiresIn, from: date)
    }

    // MARK: Decodable
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        try container.requireTokenType()
        accessToken = try container.decode(String.self, forKey: .accessToken)
        expiresIn = try container.decodeIfPresent(Int.self, forKey: .expiresIn)
        refreshToken = try container.decodeIfPresent(String.self, forKey: .refreshToken)
    }
}

/// Error from an OAuth2 token endpoint, or from reaching it.
public enum TokenError: CustomStringConvertible, Equatable, Error {
    /// The server returned an RFC 6749 (section 5.2) error response, such as `invalid_grant`.
    case server(code: String, description: String?, statusCode: Int)
    /// The server returned a non-2xx status without an error response that could be decoded.
    case httpStatus(Int)
    /// The request didn't reach the server or no response came back.
    case network(URLError)

    /// Whether the same request might succeed later: a network failure, a 5xx or 429 status, or a
    /// `server_error` or `temporarily_unavailable` error code. Anything else fails again if retried.
    ///
    /// - Note: AppAuth on Android treats only network failures as temporary, so an outage signs the user out there.
    ///   Here an outage is retried and keeps the stored sign-in.
    public var isTemporary: Bool {
        switch self {
        case .server(let code, _, let statusCode):
            ["server_error", "temporarily_unavailable"].contains(code) || Self.isTemporary(statusCode)
        case .httpStatus(let statusCode): Self.isTemporary(statusCode)
        case .network: true
        }
    }

    /// Whether the user has to sign in again because the grant or refresh token is no longer valid (`invalid_grant`).
    public var requiresSignIn: Bool {
        switch self {
        case .server(let code, _, _): code == "invalid_grant"
        default: false
        }
    }

    private static func isTemporary(_ statusCode: Int) -> Bool {
        statusCode == 429 || (500..<600).contains(statusCode)
    }

    // MARK: CustomStringConvertible
    public var description: String {
        switch self {
        case .server(let code, let description, let statusCode):
            "Token endpoint error \(code) (HTTP \(statusCode))" + (description.map { ": \($0)" } ?? "")
        case .httpStatus(let statusCode): "Token endpoint returned HTTP \(statusCode)"
        case .network(let error): "Token endpoint unreachable: \(error.localizedDescription)"
        }
    }
}

/// Extends `URLSession` with requests to an OAuth2 token endpoint.
extension URLSession {
    /// Send a request to an OAuth2 token endpoint and decode its response.
    ///
    /// - Parameter request: A request built with `URLRequest.token(_:code:pkce:)` or `URLRequest.refreshToken(_:refreshToken:)`.
    /// - Returns: The decoded successful response.
    /// - Throws: ``TokenError``, or a `DecodingError` if a 2xx response isn't a valid token response.
    public func token<Response: Decodable>(_ request: URLRequest) async throws -> Response {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await self.data(for: request)
        } catch let error as URLError {
            throw TokenError.network(error)
        }
        return try Self.decodeToken(data, response: response)
    }

    /// Decode a token endpoint response, checking for an error response before the status code and the success body.
    static func decodeToken<Response: Decodable>(_ data: Data, response: URLResponse) throws -> Response {
        let statusCode: Int = (response as? HTTPURLResponse)?.statusCode ?? 200
        if let error: ErrorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
            throw TokenError.server(code: error.error, description: error.errorDescription, statusCode: statusCode)
        }
        guard (200..<300).contains(statusCode) else {
            throw TokenError.httpStatus(statusCode)
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }

    /// RFC 6749 (section 5.2) error response.
    private struct ErrorResponse: Decodable {
        let error: String
        let errorDescription: String?

        enum CodingKeys: String, CodingKey {
            case error
            case errorDescription = "error_description"
        }
    }
}

/// Snake-case keys of the OAuth2 token response.
private enum Key: String, CodingKey {
    case accessToken = "access_token"
    case expiresIn = "expires_in"
    case refreshToken = "refresh_token"
    case tokenType = "token_type"
}

private extension KeyedDecodingContainer<Key> {
    /// Throw a `DecodingError` if `token_type` is missing. Its value isn't checked, as in AppAuth on Android.
    func requireTokenType() throws {
        _ = try decode(String.self, forKey: .tokenType)
    }
}

private extension Date {
    init(expiresIn: Int?, from date: Date) {
        self = expiresIn.map { date.addingTimeInterval(TimeInterval($0)) } ?? .distantFuture
    }
}
