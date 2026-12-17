// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import NIOIMAPCore

public typealias SequenceNumber = NIOIMAPCore.SequenceNumber
public typealias SequenceSet = NIOIMAPCore.MessageIdentifierSetNonEmpty<SequenceNumber>

extension SequenceNumber: @retroactive CustomStringConvertible {

    // MARK: CustomStringConvertible
    public var description: String { debugDescription }
}

extension SequenceSet {
    init(_ sequenceNumber: SequenceNumber) {
        self.init(range: MessageIdentifierRange(sequenceNumber))
    }

    /// The newest `limit` messages of a mailbox that holds `count`: sequence numbers `max(1, count - limit + 1)`
    /// through `count`.
    ///
    /// Sequence numbers run from 1, the oldest message, to the mailbox's `EXISTS` count, the newest: "Message sequence
    /// numbers are assigned in ascending order of arrival" ([RFC 9051, section
    /// 2.3.1.2](https://www.rfc-editor.org/rfc/rfc9051#section-2.3.1.2)). thunderbird-android picks a folder's
    /// messages the same way, with `max(0, remoteMessageCount - visibleLimit) + 1` in `ImapSync`:
    /// https://github.com/thunderbird/thunderbird-android/blob/9368fc26317eacf8701fb2fbd30328957cfaf90c/backend/imap/src/main/java/com/fsck/k9/backend/imap/ImapSync.kt#L131-L136
    ///
    /// - Parameters:
    ///   - limit: How many messages to include. 0 or less means all of them, as a visible limit of 0 does on Android.
    ///   - count: The number of messages in the mailbox, from `SELECT` or `EXAMINE`.
    /// - Returns: The range, or `nil` when the mailbox is empty, since a set can't be empty.
    public static func newest(_ limit: Int, of count: Int) -> Self? {
        guard count > 0, let last: UInt32 = UInt32(exactly: count) else {
            return nil
        }
        let first: UInt32 = limit > 0 ? UInt32(Swift.max(1, count - limit + 1)) : 1
        return Self(range: MessageIdentifierRange(SequenceNumber(rawValue: first)...SequenceNumber(rawValue: last)))
    }
}
