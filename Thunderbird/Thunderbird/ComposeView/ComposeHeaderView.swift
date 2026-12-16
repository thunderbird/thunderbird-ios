// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Account
import BoltUI
import SwiftUI
import Core

/// A header view for composing an email.
///
/// `ComposeHeaderView` manages sender selection, recipient address
/// fields (To, Cc, Bcc, Reply-To), and the subject line. It supports expanding
/// and collapsing additional recipient fields and can prepopulate values from an existing `Email`.
struct ComposeHeaderView: View {
    /// Provides access to available accounts for sending emails.
    @Environment(AccountManager.self) private var accountManager: AccountManager
    /// An optional email used to prepopulate header fields when replying or forwarding.
    @State var email: Email?
    /// The subject of the email.
    @State private var subject: String = ""
    /// The list of primary recipients.
    @State private var toRecipients: [String] = []
    /// The list of Reply-To addresses.
    @State private var replyToRecipients: [String] = []
    /// The list of carbon copy (Cc) recipients.
    @State private var ccRecipients: [String] = []
    /// The list of blind carbon copy (Bcc) recipients.
    @State private var bccRecipients: [String] = []
    /// The unique id of the currently selected sender account.
    @State private var selectedSender: UUID = UUID()
    /// Controls whether the Cc and Bcc fields are visible.
    @State private var showCCBCC: Bool = false
    /// Controls whether the Reply-To field is visible.
    @State private var showReplyTo: Bool = false

    /// A user-visible label reflecting the current Cc and Bcc counts.
    var ccBccString: String {
        let ccString = (ccRecipients.count > 0) ? "Cc: \(ccRecipients.count)" : "Cc"
        let bccString = (bccRecipients.count > 0) ? "Bcc \(bccRecipients.count)" : "Bcc"
        return "\(ccString)/\(bccString)"
    }

    /// Populates header fields from an existing email.
    /// - Parameter email: The source email from which to populate the headers.
    func populateFromEmail(_ email: Email?) {
        guard let email else { return }

        subject = email.subject ?? subject

        toRecipients = email.toStringArray
        replyToRecipients = email.replyToStringArray
        ccRecipients = email.ccStringArray
        bccRecipients = email.bccStringArray
    }

    /// The account selection field for the message sender.
    var fromField: some View {
        HStack {
            Text("from_header")
                .fontWeight(.semibold)
                .foregroundStyle(Color(.textIcon(.muted)))

            Menu(accountManager.account(for: selectedSender)?.name ?? "select an account") {
                ForEach(accountManager.allAccounts) { account in
                    Button {
                        selectedSender = account.id
                    } label: {
                        HStack {
                            Image(systemName: "checkmark")
                                .tint(selectedSender == account.id ? .blue : .clear)

                            Text(account.name)
                        }
                    }
                }
            }
            .foregroundStyle(Color(.textIcon(.brand)))

            Spacer()
        }
    }

    /// The composed header layout including sender, recipients, and subject.
    var body: some View {
        VStack(spacing: 12) {
            Group {
                HStack {
                    fromField

                    Spacer()

                    Button("", systemImage: (showReplyTo ? "chevron.up" : "chevron.down")) {
                        withAnimation {
                            showReplyTo.toggle()
                        }
                    }
                    .contentTransition(.symbolEffect(.replace.magic(fallback: .downUp)))
                    .foregroundStyle(Color(.textIcon(.secondary)))
                }

                if showReplyTo {
                    Divider()
                    MultiAddressBar("reply_to_header", $replyToRecipients)
                }

                Divider()

                HStack {
                    MultiAddressBar("to_header", $toRecipients)

                    Button {
                        withAnimation {
                            showCCBCC.toggle()
                        }
                    } label: {
                        Text(ccBccString)
                            .padding(4)
                            .padding(.horizontal, 12)
                    }
                    .tint(Color(.textIcon(.brand)))
                    .overlay(
                        Capsule()
                            .stroke(lineWidth: 1)
                            .foregroundStyle(Color(.textIcon(.brand)))
                    )
                }
            }

            if showCCBCC {
                Divider()
                MultiAddressBar("cc_header", $ccRecipients)
                Divider()
                MultiAddressBar("bcc_header", $bccRecipients)
            }

            Divider()

            HStack {
                Text("subject_header")
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(.textIcon(.muted)))
                TextField("", text: $subject, axis: .vertical)
                    .font(.subheadline)
                    .lineLimit(1...3)
            }

            Divider()
        }
        .padding()
        .onAppear {
            selectedSender = accountManager.allAccounts.first?.id ?? UUID()
            populateFromEmail(email)
        }
    }
}

#Preview {
    @Previewable @State var accountManager: AccountManager = AccountManager()

    ComposeHeaderView()
        .environment(accountManager)
}
