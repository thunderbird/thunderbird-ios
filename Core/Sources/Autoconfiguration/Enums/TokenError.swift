// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Error from an OAuth2 token endpoint, or from reaching it.
public enum TokenError: CustomStringConvertible, Equatable, Error {
    /// The server returned an RFC 6749 (section 5.2) error response, such as `invalid_grant`.
    case server(code: String, description: String?, statusCode: Int)
    /// The server returned a non-2xx status without an error response that could be decoded.
    case httpStatus(Int)
    /// The request didn't reach the server or no response came back.
    case network(URLError)

    /// Whether the same request might succeed later: a network failure, a 5xx or 429 status, or a
    /// `server_error` or `temporarily_unavailable` error code. Anything else fails again if retried, and so does
    /// `invalid_grant` whatever its status (see ``requiresSignIn``).
    ///
    /// - Note: AppAuth on Android treats only network failures as temporary, so an outage signs the user out there.
    ///   Here an outage is retried and keeps the stored sign-in.
    public var isTemporary: Bool {
        switch self {
        case .server(let code, _, let statusCode):
            !requiresSignIn && (["server_error", "temporarily_unavailable"].contains(code) || Self.isTemporary(statusCode))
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
