// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Account
import Foundation
import Testing

@MainActor
struct UnifiedMailboxManagerTests {
    private static let alice: Account = Account(id: UUID(), name: "Alice", identities: [EmailAddress("alice@example.com")])
    private static let bob: Account = Account(id: UUID(), name: "Bob", identities: [EmailAddress("bob@example.com")])

    //Expect: Make one manager for each account, in the accounts' order.
    //Case: When the managers are first brought in line with the accounts.
    @Test func update_makesManagerForEachAccount_whenAccountsAreNew() {
        // Arrange
        let manager: UnifiedMailboxManager = UnifiedMailboxManager()
        let expected: [UUID] = [Self.bob.id, Self.alice.id]

        // Act
        manager.update(accounts: [Self.bob, Self.alice])
        let actual = manager.mailboxManagers.map(\.account.id)

        // Assert
        #expect(actual == expected)
    }

    //Expect: Keep the same manager, and so the account's mailboxes and folders.
    //Case: When an unchanged account is passed again.
    @Test func update_keepsManager_whenAccountIsUnchanged() {
        // Arrange
        let manager: UnifiedMailboxManager = UnifiedMailboxManager()
        manager.update(accounts: [Self.alice])
        let expected: MailboxManager? = manager.mailboxManager(for: Self.alice)

        // Act
        manager.update(accounts: [Self.alice, Self.bob])
        let actual = manager.mailboxManager(for: Self.alice)

        // Assert
        #expect(actual === expected)
    }

    //Expect: Make a new manager holding the changed account.
    //Case: When an account comes back with different settings.
    @Test func update_replacesManager_whenAccountSettingsChange() {
        // Arrange
        let manager: UnifiedMailboxManager = UnifiedMailboxManager()
        manager.update(accounts: [Self.alice])
        var input: Account = Self.alice
        input.name = "Alice at work"
        let expected = "Alice at work"

        // Act
        manager.update(accounts: [input])
        let actual = manager.mailboxManager(for: input)?.account.name

        // Assert
        #expect(actual == expected)
    }

    //Expect: Drop the manager of the removed account.
    //Case: When an account is no longer listed.
    @Test func update_dropsManager_whenAccountIsRemoved() {
        // Arrange
        let manager: UnifiedMailboxManager = UnifiedMailboxManager()
        manager.update(accounts: [Self.alice, Self.bob])

        // Act
        manager.update(accounts: [Self.bob])
        let actual = manager.mailboxManager(for: Self.alice)

        // Assert
        #expect(actual == nil)
    }

    //Expect: Report the failure on that account's manager.
    //Case: When an account has no incoming server to fetch mailboxes from.
    @Test func refreshMailboxes_setsError_whenAccountHasNoIncomingServer() async {
        // Arrange
        let manager: UnifiedMailboxManager = UnifiedMailboxManager()
        manager.update(accounts: [Self.alice])

        // Act
        await manager.refreshMailboxes()
        let actual = manager.mailboxManager(for: Self.alice)?.error

        // Assert
        #expect(actual != nil)
    }
}
