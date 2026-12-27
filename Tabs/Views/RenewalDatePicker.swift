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

    var body: some View {
        // The picker's own label stays beside the date at every text size on
        // iOS 17, and in forms on iOS 18. The largest leaves it no width.
        FittingRow {
            Text("Next renewal")
                .accessibilityHidden(true)
        } value: {
            DatePicker(
                "Next renewal",
                selection: $date,
                in: Calendar.current.startOfDay(for: .now)...,
                displayedComponents: .date
            )
            .labelsHidden()
        }
    }
}
