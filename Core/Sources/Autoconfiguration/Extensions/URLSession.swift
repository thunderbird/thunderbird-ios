// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Extends `URLSession` with methods for discovering an email account's mail server settings through autoconfig.
extension URLSession {
    /// Query multiple autoconfig sources for a given email address.
    ///
    /// Sources are tried in order and the first that succeeds wins; individual source failures are ignored. If all fail
    /// and `queryMX` is `true`, the domain of the first MX host is derived and the sources are retried once for it.
    /// The retry looks up that domain, but placeholders such as `%EMAILADDRESS%` are still filled from `emailAddress`.
    ///
    /// - Parameters:
    ///   - emailAddress: Email address to configure.
    ///   - sources: Sources to query, in order of trust. Defaults to all sources.
    ///   - queryMX: Whether to fall back to the MX host's domain. Defaults to `true`.
    /// - Returns: The configuration and the source that provided it.
    /// - Throws: `URLError(.fileDoesNotExist)` if no source succeeds, including after the MX retry;
    ///   `URLError(.unsupportedURL)` if there are no MX records; or a DNS, network or ``domain(host:)`` error.
    public func autoconfig(_ emailAddress: String, sources: [Source] = Source.allCases, queryMX: Bool = true) async throws -> (config: ClientConfig, source: Source) {
        if let autoconfig: (config: ClientConfig, source: Source) = await firstAutoconfig(emailAddress, sources: sources) {
            return autoconfig
        }
        guard queryMX else {
            throw URLError(.fileDoesNotExist)
        }
        let records: [MXRecord] = try await DNSResolver.queryMX(emailAddress)
        guard let host: String = records.first?.host else {
            throw URLError(.unsupportedURL)
        }
        let domain: String = try await domain(host: host)
        guard let autoconfig: (config: ClientConfig, source: Source) = await firstAutoconfig(emailAddress, sources: sources, domain: domain) else {
            throw URLError(.fileDoesNotExist)
        }
        return autoconfig
    }

    /// Query a single autoconfig source using a given email address.
    ///
    /// - Parameters:
    ///   - emailAddress: Email address to configure; placeholders such as `%EMAILADDRESS%` are filled from it.
    ///   - source: The source to query.
    ///   - domain: Domain to look up instead of `emailAddress`'s host, such as one derived from an MX host. Defaults to
    ///     `nil`, which uses the address's host.
    /// - Returns: The decoded configuration and the data behind it: the translated JSON, then the original XML.
    /// - Throws: `URLError(.fileDoesNotExist)` on HTTP 404, `URLError(.unsupportedURL)` on any other non-200 response,
    ///   or a parsing, decoding or network error.
    public func autoconfig(_ emailAddress: String, source: Source, domain: String? = nil) async throws -> (config: ClientConfig, data: (Data, Data)) {
        let url: URL = try .autoconfig(emailAddress, source: source, domain: domain)
        let data: (Data, URLResponse) = try await data(from: url)
        switch (data.1 as? HTTPURLResponse)?.statusCode {
        case 200:
            let json: Data = try XMLToJSONParser(emailAddress, data: data.0).data
            let container: Container = try JSONDecoder().decode(Container.self, from: json)
            return (container.clientConfig, (json, data.0))
        case 404:
            throw URLError(.fileDoesNotExist)
        default:
            throw URLError(.unsupportedURL)
        }
    }

    /// The first source, in order, that has a configuration for `emailAddress`, ignoring individual source failures.
    ///
    /// - Parameters:
    ///   - emailAddress: Email address to configure.
    ///   - sources: Sources to query, in order of trust.
    ///   - domain: Domain to look up instead of `emailAddress`'s host. Defaults to `nil`.
    /// - Returns: The configuration and the source that provided it, or `nil` if no source has one.
    private func firstAutoconfig(_ emailAddress: String, sources: [Source], domain: String? = nil) async -> (config: ClientConfig, source: Source)? {
        for source in sources {
            guard let config: ClientConfig = try? await autoconfig(emailAddress, source: source, domain: domain).config else { continue }
            return (config, source)
        }
        return nil
    }

    private struct Container: Decodable {
        let clientConfig: ClientConfig
    }
}

/// Extends `URLSession` with domain name parsing based on the Public Suffix List.
extension URLSession {
    /// Derive the registrable domain of a host name using the [Public Suffix List](https://publicsuffix.org).
    ///
    /// - Parameter host: A host name, such as an MX record host.
    /// - Returns: The registrable domain, e.g. `example.co.uk` for `mail.example.co.uk`.
    /// - Throws: `URLError(.dnsLookupFailed)` if no public suffix matches, or a network or parsing error.
    public func domain(host: String) async throws -> String {
        let suffixList: [String] = try await suffixList()
        let parser: DomainParser = try DomainParser(host: host, suffixList: suffixList)
        return parser.domain
    }

    /// Download and parse the Public Suffix List.
    ///
    /// - Returns: The suffix entries.
    /// - Throws: A network error, or a ``SuffixListParser`` error.
    func suffixList() async throws -> [String] {
        let data: (Data, URLResponse) = try await data(from: .suffixList)
        let suffixList: [String] = try SuffixListParser(data: data.0).suffixList
        return suffixList
    }
}

/// Extends `URLSession` with requests to an OAuth2 token endpoint.
extension URLSession {
    /// Send a request to an OAuth2 token endpoint and decode its response.
    ///
    /// - Parameter request: A request built with `URLRequest.token(_:code:pkce:)` or `URLRequest.refreshToken(_:refreshToken:)`.
    /// - Returns: The successful response.
    /// - Throws: ``TokenError``, or a `DecodingError` if a 2xx response isn't a valid token response.
    public func token(_ request: URLRequest) async throws -> TokenResponse {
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
    static func decodeToken(_ data: Data, response: URLResponse) throws -> TokenResponse {
        let statusCode: Int = (response as? HTTPURLResponse)?.statusCode ?? 200
        if let error: ErrorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
            throw TokenError.server(code: error.error, description: error.errorDescription, statusCode: statusCode)
        }
        guard (200..<300).contains(statusCode) else {
            throw TokenError.httpStatus(statusCode)
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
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
