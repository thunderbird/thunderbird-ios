// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Standard request object, part of [JMAP core](https://jmap.io/spec/rfc8620/#section-5)
public protocol Method: Identifiable {
    /// The name of the JMAP method.
    static var name: String { get }
    /// The account ID on which the method is invoked.
    var accountID: String { get }
    /// Default implementation: `[.core, .mail]`
    var using: [Capability.Key] { get }
    /// The method call tuple as an array: [methodName, arguments, callId].
    var object: [Any] { get }

    // MARK: Identifiable
    var id: UUID { get }
}

/// Extends `Method` with capabilities used by most mail-related methods.
extension Method {
    public var using: [Capability.Key] { [.core, .mail] }
}

/// Minimal `Core/echo` method, useful for connectivity checks.
struct EchoMethod: Method {
    static let name: String = "Core/echo"
    let accountID: String = ""
    let id: UUID

    /// Creates a new echo method with a random call identifier by default.
    /// - Parameter id: Optional call identifier.
    init(id: UUID = UUID()) throws {
        self.id = id
    }

    /// The method call tuple
    var object: [Any] {
        [
            Self.name,
            [
                "hello": true
            ],
            id.uuidString
        ]
    }
}
