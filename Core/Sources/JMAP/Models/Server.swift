// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

/// ``JMAPClient`` requests ``Session`` from `Server`.
public struct Server: CustomStringConvertible, Equatable, Sendable {
    /// Optional credentials or token used for HTTP authentication.
    public let authorization: Authorization?
    /// The server hostname.
    public let host: String
    /// The server port (defaults to 443 for HTTPS).
    public let port: Int

    /// Creates a server configuration.
    ///
    /// - Parameters:
    ///   - authorization: Optional credentials or token used for HTTP authentication.
    ///   - host: The server hostname.
    ///   - port: The server port (defaults to 443 for HTTPS).
    public init(
        authorization: Authorization?,
        host: String,
        port: Int = 443
    ) {
        self.authorization = authorization
        self.host = host
        self.port = port
    }

    /// Required for `CustomStringConvertible` conformance.
    public var description: String { "\(host):\(port)" }
}
