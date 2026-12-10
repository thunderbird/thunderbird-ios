// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import IMAP
import Foundation
import NIOCore
import NIOPosix
import Synchronization
import Testing

struct TokenRetryTests {
    //Expect: Sign in again with a new token.
    //Case: When the server rejects the first token with status 400.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/a58f69a1f89b09007544c14d13f48177c2455ecc/mail/protocols/imap/src/test/java/com/fsck/k9/mail/store/imap/RealImapConnectionTest.kt#L428
    @Test func authenticateWith_retriesWithNewToken_whenStatusIs400() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.status400), .accept]
        let expected = ["token", "token2"]

        // Act
        let actual = try await Self.signIn(replies: input).sent

        // Assert
        #expect(actual == expected)
    }

    //Expect: Sign in again with a new token.
    //Case: When the server's error result isn't valid JSON.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/a58f69a1f89b09007544c14d13f48177c2455ecc/mail/protocols/imap/src/test/java/com/fsck/k9/mail/store/imap/RealImapConnectionTest.kt#L448
    @Test func authenticateWith_retriesWithNewToken_whenErrorResultIsInvalidJSON() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.invalidJSON), .accept]
        let expected = ["token", "token2"]

        // Act
        let actual = try await Self.signIn(replies: input).sent

        // Assert
        #expect(actual == expected)
    }

    //Expect: Sign in again with a new token.
    //Case: When the server's error result has no status.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/a58f69a1f89b09007544c14d13f48177c2455ecc/mail/protocols/imap/src/test/java/com/fsck/k9/mail/store/imap/RealImapConnectionTest.kt#L469
    @Test func authenticateWith_retriesWithNewToken_whenErrorResultHasNoStatus() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.missingStatus), .accept]
        let expected = ["token", "token2"]

        // Act
        let actual = try await Self.signIn(replies: input).sent

        // Assert
        #expect(actual == expected)
    }

    //Expect: Throw `authenticationFailed` with the server's text after one retry.
    //Case: When the server rejects the new token too.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/a58f69a1f89b09007544c14d13f48177c2455ecc/mail/protocols/imap/src/test/java/com/fsck/k9/mail/store/imap/RealImapConnectionTest.kt#L490
    @Test func authenticateWith_throwsAuthenticationFailed_whenRetryIsRejected() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.notJSON), .reject(challenge: Challenge.otherNotJSON), .accept]

        // Act & Assert
        await #expect {
            _ = try await Self.signIn(replies: input)
        } throws: { error in
            guard case .authenticationFailed(let text, _) = error as? IMAPError else { return false }
            return text == "SASL authentication failed"
        }
    }

    //Expect: Throw `authenticationFailed` with the server's text.
    //Case: When the server rejects the token with status 401.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/a58f69a1f89b09007544c14d13f48177c2455ecc/mail/protocols/imap/src/test/java/com/fsck/k9/mail/store/imap/RealImapConnectionTest.kt#L410
    @Test func authenticateWith_throwsAuthenticationFailed_whenStatusIs401() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.status401), .accept]

        // Act & Assert
        await #expect {
            _ = try await Self.signIn(replies: input)
        } throws: { error in
            guard case .authenticationFailed(let text, _) = error as? IMAPError else { return false }
            return text == "SASL authentication failed"
        }
    }

    //Expect: End up signed in with the connection open.
    //Case: When the server accepts the new token.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/a58f69a1f89b09007544c14d13f48177c2455ecc/mail/protocols/imap/src/test/java/com/fsck/k9/mail/store/imap/RealImapConnectionTest.kt#L428
    @Test func authenticateWith_staysConnected_whenRetryIsAccepted() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.status400), .accept]

        // Act
        let actual = try await Self.signIn(replies: input).isConnected

        // Assert
        #expect(actual)
    }

    //Expect: Throw the error from getting the new token.
    //Case: When the server rejects the token, and a new one can't be fetched.
    @Test func authenticateWith_throwsCredentialError_whenNewTokenCantBeFetched() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.status400), .accept]

        // Act & Assert
        await #expect(throws: TokenUnavailable.self) {
            _ = try await Self.signIn(replies: input, newToken: { throw TokenUnavailable() })
        }
    }

    //Expect: Send only the first token, without retrying.
    //Case: When the server rejects the token with a status other than 400.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/a58f69a1f89b09007544c14d13f48177c2455ecc/mail/protocols/imap/src/test/java/com/fsck/k9/mail/store/imap/RealImapConnectionTest.kt#L410
    @Test func authenticateWith_doesNotRetry_whenStatusIs401() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.status401), .accept]
        let expected = ["token"]

        // Act
        let actual = try await Self.signIn(replies: input, ignoringErrors: true).sent

        // Assert
        #expect(actual == expected)
    }

    //Expect: Send the token once, without retrying.
    //Case: When the server rejects it and there's no new token, for example because there's no refresh token.
    @Test func authenticateWith_doesNotRetry_whenNoNewTokenIsAvailable() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.status400), .accept]
        let expected = ["token"]

        // Act
        let actual = try await Self.signIn(replies: input, newToken: { "token" }, ignoringErrors: true).sent

        // Assert
        #expect(actual == expected)
    }

    //Expect: Send the first token only.
    //Case: When the server accepts it.
    @Test func authenticateWith_sendsOneToken_whenFirstTokenIsAccepted() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.accept]
        let expected = ["token"]

        // Act
        let actual = try await Self.signIn(replies: input).sent

        // Assert
        #expect(actual == expected)
    }

    //Expect: Report the token as rejected, without retrying.
    //Case: When the server rejects it with a status that a new token can't fix.
    @Test func authenticateWith_invalidatesToken_whenStatusIs401() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.status401), .accept]
        let expected = ["token"]

        // Act
        let actual = try await Self.signIn(replies: input, ignoringErrors: true).invalidated

        // Assert
        #expect(actual == expected)
    }

    //Expect: Report both tokens as rejected.
    //Case: When the server rejects the new token too.
    @Test func authenticateWith_invalidatesBothTokens_whenRetryIsRejected() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.reject(challenge: Challenge.status400), .reject(challenge: Challenge.status400)]
        let expected = ["token", "token2"]

        // Act
        let actual = try await Self.signIn(replies: input, ignoringErrors: true).invalidated

        // Assert
        #expect(actual == expected)
    }

    //Expect: Report no token as rejected.
    //Case: When the server accepts the first token.
    @Test func authenticateWith_invalidatesNothing_whenFirstTokenIsAccepted() async throws {
        // Arrange
        let input: [ScriptedIMAPServer.Reply] = [.accept]
        let expected: [String] = []

        // Act
        let actual = try await Self.signIn(replies: input).invalidated

        // Assert
        #expect(actual == expected)
    }

    /// Sign in to a ``ScriptedIMAPServer`` that answers each `AUTHENTICATE` with the next of `replies`, offering
    /// `token` first and `newToken` once a token has been invalidated.
    ///
    /// The token follows the number of invalidations, as thunderbird-android's `TestTokenProvider` does.
    ///
    /// - Returns: The tokens the server received and the tokens the client invalidated, each in order, and whether
    ///   the client was still connected at the end.
    private static func signIn(
        replies: [ScriptedIMAPServer.Reply],
        newToken: () throws -> String = { "token2" },
        ignoringErrors: Bool = false
    ) async throws -> (sent: [String], invalidated: [String], isConnected: Bool) {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        let script = ScriptedIMAPServer.Script(replies: replies)
        let listener: Channel = try await ScriptedIMAPServer.listen(on: group, script: script)
        let client = IMAPClient(Server(.none, hostname: "127.0.0.1", port: listener.localAddress!.port!), logger: nil)
        let invalidated = Mutex<[String]>([])
        var failure: Error?
        do {
            try await client.connect()
            try await client.authenticate {
                try .xoauth2("user@example.com", token: invalidated.withLock { $0.isEmpty } ? "token" : newToken())
            } invalidate: { rejected in
                guard case .xoauth2(_, let token) = rejected else { return }
                invalidated.withLock { $0.append(token) }
            }
        } catch {
            failure = error
        }
        let isConnected: Bool = client.isConnected
        try? client.disconnect()
        try await listener.close()
        try await group.shutdownGracefully()
        if let failure, !ignoringErrors {
            throw failure  // Otherwise the test checks what was sent, not how it ended
        }
        return (script.tokens, invalidated.withLock { $0 }, isConnected)
    }
}

/// Thrown by a test's token source when it can't produce a new token, as a failed refresh would.
private struct TokenUnavailable: Error {}

struct SuggestsNewTokenTests {
    //Expect: Suggest a new token.
    //Case: When the server rejected a token with status 400, no status, or no error result at all.
    @Test(arguments: [
        IMAPError.authenticationFailed("SASL authentication failed", failure: try! JSONDecoder().decode(AuthenticationFailure.self, from: Data(#"{"status":"400"}"#.utf8))),
        .authenticationFailed("SASL authentication failed", failure: nil)
    ])
    func suggestsNewToken_returnsTrue_whenStatusIs400OrMissing(input: IMAPError) {
        // Act
        let actual = input.suggestsNewToken

        // Assert
        #expect(actual)
    }

    //Expect: Don't suggest a new token.
    //Case: When the status isn't 400, or the error isn't a rejected credential.
    @Test(arguments: [
        IMAPError.authenticationFailed("SASL authentication failed", failure: try! JSONDecoder().decode(AuthenticationFailure.self, from: Data(#"{"status":"401"}"#.utf8))),
        .commandFailed("AUTHENTICATE failed"),
        .timedOut(seconds: 60)
    ])
    func suggestsNewToken_returnsFalse_whenStatusIsNot400(input: IMAPError) {
        // Act
        let actual = input.suggestsNewToken

        // Assert
        #expect(!actual)
    }
}

/// thunderbird-android's `XOAuth2ChallengeParserTestData`, base64-encoded as a server sends them.
private enum Challenge {
    static let status400: String = encode(#"{"status":"400","schemes":"bearer mac","scope":"https://mail.google.com/"}"#)
    static let status401: String = encode(#"{"status":"401","schemes":"bearer mac","scope":"https://mail.google.com/"}"#)
    static let missingStatus: String = encode(#"{"schemes":"bearer mac","scope":"https://mail.google.com/"}"#)
    static let invalidJSON: String = encode(#"{"status":"401","schemes":"bearer mac","scope":"https://mail.google.com/""#)
    /// The arbitrary challenges in thunderbird-android's "with old token throws exception if retry fails" test.
    static let notJSON: String = encode("r3j3krj3irj3oir3ojo")
    static let otherNotJSON: String = encode("433ba3a3a")

    private static func encode(_ string: String) -> String { Data(string.utf8).base64EncodedString() }
}

/// Plain-text IMAP server that advertises `SASL-IR` and `AUTH=XOAUTH2`, and answers each `AUTHENTICATE` with the next
/// scripted ``Reply``. Every command other than `CAPABILITY` and `AUTHENTICATE` gets `OK`.
private final class ScriptedIMAPServer: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    enum Reply {
        case accept
        /// Send `challenge` as the error result, wait for the client's empty response, then answer `NO`.
        case reject(challenge: String)
    }

    /// The scripted replies, and the tokens received; shared across the server's event loop and the test.
    final class Script: Sendable {
        init(replies: [Reply]) {
            state = Mutex((replies: replies, tokens: []))
        }

        var tokens: [String] { state.withLock { $0.tokens } }

        fileprivate func next(token: String) -> Reply {
            state.withLock { state in
                state.tokens.append(token)
                return state.replies.isEmpty ? .accept : state.replies.removeFirst()
            }
        }

        private let state: Mutex<(replies: [Reply], tokens: [String])>
    }

    static func listen(on group: EventLoopGroup, script: Script) async throws -> Channel {
        try await ServerBootstrap(group: group)
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(ScriptedIMAPServer(script: script))
                }
            }
            .bind(host: "127.0.0.1", port: 0)
            .get()
    }

    init(script: Script) {
        self.script = script
    }

    func channelActive(context: ChannelHandlerContext) {
        write("* OK ready\r\n", context: context)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var buffer: ByteBuffer = unwrapInboundIn(data)
        received += buffer.readString(length: buffer.readableBytes) ?? ""
        while let range = received.range(of: "\r\n") {
            let line: String = String(received[..<range.lowerBound])
            received.removeSubrange(..<range.upperBound)
            handle(line, context: context)
        }
    }

    private let script: Script
    private var received: String = ""
    private var pendingRejection: String?  // Tag of an `AUTHENTICATE` waiting for the client's response to a challenge

    private func handle(_ line: String, context: ChannelHandlerContext) {
        if let tag: String = pendingRejection {
            pendingRejection = nil
            write("\(tag) NO SASL authentication failed\r\n", context: context)
            return
        }
        let words: [Substring] = line.split(separator: " ")
        guard words.count >= 2 else { return }
        let tag: Substring = words[0]
        switch words[1].uppercased() {
        case "CAPABILITY":
            write("* CAPABILITY IMAP4rev1 SASL-IR AUTH=XOAUTH2\r\n\(tag) OK CAPABILITY completed\r\n", context: context)
        case "AUTHENTICATE" where words.count == 4:
            switch script.next(token: Self.token(fromInitialResponse: String(words[3]))) {
            case .accept:
                write("\(tag) OK Success\r\n", context: context)
            case .reject(let challenge):
                pendingRejection = String(tag)
                write("+ \(challenge)\r\n", context: context)
            }
        default:
            write("\(tag) OK\r\n", context: context)
        }
    }

    /// The bearer token in an `XOAUTH2` initial response (`user=…^Aauth=Bearer …^A^A`, base64-encoded).
    private static func token(fromInitialResponse response: String) -> String {
        let decoded: String = Data(base64Encoded: response).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let auth: Substring = decoded.split(separator: "\u{1}").first { $0.hasPrefix("auth=Bearer ") } ?? ""
        return String(auth.dropFirst("auth=Bearer ".count))
    }

    private func write(_ string: String, context: ChannelHandlerContext) {
        context.writeAndFlush(wrapOutboundOut(context.channel.allocator.buffer(string: string)), promise: nil)
    }
}
