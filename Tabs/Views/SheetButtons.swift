//
//  SheetButtons.swift
//  Tabs
//
//  Buttons in sheets. Those in the bar show the system's symbols from iOS 26
//  on, and words before that. iPhone Duo relies on the symbols. It keeps them
//  on the side of the screen, while a button with only a word scrolls away with
//  the title.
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

extension View {
    /// For buttons that scroll along with the sheet they are in. From iOS 18
    /// on, those also fire when the finger on them scrolls the sheet or pulls
    /// it down. A tap gesture of their own makes them let go again.
    ///
    /// Not for a button that is a whole row of a list. The list tells drags
    /// from taps itself there, and the gesture would keep the taps.
    func ignoresDrags() -> some View {
        simultaneousGesture(TapGesture())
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
