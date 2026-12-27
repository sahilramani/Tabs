//
//  FittingRow.swift
//  Tabs
//
//  A label with its value at the trailing edge, for settings-style rows. Once
//  the text is too large for both on one line, the value drops below the label
//  instead of squeezing it.
//
//  PRIVACY: purely presentational. No I/O, no network.
//

import SwiftUI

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
