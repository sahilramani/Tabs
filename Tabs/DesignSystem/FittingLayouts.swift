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

/// A message in the middle of the screen, such as an empty state, that scrolls
/// when it is taller than the screen.
///
/// It is a scroll view at any height. Switching to one only when needed can
/// hang the app: scrolling collapses the large title, the message then fits,
/// the title comes back, and it no longer fits.
struct ScrollsWhenTall<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { screen in
            ScrollView {
                content
                    .frame(maxWidth: .infinity, minHeight: screen.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}
