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

extension View {
    /// Holds a list to a readable column in the middle of a wide screen, such
    /// as an unfolded iPhone Duo, so a label and its value stay together.
    /// `isActive` tells the caller whether the screen is that wide.
    func readableColumn(isActive: Binding<Bool> = .constant(false)) -> some View {
        modifier(ReadableColumn(isActive: isActive))
    }
}

private struct ReadableColumn: ViewModifier {
    private static let maxWidth: CGFloat = 600

    @Binding var isActive: Bool
    /// What centers the column, or nil while the screen isn't wide.
    @State private var margin: CGFloat?

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, margin, for: .scrollContent)
            // Content margins count from the screen's edge, so the width has
            // to include the toolbar column an unfolded iPhone Duo reserves.
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width + $0.safeAreaInsets.leading + $0.safeAreaInsets.trailing
            } action: { width in
                let isWide = width > Self.maxWidth + 40
                margin = isWide ? (width - Self.maxWidth) / 2 : nil
                isActive = isWide
            }
    }
}
