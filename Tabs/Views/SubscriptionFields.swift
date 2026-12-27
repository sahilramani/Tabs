//
//  SubscriptionFields.swift
//  Tabs
//
//  A subscription's name and price as rows of a form. Adding one by hand and
//  editing one use the same two.
//
//  PRIVACY: purely presentational. No I/O, no network.
//

import SwiftUI

struct NameRow: View {
    @Binding var name: String
    var startsEditing = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            BrandAvatar(name: trimmedName.isEmpty ? "?" : trimmedName, size: 44)
            // A placeholder doesn't wrap.
            NameField(
                placeholder: dynamicTypeSize.isAccessibilitySize ? "Name" : "Name (e.g. Netflix)",
                name: $name,
                startsEditing: startsEditing
            )
            .textInputAutocapitalization(.words)
        }
    }
}

struct PriceRow: View {
    @Binding var price: Decimal?
    var currencyCode = CurrencyFormat.code
    var startsEditing = false

    @FocusState private var isFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The field gets its own line at accessibility text sizes. One layout
    /// either way, so changing the size mid-edit keeps the keyboard up.
    private var layout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout())
    }

    var body: some View {
        layout {
            Text("Price")
            TextField(
                CurrencyFormat.string(from: 9.99, code: currencyCode),
                value: $price,
                format: .currency(code: currencyCode)
            )
            .keyboardType(.decimalPad)
            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
            .focused($isFocused, startsEditing: startsEditing)
        }
    }
}

extension View {
    /// Binds the focus of a field and, if asked to, puts the cursor in it once
    /// it is there.
    func focused(_ isFocused: FocusState<Bool>.Binding, startsEditing: Bool) -> some View {
        modifier(StartsEditing(isFocused: isFocused, isWanted: startsEditing))
    }
}

private struct StartsEditing: ViewModifier {
    let isFocused: FocusState<Bool>.Binding
    let isWanted: Bool

    /// A row of a form appears again whenever it scrolls back into view.
    @State private var hasStarted = false

    func body(content: Content) -> some View {
        content
            .focused(isFocused)
            .task {
                guard isWanted, !hasStarted else { return }
                hasStarted = true
                // Up to iOS 18, a field can't have the cursor until its sheet
                // is in place, so ask again until it does.
                for _ in 1...20 {
                    isFocused.wrappedValue = true
                    try? await Task.sleep(for: .milliseconds(50))
                    if isFocused.wrappedValue || Task.isCancelled { return }
                }
            }
    }
}
