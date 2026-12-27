//
//  RenewalDatePicker.swift
//  Tabs
//
//  The next renewal of a subscription: a date from today on.
//
//  PRIVACY: purely presentational. No I/O, no network.
//

import SwiftUI

struct RenewalDatePicker: View {
    @Binding var date: Date

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // iOS 17, and forms on iOS 18, keep the date beside its label at every
        // text size. At the largest that leaves the label no width at all.
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading) {
                Text("Next renewal")
                    .accessibilityHidden(true)
                picker
                    .labelsHidden()
            }
            // The largest dates are a little wider than the row of a small
            // screen. A width of its own keeps the label in line regardless.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        } else {
            picker
        }
    }

    private var picker: some View {
        DatePicker(
            "Next renewal",
            selection: $date,
            in: Calendar.current.startOfDay(for: .now)...,
            displayedComponents: .date
        )
    }
}
