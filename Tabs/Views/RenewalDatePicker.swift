//
//  RenewalDatePicker.swift
//  Tabs
//
//  The next renewal of a subscription: a date from today on.
//
//  PRIVACY: purely presentational. No I/O, no network.
//

import SwiftUI

/// A row like the ones around it, and a calendar that opens in the row below.
///
/// Not the system's date button. From iOS 26 on that one can show 12/30/26
/// where Dec 30, 2026 would fit, and at the largest text sizes it is wider than
/// the rows of a small iPhone.
struct RenewalDatePicker: View {
    @Binding var date: Date
    /// The list or form these rows are in.
    let list: ScrollViewProxy

    @State private var isOpen = false

    var body: some View {
        Button(action: toggle) {
            ValueRow(
                label: "Next renewal",
                value: date.formatted(date: .abbreviated, time: .omitted),
                hasChevron: true,
                isOpen: isOpen
            )
        }
        .accessibilityHint(isOpen ? "Closes the calendar" : "Opens a calendar")
        .id(Self.rowID)

        if isOpen {
            DatePicker(
                "Next renewal",
                selection: $date,
                in: Calendar.current.startOfDay(for: .now)...,
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            // Any larger and the names of the weekdays touch. The rest of the
            // calendar hardly grows from here on.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            // Lines the month up with the label above.
            .padding(.horizontal, -12)
        }
    }

    private static let rowID = "Next renewal"

    private func toggle() {
        // The keyboard would cover the calendar.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(.snappy(duration: 0.25)) {
            isOpen.toggle()
        } completion: {
            // On most iPhones the calendar ends below the screen. This goes to
            // the row above it, because a list that is asked for a row it
            // doesn't have yet crashes.
            guard isOpen else { return }
            withAnimation { list.scrollTo(Self.rowID, anchor: .top) }
        }
    }
}
