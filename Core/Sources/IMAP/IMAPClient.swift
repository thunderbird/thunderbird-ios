// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import MIME
import NIO
import NIOIMAP
import NIOSSL
import OSLog
import Synchronization

/// Configure `IMAPClient` with a single ``Server``.
///
/// A client owns the thread its connection runs on. Releasing the last reference to a client closes its connection, if
/// it is still open, and ends that thread.
public class IMAPClient {
    public let server: Server

    public private(set) var capabilities: Set<Capability> = []
    public var isConnected: Bool { channel != nil && channel!.isActive }
    public var isIdling: Bool { idleHandler != nil }

    public func isSupported(_ capability: Capability) throws {
        guard capabilities.contains(capability) else {
            throw IMAPError.capabilityNotSupported(capability)
        }
    }

    /// Bootstrap NIO channel, connect to the configured ``Server``.
    ///
    /// - Throws: An ``IMAPError`` when the connection can't be opened or the server's capabilities can't be read. The
    ///   connection is closed either way, so ``isConnected`` is `false` afterwards.
    public func connect() async throws {
        logger?.info("Connecting to \(self.server)…")
        resetInactiveChannel()
        guard channel == nil else {
            logger?.error("\(IMAPError.alreadyConnected)")
            throw IMAPError.alreadyConnected
        }
        do {
            self.channel =
                try await ClientBootstrap
                .bootstrap(server: server, logger: logger, group: group)
                .connect(host: server.hostname, port: server.port)
                .get()
            logger?.info("Connected to \(self.server)")
            try await refreshCapabilities()
        } catch {
            logger?.error("\(error)")
            if channel != nil {
                try? disconnect()  // Connected, but the capabilities couldn't be read; don't keep the connection
            }
            throw IMAPError(error)
        }
    }

    /// Disconnect NIO channel from configured ``Server``; reset to ready for new connection.
    public func disconnect() throws {
        guard let channel else {
            logger?.error("\(IMAPError.notConnected)")
            throw IMAPError.notConnected
        }
        channel.close(promise: nil)
        self.channel = nil
    }

    /// Authenticate with connected IMAP ``Server``. Provided ``Authentication`` overrides `Server` configuration authentication.
    ///
    /// - Throws: ``IMAPError/authenticationFailed(_:failure:)`` when the server rejects an `OAUTHBEARER` or `XOAUTH2`
    ///   token, typically because it has expired. The rejection arrives as soon as the server sends it; `failure`
    ///   carries the server's reason when it gave one.
    /// - Throws: ``IMAPError/authenticationCredentialNotFound`` when no ``Authentication`` is provided or configured.
    /// - Throws: ``IMAPError/capabilityNotSupported(_:)`` when the server doesn't advertise the OAuth mechanism.
    /// - Throws: ``IMAPError/commandFailed(_:)`` for every other failure, including a timeout.
    /// - Note: `PLAIN` credentials are sent with `LOGIN` when the server doesn't advertise `AUTH=PLAIN` and `SASL-IR`,
    ///   and tried again with `LOGIN` when it answers `AUTHENTICATE` with `NO`, so a wrong password surfaces as the
    ///   `LOGIN` command failing and not as `authenticationFailed`. No other failure of `AUTHENTICATE` is followed by
    ///   `LOGIN`.
    /// - Important: Any failure closes the connection, so ``isConnected`` is `false` afterwards and the next attempt
    ///   starts with ``connect()``. A sign-in that timed out may have stopped partway through `AUTHENTICATE`, and
    ///   nothing else can be sent until it ends: "the client MUST send a complete command (including receiving all
    ///   command continuation request responses and command continuations for the command) before initiating a new
    ///   command" ([RFC 9051, section 2.2.1](https://www.rfc-editor.org/rfc/rfc9051#section-2.2.1)).
    public func authenticate(_ authentication: Authentication? = nil) async throws {
        do {
            guard let authentication: Authentication = authentication ?? server.authentication else {
                throw IMAPError.authenticationCredentialNotFound
            }
            logger?.info("Authenticating \(authentication)…")
            try await signIn(authentication)
        } catch {
            // thunderbird-android also closes the connection whenever sign-in didn't succeed:
            // https://github.com/thunderbird/thunderbird-android/blob/ac1f0e85f63c1b600ac443d1fb2d939bffff7de5/mail/protocols/imap/src/main/java/com/fsck/k9/mail/store/imap/RealImapConnection.kt#L113-L118
            try? disconnect()
            throw error
        }
    }

    // Send the credential with the mechanism it names
    private func signIn(_ authentication: Authentication) async throws {
        switch authentication {
        case .oauthbearer:
            try isSupported(.authenticate(.oauthBearer))
            let capabilities: [Capability] = try await execute(command: AuthenticateCommand(authentication))
            merge(capabilities: capabilities)
        case .xoauth2:
            try isSupported(.authenticate(.xoauth2))
            let capabilities: [Capability] = try await execute(command: AuthenticateCommand(authentication))
            merge(capabilities: capabilities)
        case .plain(let user, let password):
            do {
                // Only a mechanism the server lists: "The server SHOULD list its supported authentication mechanisms
                // in the response to the CAPABILITY command so that the client knows which authentication mechanisms
                // to use" (RFC 9051, section 6.2.2). thunderbird-android goes straight to `LOGIN` without `AUTH=PLAIN`:
                // https://github.com/thunderbird/thunderbird-android/blob/ac1f0e85f63c1b600ac443d1fb2d939bffff7de5/mail/protocols/imap/src/main/java/com/fsck/k9/mail/store/imap/RealImapConnection.kt#L335-L343
                try isSupported(.authenticate(.plain))
                try isSupported(.saslIR)
                let capabilities: [Capability] = try await execute(command: AuthenticateCommand(authentication))
                merge(capabilities: capabilities)
            } catch IMAPError.capabilityNotSupported, IMAPError.authenticationFailed {
                // `LOGIN` only when `AUTHENTICATE` wasn't sent (no `AUTH=PLAIN` or `SASL-IR`) or the server ended it
                // with `NO`, which
                // is also how a server turns down the mechanism itself: "If the requested authentication mechanism is
                // not supported, the server SHOULD reject the AUTHENTICATE command by sending a tagged NO response"
                // (RFC 9051, section 6.2.2). After any other failure, a timeout included, the exchange may still be
                // open (see `authenticate`).
                try await login(username: user, password: password)
            }
        }
    }

    /// Authenticate with connected IMAP ``Server`` using a credential from `credential`, and report an OAuth token the
    /// server rejects to `invalidate`, trying once more with a new token when that might help.
    ///
    /// Whenever the server rejects an `OAUTHBEARER` or `XOAUTH2` token, `invalidate` is called with it, whether or not
    /// the client tries again, so that the next sign-in anywhere gets a new token. If ``IMAPError/suggestsNewToken``
    /// says a new token could fix the rejection, the client then calls `credential` again and signs in with what it
    /// returns, reconnecting first if the connection closed. If that is the rejected credential again, for example
    /// because there is no refresh token, the rejection is thrown without signing in a second time.
    ///
    /// A connection can outlive its token, and the server is the only one that knows when it has stopped accepting it:
    /// "The client MAY request a new access token and retry the protected resource request"
    /// ([RFC 6750, section 3.1](https://www.rfc-editor.org/rfc/rfc6750#section-3.1)). thunderbird-android works the
    /// same way: `RealImapConnection.authWithOAuthToken` calls `OAuth2TokenProvider.invalidateToken()` after every
    /// rejection, and retries once.
    ///
    /// - Parameters:
    ///   - credential: Returns the credential to sign in with. After `invalidate`, it should return a new token.
    ///   - invalidate: Records that the server rejected this OAuth credential.
    /// - Throws: Whatever ``authenticate(_:)`` or ``connect()`` throws for the last attempt, or what `credential`
    ///   throws.
    public func authenticate(
        with credential: () async throws -> Authentication,
        invalidate: (_ rejected: Authentication) async -> Void
    ) async throws {
        let authentication: Authentication = try await credential()
        do {
            try await authenticate(authentication)
        } catch let error as IMAPError where authentication.isOAuth && error.isRejection {
            await invalidate(authentication)
            guard error.suggestsNewToken else {
                throw error
            }
            logger?.info("Token rejected; retrying with a new token…")
            let retry: Authentication = try await credential()
            guard retry != authentication else {
                throw error  // No new token to try, for example because there's no refresh token
            }
            if !isConnected {
                try await connect()
            }
            do {
                try await authenticate(retry)
            } catch let error as IMAPError where error.isRejection {
                await invalidate(retry)  // As thunderbird-android does, so the next sign-in doesn't reuse it
                throw error
            }
        }
    }

    /// Log in to connected IMAP ``Server`` using basic credentials.
    public func login(username: String, password: String) async throws {
        logger?.info("Logging in \(username)…")
        let capabilities: [Capability] = try await execute(command: LoginCommand(username: username, password: password))
        merge(capabilities: capabilities)
    }

    /// Log out from connected IMAP ``Server``; leave active NIO channel connection intact.
    public func logout() async throws {
        logger?.info("Logging out…")
        try await execute(command: VoidCommand(.logout))
    }

    /// Fetch namespaces available to authenticated user.`
    public func namespace() async throws -> [Namespace] {
        logger?.info("Fetching namespace…")
        let namespace: [Namespace] = try await execute(command: NamespaceCommand())
        logger?.info("Namespaces: \(namespace)")
        return namespace
    }

    /// Start idle on connected ``Server``; handle ``IdleEvent`` pushes.
    @discardableResult public func idle() async throws -> AsyncStream<IdleEvent> {
        try isSupported(.idle)
        logger?.info("Idle start…")
        return try await idleStart()
    }

    /// Stop idling on connected ``Server``.
    public func done() async throws {
        logger?.info("Idle done…")
        try await idleDone()
    }

    /// Poll ``Server`` for ``IdleEvent`` when not idling.
    public func noop() async throws -> [IdleEvent] {
        logger?.info("Noop…")
        guard !isIdling else {
            // NIOIMAP automatically keeps idle alive and streams idle events
            // Manual `noop` polling is blocked by NIOIMAP during idle
            throw IMAPError.commandNotSupported("Noop during idle")
        }
        return try await execute(command: NoopCommand())
    }

    /// List all mailboxes on logged-in IMAP ``Server``; status is omitted unless server supports `LIST-STATUS`.
    public func list(wildcard: Character = .wildcard) async throws -> [(Mailbox, Mailbox.Status?)] {
        logger?.info("Listing mailboxes…")
        return try await execute(command: ListCommand(options: .standard.filtered(capabilities), wildcard: wildcard))
    }

    /// Select current working mailbox in read/write mode.
    @discardableResult public func select(mailbox name: MailboxName) async throws -> Mailbox.Status {
        logger?.info("Selecting mailbox \(name)…")
        return try await execute(command: SelectCommand(name))
    }

    /// Select a working mailbox in read-only mode.
    public func examine(mailbox name: MailboxName) async throws -> Mailbox.Status {
        logger?.info("Examining mailbox \(name)…")
        return try await execute(command: ExamineCommand(name))
    }

    /// Fetch the current status for a mailbox.
    public func status(mailbox name: MailboxName) async throws -> Mailbox.Status {
        logger?.info("Refreshing mailbox \(name) status…")
        return try await execute(command: StatusCommand(name, attributes: .standard + .extended(capabilities)))
    }

    /// Expunge messages flagged as deleted in current working mailbox.
    public func expunge() async throws {
        logger?.info("Expunging selected mailbox…")
        try await execute(command: VoidCommand(.expunge))
    }

    /// Unselect current working mailbox; don't expunge messages flagged as deleted.
    public func unselect() async throws {
        logger?.info("Unselecting mailbox…")
        try await execute(command: VoidCommand(.unselect))
    }

    /// Create a new mailbox.
    public func create(mailbox name: MailboxName) async throws {
        logger?.info("Creating \"\(name)\" mailbox…")
        try await execute(command: CreateCommand(name))
    }

    /// Rename an existing mailbox.
    public func rename(mailbox name: MailboxName, to targetName: MailboxName) async throws {
        logger?.info("Renaming \"\(name)\" mailbox to \"\(targetName)\"…")
        try await execute(command: RenameCommand(name, to: targetName))
    }

    /// Delete an existing mailbox.
    public func delete(mailbox name: MailboxName) async throws {
        logger?.info("Deleting \"\(name)\" mailbox…")
        try await execute(command: DeleteCommand(name))
    }

    /// Subscribe to an existing mailbox.
    public func subscribe(mailbox name: MailboxName) async throws {
        logger?.info("Subscribing \"\(name)\" mailbox…")
        try await execute(command: SubscribeCommand(name))
    }

    /// Unsubscribe from an existing mailbox.
    public func unsubscribe(mailbox name: MailboxName) async throws {
        logger?.info("Unsubscribing \"\(name)\" mailbox…")
        try await execute(command: UnsubscribeCommand(name))
    }

    /// Expunge and unselect current working mailbox.
    public func close() async throws {
        logger?.info("Closing selected mailbox…")
        try await execute(command: VoidCommand(.close))
    }

    /// Fetch a set of messages by mailbox ``SequenceNumber``; fetches all headers and omits message body by default.
    public func fetch(_ set: SequenceSet = .all, attributes: [FetchAttribute] = .header) async throws -> MessageSet {
        logger?.info("Fetching messages by mailbox sequence number…")
        return try await execute(command: FetchCommand(set, attributes: attributes.filtered(capabilities)))
    }

    /// Fetch a specific message by ``SequenceNumber``; fetches complete message by default.
    public func fetch(_ number: SequenceNumber, attributes: [FetchAttribute] = .complete) async throws -> Message {
        logger?.info("Fetching message \(number)…")
        let messages: MessageSet = try await fetch(SequenceSet(number), attributes: attributes)
        guard let message: Message = messages.first?.value else {
            throw IMAPError.commandFailed("Message \(number) not found")
        }
        return message
    }

    /// Fetch a set of messages by ``UID``; fetches all headers and omits message body by default.
    public func fetch(uid set: UIDSet, attributes: [FetchAttribute] = .header) async throws -> MessageSet {
        logger?.info("Fetching messages by UID…")
        return try await execute(command: UIDFetchCommand(set, attributes: attributes.filtered(capabilities)))
    }

    /// Fetch a specific message by ``UID``; fetches complete message by default.
    public func fetch(uid: UID, attributes: [FetchAttribute] = .complete) async throws -> Message {
        logger?.info("Fetching message UID \(uid)…")
        let messages: MessageSet = try await fetch(uid: UIDSet(uid), attributes: attributes)
        guard let message: Message = messages.first?.value else {
            throw IMAPError.commandFailed("Message UID \(uid) not found")
        }
        return message
    }

    public init(
        _ server: Server,
        logger: Logger? = Logger(subsystem: "net.thunderbird", category: "IMAP")
    ) {
        group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        self.server = server
        self.logger = logger
    }

    deinit {
        // An event loop group keeps its threads, and any channel open on them, until it is shut down: "Those threads
        // will not be shut down until `shutdownGracefully` or `syncShutdownGracefully` is called" (NIOPosix,
        // `MultiThreadedEventLoopGroup`). Not the blocking one, since the last reference can be released anywhere,
        // the group's own thread included.
        group.shutdownGracefully { _ in }
    }

    // Run IMAP command through NIO `IMAPClientHandler` in channel and handle results. Commands run one at a time, in
    // call order: each waits for the previous command to succeed, fail or time out before its handler is added, so no
    // two handlers see each other's untagged responses. The timeout starts once the command's turn comes. Idle doesn't
    // go through here and isn't queued.
    //
    // IMAP allows pipelining (RFC 9051, section 5.5), but untagged responses don't say which command they answer, and
    // every handler in the pipeline reads them. thunderbird-android sends a command and reads its tagged reply under
    // one lock on the connection, so it never has two in flight either:
    // https://github.com/thunderbird/thunderbird-android/blob/a4213a3d3b1b30cd6baeaf9c7d480e0e60323665/mail/protocols/imap/src/main/java/com/fsck/k9/mail/store/imap/RealImapConnection.kt#L745-L767
    //
    // This orders single commands, not sequences: two callers' `SELECT` + `FETCH` can still interleave on the shared
    // connection. Android avoids that by giving each open folder its own pooled connection (`RealImapStore`).
    private func execute<T: IMAPCommand>(command: T) async throws -> T.Result {
        let turn: EventLoopPromise<Void> = group.next().makePromise(of: Void.self)
        let previous: EventLoopFuture<Void>? = previousCommand.withLock { previous in
            defer { previous = turn.futureResult }
            return previous
        }
        defer { turn.succeed() }  // Runs last, after the handler is removed; frees the next command
        try? await previous?.get()  // Never fails
        let logger: Logger? = logger  // Copy logger instead of capturing
        logger?.debug("Executing \(command)…")
        guard let channel, channel.isActive else {
            logger?.error("\(IMAPError.notConnected)")
            throw IMAPError.notConnected
        }
        let promise: EventLoopPromise<T.Result> = channel.eventLoop.makePromise(of: T.Result.self)
        let tag: String = UUID().uuidString(1)  // Hold onto specific auto-generated tag
        let handler: T.Handler = command.handler(tag: tag, promise: promise)
        let seconds: Int64 = max(command.timeout, 1)
        let task: Scheduled = group.next().scheduleTask(in: .seconds(seconds)) {
            let error: IMAPError = .timedOut(seconds: seconds)
            logger?.error("\(error)")
            promise.fail(error)
        }
        defer {
            channel.pipeline.removeHandler(handler, promise: nil)
            task.cancel()
        }
        do {
            try await channel.pipeline.addHandler(handler).get()
            let message: IMAPClientHandler.Message = IMAPClientHandler.OutboundIn.part(.tagged(command.tagged(tag)))
            try await channel.writeAndFlush(message).get()
            let result: T.Result = try await promise.futureResult.get()
            logger?.debug("\(command.description.capitalized(.sentence)) succeeded")
            if let clientBug = handler.clientBug {
                logger?.debug("CLIENTBUG: \(clientBug)")
            }
            return result
        } catch {
            promise.fail(error)
            logger?.error("\(error)")
            // Reported as "command failed", except a rejected credential, which callers must be able to recognize
            throw IMAPError(error, executing: command)
        }
    }

    // Start idle through NIO `IMAPClientHandler` and stream results from special, long-running handler
    private func idleStart() async throws -> AsyncStream<IdleEvent> {
        let logger: Logger? = logger  // Copy logger instead of capturing
        logger?.debug("Executing idle start…")
        guard !isIdling else {
            throw IMAPError.commandFailed("Idle already started")
        }
        guard let channel, channel.isActive else {
            logger?.error("\(IMAPError.notConnected)")
            throw IMAPError.notConnected
        }
        var continuation: AsyncStream<IdleEvent>.Continuation?
        let idleEvents: AsyncStream<IdleEvent> = AsyncStream { continuation = $0 }
        let promise: EventLoopPromise<Void> = channel.eventLoop.makePromise(of: Void.self)
        let tag: String = UUID().uuidString(1)  // Hold onto specific auto-generated tag
        idleHandler = IdleHandler(tag: tag, promise: promise, continuation: continuation)
        let seconds: Int64 = .timeout
        let task: Scheduled = group.next().scheduleTask(in: .seconds(seconds)) {
            let error: IMAPError = .timedOut(seconds: seconds)
            logger?.error("\(error)")
            promise.fail(error)
        }
        defer { task.cancel() }
        do {
            try await channel.pipeline.addHandler(idleHandler!).get()
            let command: TaggedCommand = TaggedCommand(tag: Command.Tag(stringLiteral: tag), command: .idleStart)
            let message: IMAPClientHandler.Message = IMAPClientHandler.OutboundIn.part(.tagged(command))
            try await channel.writeAndFlush(message).get()
            return idleEvents
        } catch {
            promise.fail(error)
            logger?.error("\(error)")
            idleHandler = nil
            throw IMAPError.commandFailed("Idle start failed")
        }
    }

    // End idle and clean up
    private func idleDone() async throws {
        guard let channel, channel.isActive else {
            logger?.error("\(IMAPError.notConnected)")
            throw IMAPError.notConnected
        }
        guard let idleHandler else { return }
        try? await channel.writeAndFlush(IMAPClientHandler.OutboundIn.part(.idleDone)).get()
        logger?.info("Idle done")
        defer {
            channel.pipeline.removeHandler(idleHandler, promise: nil)
            self.idleHandler = nil
        }
        try await idleHandler.promise.futureResult.get()
    }

    private func refreshCapabilities() async throws {
        logger?.info("Refreshing capabilities…")
        capabilities = Set(try await execute(command: CapabilityCommand()))
        logger?.info("Capabilities: \(self.capabilities)")
    }

    private func resetInactiveChannel() {
        guard let channel, !channel.isActive else { return }
        self.channel = nil
        logger?.info("Channel reset; ready to connect")
    }

    private func merge(capabilities: [Capability]) {
        guard !capabilities.isEmpty else { return }
        logger?.info("Merging capabilities…")
        for capability in capabilities {
            self.capabilities.insert(capability)
        }
        logger?.info("Capabilities: \(self.capabilities)")
    }

    // Completes when the most recently queued command finishes; see `execute(command:)`. A lock, not actor isolation,
    // because `Account` shares one client per account with callers on any thread.
    private let previousCommand: Mutex<EventLoopFuture<Void>?> = Mutex(nil)
    private var idleHandler: IdleHandler?
    private var channel: Channel?
    private var count: Int = 0
    private let group: EventLoopGroup
    private let logger: Logger?
}

extension Character {
    public static let delimiter: Self = "."
    public static let wildcard: Self = "*"

    static let prefix: Self = "a"
}

private extension ClientBootstrap {
    static func bootstrap(
        server: Server,
        logger: Logger? = nil,
        group: EventLoopGroup
    ) -> Self {
        Self(group: group).channelInitializer { channel in
            channel.eventLoop.makeCompletedFuture {
                var handlers: [ChannelHandler] = [
                    // LoggingHandler(logger), // Enable byte-level logging
                    IMAPClientHandler(parserOptions: .max)
                ]
                // TLS is a handler like any other, and it has to come first so that it wraps everything the IMAP
                // handler reads and writes. Only add it when the server expects TLS: with `.none` the server speaks
                // plain text from the first byte, so a TLS handshake would get no answer and the connection would
                // never reach CAPABILITY. `.startTLS` gets the handler too, because STARTTLS isn't implemented here
                // yet and those servers are connected to with TLS from the start.
                if server.connectionSecurity != .none {
                    handlers.insert(try TLSClientHandler(serverHostname: server.hostname), at: 0)
                }
                try channel.pipeline.syncOperations.addHandlers(handlers)
            }
        }
    }
}

private extension NIOSSLContext {
    static var ssl: Self { try! Self(configuration: .makeClientConfiguration()) }
}

private func TLSClientHandler(serverHostname: String? = nil) throws -> NIOSSLClientHandler {
    try NIOSSLClientHandler(context: .ssl, serverHostname: serverHostname)
}

private extension ResponseParser.Options {
    static var max: Self {
        Self(
            bufferLimit: 1024 * 1024,
            messageAttributeLimit: .max,
            bodySizeLimit: .max,
            literalSizeLimit: IMAPDefaults.literalSizeLimit
        )
    }
}
