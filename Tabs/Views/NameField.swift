//
//  NameField.swift
//  Tabs
//
//  An editable subscription name that wraps instead of scrolling out of sight,
//  so the whole name can be read at every text size. It is still one line of
//  text: Return ends editing, and pasted line breaks become spaces.
//
//  PRIVACY: purely presentational. No I/O, no network.
//

import SwiftUI

struct NameField: View {
    let placeholder: String
    @Binding var name: String
    var editingColor = Theme.label
    var startsEditing = false

    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $name, axis: .vertical)
            .font(.headline)
            .foregroundStyle(isFocused ? editingColor : Theme.label)
            .focused($isFocused, startsEditing: startsEditing)
            .submitLabel(.done)
            // A field that wraps takes Return as a line break, so undo that
            // here. `onSubmit` never fires for one.
            .onChange(of: name) { old, new in
                guard let edit = Self.withoutLineBreaks(new, replacing: old) else { return }
                name = edit.name
                if edit.isDone { isFocused = false }
            }
    }

    /// What `new` should become when it contains a line break, or `nil` when
    /// it doesn't. `isDone` means the edit ended with one, as Return does.
    nonisolated static func withoutLineBreaks(_ new: String, replacing old: String) -> (name: String, isDone: Bool)? {
        guard new.contains(where: \.isNewline) else { return nil }
        let head = zip(old, new).prefix { $0 == $1 }.count
        let tail = zip(old.dropFirst(head).reversed(), new.dropFirst(head).reversed()).prefix { $0 == $1 }.count
        let inserted = new.dropFirst(head).dropLast(tail)

        // Return on its own changes nothing, wherever the cursor was.
        let isReturn = !inserted.isEmpty && inserted.allSatisfy(\.isNewline)
        let name = (isReturn ? old : new)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: " ")
        return (name, inserted.last?.isNewline ?? false)
    }
}
