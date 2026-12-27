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
                // It fits, so it gets the width it asks for. A date picker
                // that is offered less at first shortens its date.
                value
                    .fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 4) {
                label
                value
            }
            // Buttons and menus center the lines of their label.
            .multilineTextAlignment(.leading)
            // On a small screen the largest dates are a little wider than the
            // row. With a width of its own it keeps the label in line.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A settings-style row of text. The chevron says that a tap does something.
struct ValueRow: View {
    let label: String
    let value: String
    var hasChevron = false

    var body: some View {
        HStack {
            FittingRow {
                Text(label)
                    .foregroundStyle(Theme.label)
            } value: {
                Text(value)
                    .foregroundStyle(Theme.secondary)
            }
            if hasChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
            }
        }
        .contentShape(Rectangle())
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

extension View {
    /// Gives every text in a list row all of its lines. A stack offers its
    /// views equal shares of the row's height, and one that needs more than
    /// its share would lose a line.
    func keepsAllLines() -> some View {
        fixedSize(horizontal: false, vertical: true)
    }

    /// Holds a list to a readable column in the middle of a wide screen, such
    /// as an unfolded iPhone Duo, so a label and its value stay together.
    func readableColumn() -> some View {
        modifier(ReadableColumn(title: nil, titleMode: .inline))
    }

    /// Also moves the title above the column. The system would leave it at the
    /// edge of a wide screen, far from the rows.
    func readableColumn(
        title: LocalizedStringKey,
        titleMode: NavigationBarItem.TitleDisplayMode = .inline
    ) -> some View {
        modifier(ReadableColumn(title: title, titleMode: titleMode))
            .navigationTitle(title)
    }
}

private struct ReadableColumn: ViewModifier {
    let title: LocalizedStringKey?
    let titleMode: NavigationBarItem.TitleDisplayMode
    /// What centers the column, or nil while the screen isn't wide.
    @State private var margins: EdgeInsets?

    func body(content: Content) -> some View {
        content
            .contentMargins(.leading, margins?.leading, for: .scrollContent)
            .contentMargins(.trailing, margins?.trailing, for: .scrollContent)
            // Content margins count from the screen's edge, so they have to
            // include the bar on the side of an unfolded iPhone Duo.
            .onGeometryChange(for: EdgeInsets?.self) { screen in
                let columnWidth: CGFloat = 600
                let margin = (screen.size.width - columnWidth) / 2
                guard margin > 20 else { return nil }
                return EdgeInsets(
                    top: 0,
                    leading: screen.safeAreaInsets.leading + margin,
                    bottom: 0,
                    trailing: screen.safeAreaInsets.trailing + margin
                )
            } action: {
                margins = $0
            }
            .navigationBarTitleDisplayMode(margins == nil ? titleMode : .inline)
            .toolbar {
                if let title, margins != nil {
                    ToolbarItem(placement: .principal) {
                        Text(title)
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
    }
}
