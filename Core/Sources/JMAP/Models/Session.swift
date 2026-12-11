/// JMAP Session model.
///
/// This file defines the `Session` type that represents the JMAP Session object described by RFC 8620 (JMAP Core) Section 2.
/// It provides decoded server capabilities, primary accounts, and endpoint URL templates used to construct download and upload URLs, as well as the API and Event Source endpoints.
///
/// References:
/// - RFC 8620 (JMAP Core): https://datatracker.ietf.org/doc/rfc8620/

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// A JMAP Session object describing server capabilities, accounts, and endpoints.
///
/// The JMAP Session resource is defined by RFC 8620 (JMAP Core) Section 2. It provides the client with information about
/// available capabilities, the accounts the user may access, primary account identifiers for each capability, and URL templates
/// for API, Event Source, download, and upload endpoints.
///
/// - SeeAlso: RFC 8620 — JMAP Core Session Object: https://datatracker.ietf.org/doc/rfc8620/
public struct Session: CustomStringConvertible, Decodable, Equatable, Sendable {
    /// The authenticated user's identifier as reported by the JMAP server.
    public let username: String
    /// All accounts the user has access to, keyed by account identifier.
    public let accounts: [String: Account]
    /// Mapping of capability keys to the primary account identifier for that capability.
    public let primaryAccounts: [Capability.Key: String]
    /// Capabilities supported by the server, keyed by capability identifier (URN).
    public let capabilities: [Capability.Key: Capability]
    /// Template string used to build a download URL for blobs (RFC 8620 §6.1).
    public let downloadURLTemplate: String
    /// Template string used to build an upload URL for blobs (RFC 8620 §6.2).
    public let uploadURLTemplate: String
    /// The Event Source endpoint URL used for push-style change notifications (RFC 8620 §7.3).
    public let eventSourceURL: URL
    /// The base API endpoint URL for JMAP method calls (RFC 8620 §3).
    public let apiURL: URL

    /// Returns the ``Account`` for a given identifier.
    ///
    /// - Parameter id: The account identifier, or `nil` to always return `nil`.
    /// - Returns: The matching account if present; otherwise, `nil`.
    public func account(_ id: String?) -> Account? {
        accounts[id ?? ""]
    }

    /// Returns the primary account for a capability.
    ///
    /// - Parameter key: The capability key (e.g., `.core`, `.mail`).
    /// - Returns: The primary account for the capability if defined; otherwise, `nil`.
    public func primaryAccount(for key: Capability.Key) -> Account? {
        account(primaryAccounts[key])
    }

    /// Looks up a server capability by key.
    ///
    /// - Parameter key: The capability key (URN) to query.
    /// - Returns: The capability value if supported by the server; otherwise, `nil`.
    public func capability(for key: Capability.Key) -> Capability? {
        capabilities[key]
    }

    /// Builds a blob download URL by filling the server-provided template.
    ///
    /// Replaces placeholders `{accountId}`, `{blobId}`, `{name}`, and `{type}` in ``downloadURLTemplate`` as specified by RFC 8620 §6.1.
    ///
    /// - Parameters:
    ///   - id: The account identifier to substitute into the template.
    ///   - blob: The blob identifier to download.
    ///   - name: The suggested filename for the response.
    ///   - type: The media type (MIME type) of the blob; may be an empty string.
    /// - Returns: A fully-formed download ``URL``.
    /// - Throws: ``URLError`` with code ``URLError.Code.unsupportedURL`` if any required value is empty or the URL cannot be formed.
    /// - SeeAlso: RFC 8620 — §6.1 Downloading content: https://datatracker.ietf.org/doc/rfc8620/
    @discardableResult public func downloadURL(account id: String, blob: String, name: String, type: String) throws -> URL {
        guard !id.isEmpty, !blob.isEmpty, !name.isEmpty,
            let url: URL = URL(
                string: downloadURLTemplate.replacingOccurrences([
                    ("{accountId}", id),
                    ("{blobId}", blob),
                    ("{name}", name),
                    ("{type}", type)
                ]))
        else {
            throw URLError(.unsupportedURL)
        }
        return url
    }

    /// Builds an upload URL by filling the server-provided template.
    ///
    /// Replaces placeholder `{accountId}` in ``uploadURLTemplate`` as specified by RFC 8620 §6.2.
    ///
    /// - Parameter id: The account identifier to substitute into the template.
    /// - Returns: A fully-formed upload ``URL``.
    /// - Throws: ``URLError`` with code ``URLError.Code.unsupportedURL`` if the identifier is empty or the URL cannot be formed.
    /// - SeeAlso: RFC 8620 — §6.2 Uploading content: https://datatracker.ietf.org/doc/rfc8620/
    @discardableResult public func uploadURL(account id: String) throws -> URL {
        let uploadURLTemplate: String = uploadURLTemplate.replacingOccurrences([
            ("{accountId}", id)
        ])
        guard !id.isEmpty,
            let url: URL = URL(string: uploadURLTemplate)
        else {
            throw URLError(.unsupportedURL)
        }
        return url
    }

    /// A concise textual representation of the session, using the ``username``.
    public var description: String { username }

    /// Decodes a JMAP Session object from JSON.
    ///
    /// Maps capability and primary account keys from their string URNs to strongly-typed keys. URL templates and endpoints are decoded per RFC 8620 Session schema.
    ///
    /// - Parameter decoder: The decoder providing the Session JSON.
    public init(from decoder: any Decoder) throws {
        let container: KeyedDecodingContainer<Key> = try decoder.container(keyedBy: Key.self)
        username = try container.decode(String.self, forKey: .username)
        accounts = try container.decode([String: Account].self, forKey: .accounts)
        let primaryAccountsDictionary: [String: String] = try container.decode([String: String].self, forKey: .primaryAccounts)
        var primaryAccounts: [Capability.Key: String] = [:]
        for key in primaryAccountsDictionary.keys {
            guard let _key: Capability.Key = Capability.Key(rawValue: key) else { continue }
            primaryAccounts[_key] = primaryAccountsDictionary[key]
        }
        self.primaryAccounts = primaryAccounts
        let capabilitiesDictionary: [String: Capability] = try container.decode([String: Capability].self, forKey: .capabilities)
        var capabilities: [Capability.Key: Capability] = [:]
        for key in capabilitiesDictionary.keys {
            guard let _key: Capability.Key = Capability.Key(rawValue: key) else { continue }
            capabilities[_key] = capabilitiesDictionary[key]
        }
        self.capabilities = capabilities
        downloadURLTemplate = try container.decode(String.self, forKey: .downloadUrl)
        uploadURLTemplate = try container.decode(String.self, forKey: .uploadUrl)
        eventSourceURL = try container.decode(URL.self, forKey: .eventSourceUrl)
        apiURL = try container.decode(URL.self, forKey: .apiUrl)
    }

    /// Coding keys matching the JMAP Session JSON member names.
    private enum Key: CodingKey {
        case username, accounts, primaryAccounts, capabilities, eventSourceUrl, uploadUrl, downloadUrl, apiUrl
    }

    /// Two sessions are equal if their ``username`` values are equal.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.username == rhs.username
    }
}

/// Helper to replace multiple (target, replacement) pairs in a string in order.
private extension String {
    func replacingOccurrences(_ occurrences: [(target: Self, replacement: Self)]) -> Self {
        var string: Self = self
        for occurrence in occurrences {
            string = string.replacingOccurrences(of: occurrence.target, with: occurrence.replacement)
        }
        return string
    }
}
