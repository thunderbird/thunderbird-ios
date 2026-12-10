// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Account
import NIOIMAPCore
import Testing

struct FetchedEmailsTests {
    //Expect: Return the emails newest first.
    //Case: When the messages are keyed by sequence number in any order.
    @Test func emails_returnsNewestFirst_whenMessagesAreFetched() {
        // Arrange
        let input: MessageSet = [
            SequenceNumber(rawValue: 2): Message(uid: 102),
            SequenceNumber(rawValue: 3): Message(uid: 103),
            SequenceNumber(rawValue: 1): Message(uid: 101)
        ]
        let expected: [UID?] = [103, 102, 101]

        // Act
        let actual = Account.emails(input, mailboxName: "INBOX", uidValidity: nil).map(\.uid)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Leave out the message flagged `\Deleted`.
    //Case: When a fetched message is marked for removal at the next expunge.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/9368fc26317eacf8701fb2fbd30328957cfaf90c/mail/protocols/imap/src/main/java/com/fsck/k9/mail/store/imap/RealImapFolder.kt#L450-L457
    @Test func emails_leavesOutDeletedMessage_whenMessageIsFlaggedDeleted() {
        // Arrange
        let input: MessageSet = [
            SequenceNumber(rawValue: 1): Message(uid: 101),
            SequenceNumber(rawValue: 2): Message(flags: [.deleted, .seen], uid: 102),
            SequenceNumber(rawValue: 3): Message(flags: [.seen], uid: 103)
        ]
        let expected: [UID?] = [103, 101]

        // Act
        let actual = Account.emails(input, mailboxName: "INBOX", uidValidity: nil).map(\.uid)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Fetch at most 25 messages, as thunderbird-android's default does.
    //Case: When the account's emails are fetched.
    //Source: https://github.com/thunderbird/thunderbird-android/blob/9368fc26317eacf8701fb2fbd30328957cfaf90c/core/android/account/src/main/kotlin/net/thunderbird/core/android/account/AccountDefaultsProvider.kt#L46-L51
    @Test func visibleLimit_is25() {
        // Arrange
        let expected = 25

        // Act
        let actual = Account.visibleLimit

        // Assert
        #expect(actual == expected)
    }
}
