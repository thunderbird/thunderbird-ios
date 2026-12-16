// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import BoltUI
import SwiftUI

/// A multi-entry address bar for collecting email addresses. allows users to type addresses and press Return to convert them into pills.
struct MultiAddressBar: View {
    /// The collection of entered email addresses.
    @Binding private var entries: [String]
    /// The current text input before being committed as a pill.
    @State private var entryString: String = ""
    /// Tracks focus for the text field to support editing and pill reinsertion.
    @FocusState private var isEntryFocused: Bool

    /// The localized header label displayed next to the text field.
    private var headerText: LocalizedStringResource
    /// An optional callback executed when a pill is tapped.
    private var onPillTap: ((String) -> Void)?

    /// Creates a multi-entry address bar.
    /// - Parameters:
    ///   - header: The localized header label to display.
    ///   - entries: A binding to the array of entered email addresses.
    ///   - onPillTap: An optional callback invoked when an address pill is tapped.
    init(
        _ header: LocalizedStringResource = "",
        _ entries: Binding<[String]>,
        onPillTap: ((String) -> Void)? = nil
    ) {
        headerText = header
        _entries = entries
        self.onPillTap = onPillTap
    }

    /// The address bar layout with a text field and a wrap of address pills.
    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(headerText)
                    .fixedSize()
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(.textIcon(.muted)))

                TextField("", text: $entryString)
                    .textFieldStyle(.automatic)
                    .focused($isEntryFocused)
                    #if os(iOS)
                .autocapitalization(.none)
                    #endif
                    .autocorrectionDisabled()
                    .focusable()
                    .onSubmit {
                        withAnimation {
                            entries.append(entryString)
                            entryString = ""
                        }
                    }
            }

            HStackWrap {
                ForEach(entries, id: \.self) { email in
                    EmailPill(email, $entries) { tapped in
                        withAnimation {
                            entryString = tapped
                        }
                        isEntryFocused = true
                        onPillTap?(tapped)
                    }
                }
            }
        }
    }
}
