//
//  DismissWhen.swift
//  Tabs
//
//  Leaves a pushed screen without the screen itself depending on `dismiss`.
//
//  PRIVACY: purely navigational. No I/O, no network.
//

import SwiftUI

extension View {
    /// Goes back to the previous screen once `condition` becomes true.
    ///
    /// Screens pushed onto a navigation stack use this instead of reading
    /// `\.dismiss` themselves. iOS 17 replaces that value whenever it lays the
    /// stack out, which rebuilds a screen that reads it, which can lay the
    /// stack out again. Opening the trash never got out of that loop.
    func dismiss(when condition: Bool) -> some View {
        modifier(DismissWhen(condition: condition))
    }
}

private struct DismissWhen: ViewModifier {
    let condition: Bool

    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.onChange(of: condition) { _, isMet in
            if isMet { dismiss() }
        }
    }
}
