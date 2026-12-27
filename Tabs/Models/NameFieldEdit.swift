//
//  NameFieldEdit.swift
//  Tabs
//
//  The review card's name field wraps (a vertical-axis TextField), and a
//  vertical field takes Return as a line break. This decides what an edit
//  means: a lone Return ends editing and leaves the name as it was, wherever
//  the cursor sat; any other line break (a paste) becomes a single space, so
//  a name never holds a newline. Pure string logic so it's unit-testable.
//
//  PRIVACY: string handling only. No I/O.
//

import Foundation

enum NameFieldEdit: Equatable {
    /// Store this text.
    case accept(String)
    /// The edit was a Return: keep the old text and end editing.
    case commit

    static func resolve(old: String, new: String) -> NameFieldEdit {
        guard new.contains(where: \.isNewline) else { return .accept(new) }

        // A typed Return inserts exactly one line break at the cursor (over
        // the selection, if there is one), so the inserted span is that
        // single character.
        if let inserted = insertedText(old: old, new: new),
           inserted.count == 1, inserted.first?.isNewline == true {
            return .commit
        }

        return .accept(collapsingLineBreaks(in: new))
    }

    /// What `new` adds over `old`: the span between their common prefix and
    /// common suffix. Nil when nothing was inserted.
    static func insertedText(old: String, new: String) -> Substring? {
        let oldChars = Array(old), newChars = Array(new)
        var prefix = 0
        while prefix < oldChars.count, prefix < newChars.count,
              oldChars[prefix] == newChars[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < oldChars.count - prefix, suffix < newChars.count - prefix,
              oldChars[oldChars.count - 1 - suffix] == newChars[newChars.count - 1 - suffix] {
            suffix += 1
        }
        let start = new.index(new.startIndex, offsetBy: prefix)
        let end = new.index(new.endIndex, offsetBy: -suffix)
        return start < end ? new[start..<end] : nil
    }

    /// Each run of line breaks becomes one space.
    static func collapsingLineBreaks(in text: String) -> String {
        var result = ""
        var lastWasBreak = false
        for character in text {
            if character.isNewline {
                if !lastWasBreak { result.append(" ") }
                lastWasBreak = true
            } else {
                result.append(character)
                lastWasBreak = false
            }
        }
        return result
    }
}
