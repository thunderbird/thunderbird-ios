// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import SwiftUI
import Core

/// A container view for composing or editing an email message.
struct ComposeView: View {
    /// The optional email to edit. When nil, a new draft is composed.
    @State var email: Email?

    var body: some View {
        EmailBodyView(email: email, editable: true)
            .toolbar {
                ToolbarItem(placement: .trailing) {
                    Button(action: {

                    }) {
                        Image(systemName: "archivebox")
                            .foregroundStyle(.foreground)
                    }
                }
            }
    }
}

/// Extends `ToolbarItemPlacement` to modify the default positioning for toolar items.
private extension ToolbarItemPlacement {
    static var trailing: Self {
        #if os(iOS)
        .topBarTrailing
        #else
        .automatic
        #endif
    }
}
