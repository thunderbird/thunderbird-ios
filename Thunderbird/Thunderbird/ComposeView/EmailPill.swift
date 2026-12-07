// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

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
                Image(systemName: "exclamationmark.triangle")
                    // TODO: Use `.textIconCritical` when bolt is integrated.
                    .foregroundStyle(.red)
            }

            Text(emailAddress)
                // TODO: Switch to `.textIconBrand` and `.textIconSecondary` when bolt is integrated.
                .foregroundStyle(emailAddress.isEmailAddress ? .blue : .red)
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
                        // TODO: Use `.textIconCritical` when bolt is integrated.
                        .fill(.red.opacity(0.2))
                )
        )
    }
}
