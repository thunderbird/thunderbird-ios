// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import IMAP
import NIOCore
import NIOPosix
import Synchronization
import Testing

struct CommandQueueTests {
    //Expect: Send the second command only after the server has answered the first.
    //Case: When two commands are started at the same time on one connected client.
    @Test func execute_runsCommandsOneAtATime_whenCommandsStartTogether() async throws {
        // Arrange
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        let recorder = OverlapRecorder()
        let listener: Channel = try await SlowIMAPServer.listen(on: group, recorder: recorder)
        let input = Server(.none, hostname: "127.0.0.1", port: listener.localAddress!.port!)
        let expected: Bool = false
        nonisolated(unsafe) let client = IMAPClient(input, logger: nil)
        try await client.connect()

        // Act
        async let first: [IdleEvent] = client.noop()
        async let second: [IdleEvent] = client.noop()
        _ = try await (first, second)
        let actual: Bool = recorder.overlapped

        // Assert
        #expect(actual == expected)

        try? client.disconnect()
        try await listener.close()
        try await group.shutdownGracefully()
    }
}

/// Notes whether a command reached the server while an earlier one was still unanswered.
private final class OverlapRecorder: Sendable {
    var overlapped: Bool { state.withLock { $0.overlapped } }

    func received() {
        state.withLock { state in
            state.overlapped = state.overlapped || state.outstanding > 0
            state.outstanding += 1
        }
    }

    func answered() {
        state.withLock { $0.outstanding -= 1 }
    }

    private let state: Mutex<(outstanding: Int, overlapped: Bool)> = Mutex((0, false))
}

/// Plain-text IMAP server: greets, answers `CAPABILITY` straight away, and answers any other command with `OK` after a
/// short delay, long enough for a second command to arrive if the client doesn't wait.
private final class SlowIMAPServer: ChannelInboundHandler, Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    static func listen(on group: EventLoopGroup, recorder: OverlapRecorder) async throws -> Channel {
        try await ServerBootstrap(group: group)
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(SlowIMAPServer(recorder: recorder))
                }
            }
            .bind(host: "127.0.0.1", port: 0)
            .get()
    }

    init(recorder: OverlapRecorder) {
        self.recorder = recorder
    }

    func channelActive(context: ChannelHandlerContext) {
        write("* OK ready\r\n", context: context)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var buffer: ByteBuffer = unwrapInboundIn(data)
        let lines: [Substring] = (buffer.readString(length: buffer.readableBytes) ?? "").split(separator: "\r\n")
        for line in lines {
            let words: [Substring] = line.split(separator: " ")
            guard words.count == 2 else { continue }
            if words[1].uppercased() == "CAPABILITY" {
                write("* CAPABILITY IMAP4rev1\r\n\(words[0]) OK CAPABILITY completed\r\n", context: context)
                continue
            }
            recorder.received()
            let reply: String = "\(words[0]) OK \(words[1]) completed\r\n"
            let loopBound = NIOLoopBound(context, eventLoop: context.eventLoop)
            context.eventLoop.scheduleTask(in: .milliseconds(100)) {
                self.recorder.answered()
                self.write(reply, context: loopBound.value)
            }
        }
    }

    private let recorder: OverlapRecorder

    private func write(_ string: String, context: ChannelHandlerContext) {
        context.writeAndFlush(wrapOutboundOut(context.channel.allocator.buffer(string: string)), promise: nil)
    }
}
