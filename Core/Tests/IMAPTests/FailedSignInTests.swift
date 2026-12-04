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
    //Case: When the server rejects the credential: an OAuth token with `NO`, or a password with `NO` to both
    //  `AUTHENTICATE PLAIN` and the `LOGIN` that follows it.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/ac1f0e85f63c1b600ac443d1fb2d939bffff7de5/mail/protocols/imap/src/test/java/com/fsck/k9/mail/store/imap/RealImapConnectionTest.kt#L378-L391
    @Test(
        .bug("https://github.com/thunderbird/thunderbird-ios/issues/654", "IMAP: a failed sign-in leaves the connection open and cached, so later commands fail until the app restarts"),
        arguments: [
            Authentication.xoauth2("user@example.com", token: "EXPIRED"),
            Authentication.plain("user@example.com", password: "wrong")
        ])
    func authenticate_disconnects_whenServerRejectsCredential(_ input: Authentication) async throws {
        // Arrange
        let server = try await ScriptedIMAPServer(authenticate: "NO", login: "NO")
        let client: IMAPClient = try await server.connectedClient()
        let expected: Bool = false

        // Act
        try? await client.authenticate(input)
        let actual: Bool = client.isConnected

        // Assert
        #expect(actual == expected)

        try await server.shutdown()
    }

    //Expect: Stay connected.
    //Case: When the server accepts the credential.
    @Test func authenticate_staysConnected_whenServerAcceptsCredential() async throws {
        // Arrange
        let server = try await ScriptedIMAPServer(authenticate: "OK")
        let client: IMAPClient = try await server.connectedClient()
        let input: Authentication = .xoauth2("user@example.com", token: "VALID")
        let expected: Bool = true

        // Act
        try? await client.authenticate(input)
        let actual: Bool = client.isConnected

        // Assert
        #expect(actual == expected)

        try? client.disconnect()
        try await server.shutdown()
    }

    //Expect: Sign in with `LOGIN` on the same connection.
    //Case: When the server ends `AUTHENTICATE PLAIN` with `NO` and accepts `LOGIN`.
    @Test func authenticate_staysConnected_whenLoginSucceedsAfterAuthenticatePlainIsRejected() async throws {
        // Arrange
        let server = try await ScriptedIMAPServer(authenticate: "NO", login: "OK")
        let client: IMAPClient = try await server.connectedClient()
        let input: Authentication = .plain("user@example.com", password: "secret")
        let expected: Bool = true

        // Act
        try? await client.authenticate(input)
        let actual: Bool = client.isConnected

        // Assert
        #expect(actual == expected)

        try? client.disconnect()
        try await server.shutdown()
    }

    //Expect: Send no `LOGIN`.
    //Case: When `AUTHENTICATE PLAIN` fails any other way than `NO`, here with `BAD`. A timeout reaches the same code as
    //  the same error, and after one the exchange may still be open: "the client MUST send a complete command ...
    //  before initiating a new command" (https://www.rfc-editor.org/rfc/rfc9051#section-2.2.1).
    @Test(.bug("https://github.com/thunderbird/thunderbird-ios/issues/654", "IMAP: a failed sign-in leaves the connection open and cached, so later commands fail until the app restarts"))
    func authenticate_doesNotSendLogin_whenAuthenticatePlainFailsWithoutNO() async throws {
        // Arrange
        let server = try await ScriptedIMAPServer(authenticate: "BAD", login: "OK")
        let client: IMAPClient = try await server.connectedClient()
        let input: Authentication = .plain("user@example.com", password: "secret")
        let expected: [String] = ["CAPABILITY", "AUTHENTICATE"]

        // Act
        try? await client.authenticate(input)
        let actual: [String] = server.receivedCommands

        // Assert
        #expect(actual == expected)

        try await server.shutdown()
    }

    //Expect: Close the connection.
    //Case: When the connection opens but the server refuses `CAPABILITY`.
    @Test func connect_disconnects_whenCapabilitiesCannotBeRead() async throws {
        // Arrange
        let server = try await ScriptedIMAPServer(capability: "NO")
        let client = IMAPClient(server.address, logger: nil)
        let expected: Bool = false

        // Act
        try? await client.connect()
        let actual: Bool = client.isConnected

        // Assert
        #expect(actual == expected)

        try await server.shutdown()
    }
}

/// Plain-text IMAP server on `127.0.0.1`: greets, advertises `SASL-IR`, `AUTH=PLAIN` and `AUTH=XOAUTH2`, answers
/// `CAPABILITY`, `AUTHENTICATE` and `LOGIN` with the given states, and notes the commands it receives.
private final class ScriptedIMAPServer: Sendable {
    /// Where to reach the server, without connection security.
    var address: Server { Server(.none, hostname: "127.0.0.1", port: listener.localAddress!.port!) }

    /// The name of each command received so far, in order.
    var receivedCommands: [String] { recorder.commands.withLock { $0 } }

    init(capability: String = "OK", authenticate: String = "NO", login: String = "NO") async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        let recorder = Recorder()
        self.group = group
        self.recorder = recorder
        listener = try await ServerBootstrap(group: group)
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(
                        Handler(states: ["CAPABILITY": capability, "AUTHENTICATE": authenticate, "LOGIN": login]) { command in
                            recorder.commands.withLock { $0.append(command) }
                        })
                }
            }
            .bind(host: "127.0.0.1", port: 0)
            .get()
    }

    func connectedClient() async throws -> IMAPClient {
        let client = IMAPClient(address, logger: nil)
        try await client.connect()
        return client
    }

    func shutdown() async throws {
        try await listener.close()
        try await group.shutdownGracefully()
    }

    private let group: EventLoopGroup
    private let listener: Channel
    private let recorder: Recorder

    private final class Recorder: Sendable {
        let commands: Mutex<[String]> = Mutex([])
    }

    private final class Handler: ChannelInboundHandler {
        typealias InboundIn = ByteBuffer
        typealias OutboundOut = ByteBuffer

        init(states: [String: String], onCommand: @escaping @Sendable (String) -> Void) {
            self.states = states
            self.onCommand = onCommand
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
                let command: String = words[1].uppercased()
                onCommand(command)
                if command == "CAPABILITY" {
                    write("* CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN AUTH=XOAUTH2\r\n", context: context)
                }
                write("\(words[0]) \(states[command] ?? "OK") \(command) completed\r\n", context: context)
            }
        }

        private let states: [String: String]
        private let onCommand: @Sendable (String) -> Void

        private func write(_ string: String, context: ChannelHandlerContext) {
            context.writeAndFlush(wrapOutboundOut(context.channel.allocator.buffer(string: string)), promise: nil)
        }
    }
}
