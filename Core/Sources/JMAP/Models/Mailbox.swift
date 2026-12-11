// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// JMAP Mailbox models and method constructors.
///
/// This file defines the JMAP `Mailbox` model (RFC 8621 §2) and helper types, along with builders for `Mailbox/get`,
/// `Mailbox/query`, and `Mailbox/set` method calls.
///
/// References:
/// - RFC 8621 (JMAP Mail) — Mailbox object and methods: https://datatracker.ietf.org/doc/rfc8621/
/// - RFC 8620 (JMAP Core) — Core method invocation: https://datatracker.ietf.org/doc/rfc8620/

/// A mailbox container used to organize messages within an account.
///
/// Conforms to `Decodable` for decoding from JMAP responses and includes standardized roles, rights, and counts
/// as defined by JMAP Mail (RFC 8621 §2).
public struct Mailbox: CustomStringConvertible, Decodable, Equatable, Hashable, Identifiable, Sendable {
    /// Standardized mailbox roles (e.g., `inbox`, `sent`, `trash`).
    public enum Role: String, CaseIterable, CustomStringConvertible, Decodable, Identifiable, Sendable {
        case inbox, archive, drafts, sent, junk, trash

        /// Required for `CustomStringConvertible` conformance.
        public var description: String { rawValue }

        /// Required for `Identifiable` conformance.
        public var id: String { rawValue }
    }

    /// Access rights describing allowed operations on a mailbox.
    public struct Rights: Decodable, Equatable, Hashable, Sendable {
        public let mayReadItems: Bool
        public let mayAddItems: Bool
        public let mayRemoveItems: Bool
        public let maySetSeen: Bool
        public let maySetKeywords: Bool
        public let mayCreateChild: Bool
        public let mayRename: Bool
        public let mayDelete: Bool
        public let maySubmit: Bool

        public init(
            mayReadItems: Bool = true,
            mayAddItems: Bool = true,
            mayRemoveItems: Bool = true,
            maySetSeen: Bool = true,
            maySetKeywords: Bool = true,
            mayCreateChild: Bool = true,
            mayRename: Bool = true,
            mayDelete: Bool = true,
            maySubmit: Bool = true
        ) {
            self.mayReadItems = mayReadItems
            self.mayAddItems = mayAddItems
            self.mayRemoveItems = mayRemoveItems
            self.maySetSeen = maySetSeen
            self.maySetKeywords = maySetKeywords
            self.mayCreateChild = mayCreateChild
            self.mayRename = mayRename
            self.mayDelete = mayDelete
            self.maySubmit = maySubmit
        }
    }

    /// The display name of the mailbox.
    public let name: String
    /// Identifier of the parent mailbox, if any.
    public let parentID: String?
    /// The standardized role for this mailbox, when known.
    public let role: Role?
    /// Server-provided sort order for display.
    public let sortOrder: Int
    /// Total number of emails in the mailbox.
    public let totalEmails: Int
    /// Total number of threads in the mailbox.
    public let totalThreads: Int
    /// Number of unread emails in the mailbox.
    public let unreadEmails: Int
    /// Number of unread threads in the mailbox.
    public let unreadThreads: Int
    /// Whether the mailbox is subscribed for the current user.
    public let isSubscribed: Bool

    /// The effective rights for the current user on this mailbox.
    public var rights: Rights { myRights }  // Rename `myRights` to `rights`

    /// Creates a mailbox with minimal fields for client-side usage.
    ///
    /// - Parameters:
    ///   - name: The mailbox display name.
    ///   - parentID: The parent mailbox identifier, if any.
    ///   - isSubscribed: Whether the mailbox is subscribed.
    ///   - id: Optional client-provided temporary ID; a non-empty default is used if omitted.
    ///
    /// - SeeAlso: RFC 8620 — Client-provided creation ids: https://datatracker.ietf.org/doc/rfc8620/
    public init(name: String, parentID: String? = nil, isSubscribed: Bool = true, id: String? = nil) {
        self.name = name
        self.parentID = parentID
        role = nil
        sortOrder = 0
        totalEmails = 0
        totalThreads = 0
        unreadEmails = 0
        unreadThreads = 0
        self.isSubscribed = isSubscribed
        myRights = Rights()
        self.id = id ?? "NOID"  // Non-empty, client-provided temporary ID: https://jmap.io/spec/rfc8620/#section-5.3-3.3.1
    }

    let myRights: Rights

    /// Required for `CustomStringConvertible` conformance.
    public var description: String { name }

    /// Required for `Equatable` conformance.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }

    /// Required for `Hashable` conformance.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    /// Required for `Identifiable` conformance.
    public let id: String
}

/// Extends `Mailbox` with additional constructor methods.
extension Mailbox {
    /// Builds method call tuples for `Mailbox/get`, `Mailbox/query`, and `Mailbox/set`.
    /// 
    /// These types help encode the method call into the JMAP request array format.
    /// They validate parameters and build method call JSON objects.
    /// 
    /// See RFC 8621 §4 for Mailbox methods and RFC 8620 for core method call semantics.
    ///

    /// JMAP `Mailbox/get` method constructor.
    struct GetMethod: Method {
        let ids: [String]?

        /// Creates a `Mailbox/get` method.
        /// - Parameters:
        ///   - accountID: The account identifier. Must be non-empty.
        ///   - ids: Optional specific mailbox identifiers to fetch.
        ///   - id: Optional call identifier (defaults to a new UUID).
        /// - Throws: ``MethodError/accountNotFound`` when `accountID` is empty.
        init(_ accountID: String, ids: [String]? = nil, id: UUID = UUID()) throws {
            guard !accountID.isEmpty else {
                throw MethodError.accountNotFound
            }
            self.accountID = accountID
            self.ids = ids
            self.id = id
        }

        // MARK: Method
        static let name: String = "\(prefix)get"
        let accountID: String
        let id: UUID

        var object: [Any] {
            [
                Self.name,
                [
                    "accountId": accountID,
                    "ids": ids as Any
                ],
                id.uuidString
            ]
        }
    }

    /// JMAP `Mailbox/query` method constructor.
    struct QueryMethod: Method {
        let filter: Filter?
        let sortAsTree: Bool
        let filterAsTree: Bool

        /// Creates a `Mailbox/query` method.
        /// - Parameters:
        ///   - accountID: The account identifier. Must be non-empty.
        ///   - filter: Optional filter expression.
        ///   - sortAsTree: Whether to sort results as a tree.
        ///   - filterAsTree: Whether to apply the filter as a tree.
        ///   - id: Optional call identifier (defaults to a new UUID).
        /// - Throws: ``MethodError/accountNotFound`` when `accountID` is empty.
        init(_ accountID: String, filter: Filter? = nil, sortAsTree: Bool = false, filterAsTree: Bool = false, id: UUID = UUID()) throws {
            guard !accountID.isEmpty else {
                throw MethodError.accountNotFound
            }
            self.accountID = accountID
            self.filter = filter
            self.sortAsTree = sortAsTree
            self.filterAsTree = filterAsTree
            self.id = id
        }

        private var query: [String: Any] {
            var query: [String: Any] = [
                "accountId": accountID,
                "sortAsTree": sortAsTree,
                "filterAsTree": filterAsTree
            ]
            if let filter {
                query["filter"] = filter.object
            }
            return query
        }

        // MARK: Method
        static let name: String = "\(prefix)query"
        let accountID: String
        let id: UUID

        var object: [Any] {
            [
                Self.name,
                query,
                id.uuidString
            ]
        }
    }

    /// JMAP `Mailbox/set` method constructor.
    struct SetMethod: Method {
        let actions: [MethodAction]

        /// Creates a `Mailbox/set` method.
        /// - Parameters:
        ///   - accountID: The account identifier. Must be non-empty.
        ///   - actions: The create, update, and destroy operations to apply.
        ///   - id: Optional call identifier (defaults to a new UUID).
        /// - Throws: ``MethodError/accountNotFound`` when `accountID` is empty.
        init(_ accountID: String, actions: [MethodAction], id: UUID = UUID()) throws {
            guard !accountID.isEmpty else {
                throw MethodError.accountNotFound
            }
            self.accountID = accountID
            self.actions = actions
            self.id = id
        }

        // MARK: Method
        static let name: String = "\(prefix)set"
        let accountID: String
        let id: UUID

        var object: [Any] {
            var object: [String: Any] = [
                "accountId": accountID
            ]
            for action in actions {
                switch action {
                case .create(let mailbox), .update(let mailbox):
                    object["\(action)"] = mailbox
                case .destroy(let ids):
                    object["\(action)"] = ids
                }
            }
            return [
                Self.name,
                object,
                id.uuidString
            ]
        }
    }

    /// The JMAP method prefix for Mailbox methods.
    static let prefix: String = "Mailbox/"
}

/// Extemds `Mailbox` with additional filter conditions.
extension Mailbox {
    /// Filter conditions supported by `Mailbox/query`.
    public enum Condition: Filter.Condition {
        case parentId(String)
        case name(String)
        case role(Mailbox.Role)
        case hasAnyRole(Bool)
        case isSubscribed(Bool)

        // MARK: Filter.Condition
        /// The JMAP filter key string for this condition.
        public var key: String {
            switch self {
            case .parentId: "parentId"
            case .name: "name"
            case .role: "role"
            case .hasAnyRole: "hasAnyRole"
            case .isSubscribed: "isSubscribed"
            }
        }

        /// The JSON-serializable value for this condition.
        public var value: Any {
            switch self {
            case .parentId(let string), .name(let string): string
            case .role(let role): "\(role)"
            case .hasAnyRole(let bool), .isSubscribed(let bool): bool
            }
        }
    }
}
