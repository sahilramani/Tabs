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
        ViewThatFits(in: .horizontal) {
            HStack {
                label
                Spacer()
                // From iOS 26 on, a picker that is offered less width at first
                // shows 12/30/26, and keeps to that.
                picker
                    .fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                label
                // Lines up the date itself with the label, not the gray around
                // it. The largest dates need that room on a small iPhone.
                picker
                    .padding(.leading, -12)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    private var label: some View {
        Text("Next renewal")
            .accessibilityHidden(true)
    }

    private var picker: some View {
        DatePicker(
            "Next renewal",
            selection: $date,
            in: Calendar.current.startOfDay(for: .now)...,
            displayedComponents: .date
        )
        .labelsHidden()
    }
}
