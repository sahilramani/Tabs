//
//  WrappingNameField.swift
//  Tabs
//
//  A one-line-at-heart name field that wraps instead of truncating, so a
//  long name shows in full at every text size.
//

import SwiftUI

/// A text field for a short name that wraps onto more lines when it needs
/// to. Return ends editing and leaves the name as it was; pasted line breaks
/// become single spaces. Both rules live in `NameFieldEdit`.
///
/// Tinted with the accent color while editing. Set the font from outside.
struct WrappingNameField: View {
    let title: String
    @Binding var text: String

    @FocusState private var isFocused: Bool

    init(_ title: String, text: Binding<String>) {
        self.title = title
        self._text = text
    }

    var body: some View {
        TextField(title, text: Binding(
            get: { text },
            set: { newValue in
                switch NameFieldEdit.resolve(old: text, new: newValue) {
                case .accept(let edited): text = edited
                case .commit: isFocused = false
                }
            }
        ), axis: .vertical)
        .submitLabel(.done)
        .foregroundStyle(isFocused ? Theme.accent : Theme.label)
        .focused($isFocused)
    }
}
