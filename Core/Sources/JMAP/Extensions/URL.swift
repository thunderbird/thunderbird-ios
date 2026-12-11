// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Extends `URL` with constructors for the JMAP Session endpoint and a generic HTTPS URL builder.
extension URL {

    /// Constructs the `Session` endpoint URL (`/jmap/session`) for the given host and optional port.
    ///
    /// All other JMAP endpoints and templates are discovered via the Session resource.
    /// - Parameters:
    ///   - host: The JMAP service host name.
    ///   - port: Optional port; defaults to 443.
    /// - Returns: The Session endpoint URL.
    /// - Throws: ``URLError`` if the host is empty or the URL cannot be formed.
    public static func jmapSession(host: String, port: Int? = nil) throws -> Self {
        try jmap(host: host, port: port, path: "jmap/session")
    }

    /// Builds an HTTPS URL from host, optional port, and path.
    /// - Parameters:
    ///   - host: The host name (required).
    ///   - port: Optional port number.
    ///   - path: Optional path beginning with `/` (prefixed if missing).
    /// - Returns: A constructed URL.
    /// - Throws: ``URLError`` for invalid inputs.
    static func jmap(host: String, port: Int? = nil, path: String? = nil) throws -> Self {
        var components: URLComponents = URLComponents()
        components.scheme = "https"
        guard !host.isEmpty else {
            throw URLError(.cannotFindHost)
        }
        components.host = host
        components.port = port
        if let path, !path.isEmpty {
            components.path = path.hasPrefix("/") ? path : "/\(path)"
        }
        guard let url: Self = components.url else {
            throw URLError(.unsupportedURL)
        }
        return url
    }
}
