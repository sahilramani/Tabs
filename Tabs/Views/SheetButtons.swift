//
//  SheetButtons.swift
//  Tabs
//
//  Buttons for the bar of a sheet: the system's symbols from iOS 26 on, words
//  before that. iPhone Duo relies on the symbols. It keeps them on the side of
//  the screen, while a button with only a word scrolls away with the title.
//
//  PRIVACY: purely presentational. No I/O, no network.
//

import SwiftUI

struct SheetButton: View {
    private let title: LocalizedStringKey
    private let symbol: String
    private let action: () -> Void

    static func cancel(_ action: @escaping () -> Void) -> SheetButton {
        SheetButton(title: "Cancel", symbol: "xmark", action: action)
    }

    static func confirm(_ title: LocalizedStringKey, _ action: @escaping () -> Void) -> SheetButton {
        SheetButton(title: title, symbol: "checkmark", action: action)
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(title, systemImage: symbol, action: action)
        } else {
            Button(title, action: action)
        }
    }
}

/// Closes a sheet that has nothing to save.
struct CloseSheetItem: ToolbarContent {
    let action: () -> Void

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark", action: action)
            }
        } else {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: action)
            }
        }
    }
}
