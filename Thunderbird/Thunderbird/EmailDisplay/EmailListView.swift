// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import BoltUI
import Core
import SwiftUI

/// The app's main screen: the list of emails, with a compose button and the account drawer.
///
/// The list shows the emails in the mailbox chosen in `DrawerView`, or the first account's INBOX until one is chosen.
/// They're loaded when the view appears, again on pull-to-refresh, and whenever another mailbox is chosen. Selecting an
/// email pushes `ReadEmailView`, and the compose button pushes `ComposeView`. The menu button in the toolbar opens
/// `DrawerView`. `ContentView` presents this view once an account exists.
///
/// - Important: Until the mailbox returns emails, the list shows `TempEmail.sampleData` placeholders. That includes
///   while a newly chosen mailbox loads, when loading fails, which also presents the error in an alert, and when the
///   mailbox has no emails.
struct EmailListView: View {
    @Environment(AccountManager.self) private var accountManager: AccountManager
    @State private var emails: [Email] = []
    @State private var error: Error?
    @State private var isRefreshing: Bool = false
    @State private var path: NavigationPath = NavigationPath()
    @State private var selection: MailboxSelection?
    @State private var selections: Set<UUID> = []
    @State private var showDrawer: Bool = false
    #if os(iOS)
    @State private var editMode: EditMode = .inactive
    #endif

    // Shown until a mailbox is chosen; made once so its `id` doesn't change and restart the load
    private static let inbox: Mailbox = Mailbox("INBOX", role: .inbox)

    // The chosen mailbox, or the first account's INBOX if none is chosen or the chosen one's account was removed; `nil`
    // when there are no accounts
    private var shownMailbox: MailboxSelection? {
        if let selection, accountManager.account(for: selection.accountID) != nil {
            return selection
        }
        return accountManager.allAccounts.first.map { MailboxSelection(accountID: $0.id, mailbox: Self.inbox) }
    }

    // The account that the shown mailbox belongs to
    private var shownAccount: Account? {
        shownMailbox.flatMap { accountManager.account(for: $0.accountID) }
    }

    /// Load the shown mailbox's emails into the list.
    ///
    /// Does nothing if there are no accounts. If loading throws, the error is kept for the alert and the current
    /// list is kept. A load that finishes after another mailbox was chosen is dropped, error included, since loads
    /// can overlap.
    private func refresh() async {
        guard let shown: MailboxSelection = shownMailbox,
            let account: Account = shownAccount
        else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let emails: [Email] = try await account.emails(inMailbox: shown.mailbox)
            guard shown == shownMailbox else { return }
            self.emails = emails
        } catch is CancellationError {
            // The view went away or the refresh was abandoned: nothing to report
        } catch {
            guard shown == shownMailbox else { return }
            self.error = AccountError(error) ?? error
        }
    }

    // MARK: View
    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottomTrailing) {
                if !emails.isEmpty {
                    VStack {
                        List(emails, id: \.id, selection: $selections) { email in
                            NavigationLink(destination: {
                                ReadEmailView(email, account: shownAccount)
                            }) {
                                EmailCellView(email: email)
                            }
                            .listRowSeparator(.hidden)
                            .navigationLinkIndicatorVisibility(.hidden)
                            .accessibilityHidden(showDrawer)
                        }
                        .listStyle(.plain)
                    }
                    .refreshable {
                        await refresh()
                    }
                } else {
                    VStack {
                        List(TempEmail.sampleData, id: \.uuid, selection: $selections) { email in
                            NavigationLink(destination: {
                                ReadEmailView(email)
                            }) {
                                EmailCellView(email: email)
                            }
                            .listRowSeparator(.hidden)
                            .navigationLinkIndicatorVisibility(.hidden)
                            .accessibilityHidden(showDrawer)
                        }
                        .listStyle(.plain)
                    }
                    .refreshable {
                        await refresh()
                    }
                }
                Button {
                    path.append("compose")
                } label: {
                    Image("compose")
                        .font(.title.weight(.regular))
                        .padding(.all, 12)
                        .padding(.leading, 5)
                        .background(Color(white: 0.9))
                        .foregroundColor(.muted)
                        .clipShape(Circle())
                }.background(.clear)
                    .accessibilityHidden(showDrawer)
                    .padding()
                    .navigationDestination(for: String.self) { destination in
                        if destination == "compose" {
                            ComposeView()
                        }
                    }
                DrawerView(showDrawer: $showDrawer, selection: $selection)
                    .accessibilityHidden(!showDrawer)
            }
            .navigationTitle("inbox_header")
            .toolbar {
                ToolbarItem(placement: .leading) {
                    Button {
                        showDrawer = true
                    } label: {
                        Label("Account", systemImage: "line.3.horizontal").labelStyle(.iconOnly)
                    }.accessibilityHidden(showDrawer)
                }
            }
            .onChange(of: shownMailbox) {
                emails = []  // Don't show, or open, the previous mailbox's emails while the new one loads
            }
            .task(id: shownMailbox) {
                await refresh()
            }
        }
        .error($error)
    }
}

/// A mailbox chosen in `DrawerView` for `EmailListView` to show, with the account it belongs to.
struct MailboxSelection: Hashable {
    /// The `id` of the account in the `AccountManager` that the mailbox belongs to.
    let accountID: UUID
    let mailbox: Mailbox
}

#Preview("Email List View") {
    @Previewable @State var flags: FeatureFlags = FeatureFlags(distribution: .current)
    @Previewable @State var accountManager: AccountManager = AccountManager()
    @Previewable @State var mailboxManager: UnifiedMailboxManager = UnifiedMailboxManager()

    EmailListView()
        .environment(accountManager)
        .environment(mailboxManager)
        .environment(flags)
}

/// Extends `ToolbarItemPlacement` with platform-appropriate toolbar placements for the email list.
private extension ToolbarItemPlacement {
    static var leading: Self {
        #if os(iOS)
        .topBarLeading
        #else
        .automatic
        #endif
    }

    static var trailing: Self {
        #if os(iOS)
        .topBarTrailing
        #else
        .automatic
        #endif
    }
}
