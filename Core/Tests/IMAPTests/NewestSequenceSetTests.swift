// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import IMAP
import NIOIMAPCore
import Testing

struct NewestSequenceSetTests {
    //Expect: Include the newest 25 messages, up to the last one.
    //Case: When the mailbox holds more, exactly as many, or fewer messages than the limit.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/9368fc26317eacf8701fb2fbd30328957cfaf90c/backend/imap/src/main/java/com/fsck/k9/backend/imap/ImapSync.kt#L131-L136
    @Test(arguments: [(count: 5_000, first: 4_976), (count: 26, first: 2), (count: 25, first: 1), (count: 10, first: 1), (count: 1, first: 1)])
    func newest_includesNewestMessages_whenMailboxHasMessages(input: (count: Int, first: UInt32)) {
        // Arrange
        let expected: IMAP.SequenceSet = Self.range(input.first, UInt32(input.count))

        // Act
        let actual = IMAP.SequenceSet.newest(25, of: input.count)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Return no set.
    //Case: When the mailbox is empty.
    @Test(arguments: [0, -1])
    func newest_returnsNil_whenMailboxIsEmpty(input: Int) {
        // Act
        let actual = IMAP.SequenceSet.newest(25, of: input)

        // Assert
        #expect(actual == nil)
    }

    //Expect: Include every message.
    //Case: When the limit is 0, which means no limit on thunderbird-android.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/9368fc26317eacf8701fb2fbd30328957cfaf90c/backend/imap/src/main/java/com/fsck/k9/backend/imap/ImapSync.kt#L134-L138
    @Test func newest_includesEveryMessage_whenLimitIsZero() {
        // Arrange
        let expected: IMAP.SequenceSet = Self.range(1, 5_000)

        // Act
        let actual = IMAP.SequenceSet.newest(0, of: 5_000)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Send `FETCH` for the newest 25 messages only, not `1:*`.
    //Case: When fetching from a mailbox of 5,000 messages.
    @Test func fetch_sendsNewestRange_whenMailboxHasMoreMessagesThanLimit() throws {
        // Arrange
        let input: FetchCommand = FetchCommand(try #require(IMAP.SequenceSet.newest(25, of: 5_000)), attributes: [.flags])
        let expected = "A01 FETCH 4976:5000 (FLAGS)\r\n"

        // Act
        let exchange: CommandExchange<FetchCommand> = try CommandExchange(input)
        let actual = try exchange.sent()

        // Assert
        #expect(actual == expected)
    }

    private static func range(_ first: UInt32, _ last: UInt32) -> IMAP.SequenceSet {
        IMAP.SequenceSet(range: MessageIdentifierRange(SequenceNumber(rawValue: first)...SequenceNumber(rawValue: last)))
    }
}
