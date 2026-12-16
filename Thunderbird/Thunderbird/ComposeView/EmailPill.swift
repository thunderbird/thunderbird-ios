// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import BoltUI
import SwiftUI

/// A pill view representing a single email address. Invalid addresses are indicated visually
/// Tapping the pill removes it from the list and returns the address for editing.
struct EmailPill: View {
    /// The email address this pill displays.
    @State private var emailAddress: String
    /// Tracks selection state for the pill.
    @State private var selectedEmail: String?
    /// The collection of current entries.
    @Binding private var entries: [String]
    /// Invoked when the pill is tapped to return the address to the caller.
    private let onTap: (String) -> Void

    var selected: Bool {
        selectedEmail == emailAddress
    }

    /// Creates an email pill view.
    /// - Parameters:
    ///   - email: The email address to display.
    ///   - currentEntries: A binding to the array of existing entries.
    ///   - onTap: A closure called when the pill is tapped, providing the address.
    init(_ email: String, _ currentEntries: Binding<[String]>, onTap: @escaping (String) -> Void) {
        emailAddress = email
        _entries = currentEntries
        self.onTap = onTap
    }

    /// The visual representation of the email address pill, with validation feedback.
    var body: some View {
        HStack {
            if !emailAddress.isEmailAddress {
                Image(Icon.triangleError)
                    .foregroundStyle(Color(.textIcon(.critical)))
            }

            Text(emailAddress)
                .foregroundStyle(Color(.textIcon(emailAddress.isEmailAddress ? .brand : .secondary)))
                .onTapGesture {
                    withAnimation {
                        onTap(emailAddress)
                        let _ = entries.remove(at: entries.firstIndex(of: emailAddress)!)
                    }
                }
        }
        .padding(4)
        .padding(.horizontal, 8)
        .background(
            emailAddress.isEmailAddress
                ? AnyView(
                    Capsule()
                        .stroke(lineWidth: 0.5)
                        .foregroundStyle(.gray)
                )
                : AnyView(
                    Capsule()
                        .fill(Color(.critical(.soft)))
                )
        )
    }
}

#if DEBUG

// MARK: - Previews

#Preview("Email Pill Cases") {
    EmailPillCasesPreview()
}

#Preview("Email Pill Cases (Dark)") {
    EmailPillCasesPreview()
        .preferredColorScheme(.dark)
}

#Preview("Email Pill Cases (Large Text)") {
    EmailPillCasesPreview()
        .dynamicTypeSize(.accessibility2)
}

#Preview("Email Pills in an Address Bar") {
    // Interactive: tapping a pill removes it, as in the composer.
    @Previewable @State var entries: [String] = [
        "user@example.com",
        "hello",
        "jane@example.com",
        "abc@",
        "team@thunderbird.net"
    ]

    HStackWrap {
        ForEach(entries, id: \.self) { email in
            EmailPill(email, $entries) { _ in }
        }
    }
    .padding()
}

/// Addresses covering every visual state of `EmailPill`, labeled with what each case checks.
private let emailPillPreviewCases: [(label: String, email: String)] = [
    ("Valid", "user@example.com"),
    ("Valid, display name", "Jane Doe <jane@example.com>"),
    ("Valid, no TLD (passes the loose check)", "a@b"),
    ("Invalid, no @", "hello"),
    ("Invalid, no domain", "abc@"),
    ("Invalid, no local part", "@example.com"),
    ("Invalid, empty", ""),
    ("Long valid", "firstname.lastname.with.a.long.local.part@subdomain.example-company.com"),
    ("Long invalid", "firstname.lastname.with.a.long.local.part.and.no.domain")
]

/// A labeled gallery of every `EmailPill` case. Pills are static: tapping one doesn't remove it.
private struct EmailPillCasesPreview: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(emailPillPreviewCases, id: \.label) { previewCase in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(previewCase.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        EmailPill(
                            previewCase.email,
                            .constant([previewCase.email])
                        ) { _ in }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }
}
#endif
