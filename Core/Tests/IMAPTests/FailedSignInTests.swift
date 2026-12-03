// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import IMAP
import NIOCore
import NIOPosix
import Synchronization
import Testing

struct FailedSignInTests {
    //Expect: Close the connection.
    //Case: When the server rejects an OAuth token with `NO`.
    @Test(.bug("https://github.com/thunderbird/thunderbird-ios/issues/654", "IMAP: a failed sign-in leaves the connection open and cached, so later commands fail until the app restarts"))
    func authenticate_disconnects_whenServerRejectsToken() async throws {
        // Arrange
        let input: Authentication = .xoauth2("user@example.com", token: "EXPIRED")
        let expected: Bool = false

        // Act
        let actual: Bool = try await ScriptedIMAPServer.run(authenticate: "NO", login: "NO") { client in
            try? await client.authenticate(input)
            return client.isConnected
        }

        // Assert
        #expect(actual == expected)
    }

    //Expect: Close the connection.
    //Case: When `AUTHENTICATE PLAIN` and the `LOGIN` fallback are both rejected.
    @Test(.bug("https://github.com/thunderbird/thunderbird-ios/issues/654", "IMAP: a failed sign-in leaves the connection open and cached, so later commands fail until the app restarts"))
    func authenticate_disconnects_whenLoginIsRejected() async throws {
        // Arrange
        let input: Authentication = .plain("user@example.com", password: "wrong")
        let expected: Bool = false

        // Act
        let actual: Bool = try await ScriptedIMAPServer.run(authenticate: "NO", login: "NO") { client in
            try? await client.authenticate(input)
            return client.isConnected
        }

        // Assert
        #expect(actual == expected)
    }

    //Expect: Stay connected.
    //Case: When the server accepts the credential.
    @Test func authenticate_staysConnected_whenServerAcceptsCredential() async throws {
        // Arrange
        let input: Authentication = .xoauth2("user@example.com", token: "VALID")
        let expected: Bool = true

        // Act
        let actual: Bool = try await ScriptedIMAPServer.run(authenticate: "OK", login: "NO") { client in
            try? await client.authenticate(input)
            return client.isConnected
        }

        // Assert
        #expect(actual == expected)
    }

    //Expect: Try `LOGIN` on the same connection, and stay connected when it succeeds.
    //Case: When the server finishes `AUTHENTICATE PLAIN` with `NO`.
    @Test func authenticate_signsInWithLogin_whenAuthenticatePlainIsRejected() async throws {
        // Arrange
        let input: Authentication = .plain("user@example.com", password: "secret")
        let expected: Bool = true

        // Act
        let actual: Bool = try await ScriptedIMAPServer.run(authenticate: "NO", login: "OK") { client in
            try? await client.authenticate(input)
            return client.isConnected
        }

        // Assert
        #expect(actual == expected)
    }

    //Expect: Fall back to `LOGIN` only when `AUTHENTICATE` was never sent or the server finished it with `NO`.
    //Case: For each way `AUTHENTICATE PLAIN` can fail. A timeout reaches the fallback as `commandFailed`; after it the
    //  exchange may still be open, and "the client MUST send a complete command ... before initiating a new command"
    //  (https://www.rfc-editor.org/rfc/rfc9051#section-2.2.1).
    @Test(
        .bug("https://github.com/thunderbird/thunderbird-ios/issues/654", "IMAP: a failed sign-in leaves the connection open and cached, so later commands fail until the app restarts"),
        arguments: [
            (IMAPError.capabilityNotSupported("SASL-IR"), true),
            (IMAPError.authenticationFailed("Invalid credentials"), true),
            (IMAPError.commandFailed("authenticate"), false),
            (IMAPError.timedOut(seconds: 60), false),
            (IMAPError.notConnected, false)
        ])
    func fallsBackToLogin_returnsExpected_forEachFailure(_ error: IMAPError, _ expected: Bool) {
        // Act
        let actual: Bool = IMAPClient.fallsBackToLogin(after: error)

        // Assert
        #expect(actual == expected)
    }
}

/// Plain-text IMAP server that greets, advertises `SASL-IR`, `AUTH=PLAIN` and `AUTH=XOAUTH2`, and answers
/// `AUTHENTICATE` and `LOGIN` with the given states.
private final class ScriptedIMAPServer: ChannelInboundHandler, Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    /// Start a server, connect a client to it, run `body`, and shut both down.
    static func run<T>(authenticate: String, login: String, _ body: (IMAPClient) async throws -> T) async throws -> T {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        let listener: Channel = try await ServerBootstrap(group: group)
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(ScriptedIMAPServer(authenticate: authenticate, login: login))
                }
            }
            .bind(host: "127.0.0.1", port: 0)
            .get()
        let client = IMAPClient(Server(.none, hostname: "127.0.0.1", port: listener.localAddress!.port!), logger: nil)
        try await client.connect()
        let result: T = try await body(client)
        try? client.disconnect()
        try await listener.close()
        try await group.shutdownGracefully()
        return result
    }

    init(authenticate: String, login: String) {
        self.authenticate = authenticate
        self.login = login
    }

    func channelActive(context: ChannelHandlerContext) {
        write("* OK ready\r\n", context: context)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var buffer: ByteBuffer = unwrapInboundIn(data)
        let lines: [Substring] = (buffer.readString(length: buffer.readableBytes) ?? "").split(separator: "\r\n")
        for line in lines {
            let words: [Substring] = line.split(separator: " ")
            guard words.count >= 2 else { continue }
            let tag: Substring = words[0]
            switch words[1].uppercased() {
            case "CAPABILITY":
                write("* CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN AUTH=XOAUTH2\r\n\(tag) OK CAPABILITY completed\r\n", context: context)
            case "AUTHENTICATE":
                write("\(tag) \(authenticate) AUTHENTICATE completed\r\n", context: context)
            case "LOGIN":
                write("\(tag) \(login) LOGIN completed\r\n", context: context)
            default:
                write("\(tag) OK completed\r\n", context: context)
            }
        }
    }

    private let authenticate: String
    private let login: String

    private func write(_ string: String, context: ChannelHandlerContext) {
        context.writeAndFlush(wrapOutboundOut(context.channel.allocator.buffer(string: string)), promise: nil)
    }
}
