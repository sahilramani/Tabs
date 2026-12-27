//
//  FittingLayouts.swift
//  Tabs
//
//  Layouts that change shape when large text no longer fits, instead of
//  squeezing it or cutting it off.
//
//  PRIVACY: purely presentational. No I/O, no network.
//

import SwiftUI

/// A label with its value at the trailing edge, for settings-style rows. Once
/// both don't fit on one line, the value drops below the label.
struct FittingRow<Label: View, Value: View>: View {
    @ViewBuilder let label: Label
    @ViewBuilder let value: Value

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                label
                Spacer()
                value
            }
            VStack(alignment: .leading, spacing: 4) {
                label
                value
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A message in the middle of the screen, such as an empty state, that starts
/// to scroll when it is taller than the screen.
struct ScrollsWhenTall<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            // Held to its own height, or it would shrink until it fits.
            content.fixedSize(horizontal: false, vertical: true)
            ScrollView { content }
        }
    }
}
