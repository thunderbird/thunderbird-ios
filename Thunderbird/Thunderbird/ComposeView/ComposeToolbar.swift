// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import InfomaniakRichHTMLEditor
import SwiftUI

/// `ComposeToolbar` provides formatting controls for a rich HTML editor. The toolbar adapts
/// to whether the keyboard is shown, revealing formatting options when editing and
/// general actions when hidden.
struct ComposeToolbar: View {
    @State private var textAttributes: TextAttributes
    @State private var isShowingLinkAlert: Bool
    @State private var linkText: String = ""
    @State private var linkUrl: String = ""
    @Binding private var keyboardShown: Bool
    @Binding private var selection: String

    /// Creates a new toolbar instance.
    /// - Parameters:
    ///   - textAttributes: A proxy used to query and mutate the rich-text selection attributes.
    ///   - isShowingLinkAlert: A Boolean that indicates whether the link creation alert is presented.
    ///   - linkText: Default text to use for a new link. When empty, the current selection is used.
    ///   - linkUrl: Default URL string to use for a new link.
    ///   - keyboardShown: Binding that indicates whether the editing keyboard is visible.
    ///   - selection: Binding for the current selected text in the editor, used for link insertion.
    init(
        textAttributes: TextAttributes,
        isShowingLinkAlert: Bool = false,
        linkText: String = "",
        linkUrl: String = "",
        keyboardShown: Binding<Bool>,
        selection: Binding<String>
    ) {
        _keyboardShown = keyboardShown
        _selection = selection
        self.textAttributes = textAttributes
        self.isShowingLinkAlert = isShowingLinkAlert
        self.linkText = linkText
        self.linkUrl = linkUrl
    }

    /// The left-aligned portion of the toolbar.
    ///
    /// Displays formatting controls when the keyboard is shown; otherwise shows a
    /// button to reveal the editor toolbar.
    var leftSideToolbar: some View {
        HStack {
            if keyboardShown {
                textEditorToolbar
            } else {
                EditorToolbarButton(systemImage: "textformat", isActive: false) {
                    keyboardShown = true
                }
            }
        }
        .background(.ultraThinMaterial, in: Capsule())
        .shadow(radius: 1)
        .frame(height: 44)
        .padding(.horizontal, 16)
    }

    /// The scrollable set of formatting controls used while editing rich text.
    var textEditorToolbar: some View {
        // Inline bindings allow us to leave the properties as private (set)
        // within `TextAttributes`, and still respond to events.
        let foregroundColor = Binding<Color>(
            get: { textAttributes.foregroundColor ?? .black },
            set: { textAttributes.setForegroundColor(PlatformColor($0)) }
        )

        let backgroundColor = Binding<Color>(
            get: { textAttributes.backgroundColor ?? .white },
            set: { textAttributes.setBackgroundColor(PlatformColor($0)) }
        )

        return ScrollView(.horizontal) {
            HStack(spacing: 4) {
                EditorToolbarButton(systemImage: "checkmark", isActive: false) {
                    keyboardShown = false
                }

                ColorPicker("", selection: foregroundColor, supportsOpacity: false)
                    .labelsHidden()
                    .padding(.leading, 8)
                    // Opacity below .02 seems to disable hit testing for the picker.
                    .opacity(0.02)
                    .overlay {
                        Image(systemName: "character.square")
                            .foregroundStyle(textAttributes.foregroundColor ?? .black)
                            // Additional padding is needed to center the overlay image
                            // within the color picker area.
                            .padding(.leading, 8)
                            .allowsHitTesting(false)
                    }

                ColorPicker("", selection: backgroundColor, supportsOpacity: false)
                    .labelsHidden()
                    .padding(.leading, 8)
                    .opacity(0.02)
                    .overlay {
                        ZStack {
                            Circle()
                                .frame(width: 24, height: 24)
                                .foregroundStyle(textAttributes.backgroundColor ?? .white)
                            Image(systemName: "character.square")
                                .foregroundStyle(textAttributes.foregroundColor ?? .black)
                        }
                        .allowsHitTesting(false)
                        .padding(.leading, 8)
                    }

                Divider()
                    .frame(height: 20)

                EditorToolbarButton(systemImage: "link", isActive: textAttributes.hasLink) {
                    clearLinkInfo()

                    // Assign the default link text to the selected text in the editor.
                    linkText = selection
                    // Remove focus from the webview editor so that focus can be assigned to the alert view text fields.
                    keyboardShown = false
                    // Display the alert to assign link information.
                    isShowingLinkAlert = true
                }
                .alert("Add a link", isPresented: $isShowingLinkAlert) {
                    TextField("Text", text: $linkText)

                    TextField("URL", text: $linkUrl)

                    Button("Submit") {
                        if linkText.isEmpty || linkUrl.isEmpty {
                            textAttributes.unlink()
                            keyboardShown = true
                        } else if let url = URL(string: linkUrl) {
                            keyboardShown = true
                            textAttributes.addLink(url: url, text: linkText)
                        } else {
                            // TODO: Display a warning message here.
                            print("error adding link")
                        }
                    }

                    Button("Cancel", role: .cancel) {
                        if linkText.isEmpty || linkUrl.isEmpty {
                            keyboardShown = true
                        }
                    }
                }

                Divider()
                    .frame(height: 20)

                EditorToolbarButton(systemImage: "bold", isActive: textAttributes.hasBold) {
                    textAttributes.bold()
                }
                EditorToolbarButton(systemImage: "italic", isActive: textAttributes.hasItalic) {
                    textAttributes.italic()
                }
                EditorToolbarButton(systemImage: "underline", isActive: textAttributes.hasUnderline) {
                    textAttributes.underline()
                }
                EditorToolbarButton(systemImage: "strikethrough", isActive: textAttributes.hasStrikethrough) {
                    textAttributes.strikethrough()
                }

                Divider()
                    .frame(height: 20)

                EditorToolbarButton(systemImage: "list.number", isActive: textAttributes.hasOrderedList) {
                    textAttributes.orderedList()
                }
                EditorToolbarButton(systemImage: "list.bullet", isActive: textAttributes.hasUnorderedList) {
                    textAttributes.unorderedList()
                }

                Divider()
                    .frame(height: 20)

                EditorToolbarButton(systemImage: "decrease.indent", isActive: false) {
                    textAttributes.outdent()
                }
                EditorToolbarButton(systemImage: "increase.indent", isActive: false) {
                    textAttributes.indent()
                }

                Divider()
                    .frame(height: 20)
            }
        }
        .scrollIndicators(.hidden)
    }

    /// The right-aligned portion of the toolbar.
    /// Shows undo/redo while editing, and attachment/scheduling/more actions otherwise.
    var rightSideToolbar: some View {
        HStack {
            if keyboardShown {
                EditorToolbarButton(systemImage: "arrow.uturn.backward", isActive: false) {
                    textAttributes.undo()
                }

                EditorToolbarButton(systemImage: "arrow.uturn.forward", isActive: false) {
                    textAttributes.redo()
                }
            } else {
                EditorToolbarButton(systemImage: "paperclip", isActive: false) {
                    print("attachments")
                }

                // TODO: WAITING ON FINAL ICON
                EditorToolbarButton(systemImage: "paperplane.circle", isActive: false) {
                    print("send later")
                }

                EditorToolbarButton(systemImage: "ellipsis", isActive: false) {
                    print("more")
                }
            }
        }
        .background(.ultraThinMaterial, in: Capsule())
        .shadow(radius: 1)
        .frame(height: 44)
        .padding(.trailing, 16)
    }

    /// The composed toolbar layout combining the left and right sections.
    var body: some View {
        HStack {
            leftSideToolbar
                .padding(.bottom, (keyboardShown ? 8 : 16))

            Spacer()

            rightSideToolbar
                .padding(.bottom, (keyboardShown ? 8 : 16))
        }
    }

    /// Clears temporary link text and URL state.
    private func clearLinkInfo() {
        linkText = ""
        linkUrl = ""
    }
}

/// A small, rounded toolbar button that reflects the current formatting state.
struct EditorToolbarButton: View {
    /// The system image used to render the button's icon.
    let systemImage: String
    /// Indicates whether the control is currently active (e.g., bold is applied).
    let isActive: Bool
    /// The action to perform when the button is tapped.
    let action: () -> Void

    /// The visual representation of the toolbar button.
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body)
                .frame(width: 36, height: 36)
                .foregroundStyle(isActive ? Color.accentColor : .primary)
                .background(isActive ? Color.accentColor.opacity(0.2) : .clear, in: .rect(cornerRadius: 12))
        }
    }
}

#Preview {
    @Previewable @State var textAttributes = TextAttributes()
    @Previewable @State var keyboardShown = false
    @Previewable @State var selection = ""

    ComposeToolbar(textAttributes: textAttributes, keyboardShown: $keyboardShown, selection: $selection)
}
