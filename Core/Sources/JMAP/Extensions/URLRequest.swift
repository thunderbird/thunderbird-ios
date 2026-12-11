// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Extends `URLRequest` with constructors and header setters for building
/// JMAP API and Session requests in accordance with RFC 8620
/// https://datatracker.ietf.org/doc/rfc8620/
extension URLRequest {

    /// Request one or more operations from a  JMAP service.
    /// - Parameter methods: One or more ``Method``s for JMAP service to perform
    /// - Parameter url: API endpoint URL from ``Session``
    /// - Parameter authorization: ``Authorization`` credentials or token for request header
    /// - Returns: `URLRequest` configured to  POST to JMAP service provider
    /// - Throws: ``MethodError/unknownMethod`` when `methods` is empty, or ``URLError`` for authentication issues.
    public static func jmapAPI(_ methods: [any Method], url: URL, authorization: Authorization) throws -> Self {
        guard !methods.isEmpty else {
            throw MethodError.unknownMethod
        }
        guard !authorization.isEmpty else {
            throw URLError(.userAuthenticationRequired)
        }
        let object: [String: Any] = [
            "using": methods.using.map { $0.id },
            "methodCalls": methods.map { $0.object }
        ]
        var request: Self = Self(url: url)
        request.setJMAPHeaders(authorization: authorization)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: object)
        return request
    }

    /// Request JMAP session object from a service provider.
    /// - Parameter server: `Server` configuration for JMAP service provider
    /// - Returns: A configured `URLRequest`.
    /// - Throws: `URLError` when authorization is missing.
    public static func jmapSession(server: Server) throws -> Self {
        try jmapSession(host: server.host, port: server.port, authorization: server.authorization ?? .empty)
    }

    /// Request JMAP session object from a service provider.
    /// - Parameter host: Host name of the JMAP service provider; e.g., `api.fastmail.com`
    /// - Parameter authorization: `Authorization` credentials or token for request header
    /// - Returns: `URLRequest` configured to GET an authenticated session with a JMAP service provider
    public static func jmapSession(host: String, port: Int? = nil, authorization: Authorization) throws -> Self {
        guard !authorization.isEmpty else {
            throw URLError(.userAuthenticationRequired)
        }
        var request: Self = Self(url: try .jmapSession(host: host, port: port))
        request.setJMAPHeaders(authorization: authorization)
        return request
    }

    /// Sets standard JMAP HTTP headers on the request (Authorization, Accept-Language, Content-Type, Accept).
    /// - Parameter authorization: The authorization value to set in the `Authorization` header.
    mutating func setJMAPHeaders(authorization: Authorization) {
        setAuthorization(authorization)
        setAcceptLanguage()
        setContentType()
        setAccept()
    }

    /// Sets the `Authorization` header using the provided value.
    mutating func setAuthorization(_ value: Authorization) {
        setValue(value.description, forHTTPHeaderField: "Authorization")
    }

    /// Sets the `Accept-Language` header to request localized user-visible strings
    /// (RFC 8620 §3.8) - https://jmap.io/spec-core.html#localisation-of-user-visible-strings
    mutating func setAcceptLanguage(_ value: String = Locale.acceptedLanguages()) {
        setValue(value, forHTTPHeaderField: "Accept-Language")
    }

    /// Sets the `Content-Type` header for JSON payloads.
    mutating func setContentType(_ value: String = "application/json; charset=utf-8") {
        setValue(value, forHTTPHeaderField: "Content-Type")
    }

    /// Sets the `Accept` header to indicate JSON responses are expected.
    mutating func setAccept(_ value: String = "application/json") {
        setValue(value, forHTTPHeaderField: "Accept")
    }
}

/// Collects the unique capability keys required by the included methods for the JMAP array.
private extension [any Method] {
    // Compile unique list of all capabilities used by methods in request
    var using: [Capability.Key] {
        var using: Set<Capability.Key> = []
        for key in map({ $0.using }).joined() {
            using.insert(key)
        }
        return using.map { $0 }
    }
}
