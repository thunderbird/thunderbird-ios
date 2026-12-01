// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Account
import SwiftUI

/// The slide-in navigation drawer, listing every account with its folders and linking to General settings.
///
/// While `showDrawer` is `true`, the drawer slides in from the leading edge over a dimmed backdrop, and the navigation
/// bar is hidden. Tapping the backdrop sets `showDrawer` back to `false`. `EmailListView` presents it.
///
/// - Parameters:
///   - showDrawer: Whether the drawer is visible. The view sets it to `false` when the backdrop or a folder is tapped.
///   - selection: The mailbox the email list shows. Tapping a folder sets it to that folder's account and mailbox.
struct DrawerView: View {
    @Environment(AccountManager.self) private var accountManager: AccountManager
    @Binding var showDrawer: Bool
    @Binding var selection: MailboxSelection?

    // MARK: View
    var body: some View {

        ZStack {
            if showDrawer {
                Button {
                    showDrawer.toggle()
                } label: {
                    Rectangle()
                        .fill(Color.primary.opacity(0.3))
                        .ignoresSafeArea()
                }
                .accessibilityLabel("dismiss")

                HStack {
                    VStack(alignment: .leading) {
                        ScrollView {
                            DrawerContent(showDrawer: $showDrawer, selection: $selection)
                        }.toolbar {
                            ToolbarItem(id: "settings", placement: .bottom) {
                                NavigationLink(destination: GeneralSettingsView()) {
                                    Text("settings_header")
                                        .foregroundStyle(.black)
                                }
                            }
                            ToolbarItem(placement: .bottom) {
                                Spacer()
                            }
                        }
                    }
                    .padding()
                    .background(.surface)
                    Spacer()
                }
                .transition(.move(edge: .leading))
            }
        }
        .animation(.easeInOut, value: showDrawer)
        .toolbar(showDrawer ? .hidden : .visible, for: .navigation)
    }
}

#Preview("Account Drawer") {
    @Previewable @State var accountManager: AccountManager = AccountManager()
    @Previewable @State var mailboxManager: UnifiedMailboxManager = UnifiedMailboxManager()
    @Previewable @State var showDrawer: Bool = true
    @Previewable @State var selection: MailboxSelection?

    DrawerView(showDrawer: $showDrawer, selection: $selection)
        .environment(accountManager)
        .environment(mailboxManager)
}

/// The scrollable contents of the drawer: one `AccountFolderDisclosureView` for each account in the `AccountManager`.
///
/// Each account's folders come from its `MailboxManager` in the `UnifiedMailboxManager`, which keeps them while the
/// drawer is closed. Every time the drawer opens, the managers are brought in line with the accounts and each account's
/// mailboxes are fetched again. A failed fetch is shown in the app's error alert, and the account keeps the folders
/// from its last successful fetch.
///
/// - Parameters:
///   - showDrawer: Whether the drawer is visible. The view sets it to `false` when a folder is tapped.
///   - selection: The mailbox the email list shows. Tapping a folder sets it to that folder's account and mailbox.
/// - Important: Folders are fetched when the drawer opens, not at launch. The inbox load and the folder `LIST` share
///   one IMAP connection that doesn't serialise commands, so starting both at launch would make them overlap (#499).
struct DrawerContent: View {
    @Environment(AccountManager.self) private var accountManager: AccountManager
    @Environment(UnifiedMailboxManager.self) private var unifiedMailboxManager: UnifiedMailboxManager
    @Binding var showDrawer: Bool
    @Binding var selection: MailboxSelection?

    var body: some View {
        VStack(alignment: .leading) {
            ForEach(unifiedMailboxManager.mailboxManagers, id: \.account.id) { manager in
                AccountFolderDisclosureView { mailbox in
                    selection = MailboxSelection(accountID: manager.account.id, mailbox: mailbox)
                    showDrawer = false
                }
                .environment(manager.folderManager)
                .error(error(of: manager))
            }
        }
        .task {
            unifiedMailboxManager.update(accounts: accountManager.allAccounts)
            await unifiedMailboxManager.refreshMailboxes()
        }
    }

    // The manager's error as the alert's binding; dismissing the alert clears it
    private func error(of manager: MailboxManager) -> Binding<Error?> {
        Binding(
            get: { manager.error },
            set: { manager.error = $0 as? AccountError })
    }
}

/// Extends `ToolbarPlacement` with platform-appropriate placements for the drawer's toolbars.
private extension ToolbarPlacement {
    /// The navigation bar on iOS; `.automatic` on other platforms.
    static var navigation: Self {
        #if os(iOS)
        .navigationBar
        #else
        .automatic
        #endif
    }
}

/// Extends `ToolbarItemPlacement` with platform-appropriate placements for the drawer's toolbar items.
private extension ToolbarItemPlacement {
    /// The bottom bar on iOS; `.automatic` on other platforms.
    static var bottom: Self {
        #if os(iOS)
        .bottomBar
        #else
        .automatic
        #endif
    }
}
