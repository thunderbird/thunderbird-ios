// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Manages mailbox managers for all user accounts, providing unified access to mailboxes.
///
/// There is one `MailboxManager` per account, kept for the life of the app, so an account's mailboxes and folders
/// outlive the views that show them.
@MainActor
@Observable
public final class UnifiedMailboxManager {
    /// One manager for each account, in the order of the accounts last passed to ``update(accounts:)``.
    public private(set) var mailboxManagers: [MailboxManager] = []

    /// Initializes an empty unified mailbox manager.
    public init() {}

    /// The manager for an account, if ``update(accounts:)`` has been given it.
    ///
    /// - Parameter account: The account whose manager to find, matched by `id`.
    public func mailboxManager(for account: Account) -> MailboxManager? {
        mailboxManagers.first { $0.account.id == account.id }
    }

    /// Bring the managers in line with the current accounts.
    ///
    /// An unchanged account keeps its manager, mailboxes and all. A new account, or one whose settings changed, gets
    /// a new, empty manager, and the manager of an account that is no longer listed is dropped.
    ///
    /// - Parameter accounts: Every account, in the order to keep the managers in.
    public func update(accounts: [Account]) {
        mailboxManagers = accounts.map { account in
            guard let manager: MailboxManager = mailboxManager(for: account), manager.account == account else {
                return MailboxManager(account: account)
            }
            return manager
        }
    }

    /// Refresh every account's mailboxes, one account after another.
    ///
    /// Each manager keeps its own error; one account failing doesn't stop the rest.
    public func refreshMailboxes() async {
        for manager in mailboxManagers {
            await manager.refreshMailboxes()
        }
    }
}
