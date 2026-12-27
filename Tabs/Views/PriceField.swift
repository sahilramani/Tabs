//
//  PriceField.swift
//  Tabs
//
//  An editable price. It keeps what is typed until editing ends, and then
//  shows it as a price.
//
//  PRIVACY: purely presentational. No I/O, no network.
//

import SwiftUI

/// `TextField(value:format:)` looks the same, but on iOS 26.5 it sometimes
/// formats the first digit already: typing 25 left $2.00.
struct PriceField: View {
    let placeholder: String
    @Binding var price: Decimal?
    let currencyCode: String
    let startsEditing: Bool

    @State private var text: String
    @FocusState private var isFocused: Bool

    init(placeholder: String, price: Binding<Decimal?>, currencyCode: String, startsEditing: Bool = false) {
        self.placeholder = placeholder
        self._price = price
        self.currencyCode = currencyCode
        self.startsEditing = startsEditing
        self._text = State(initialValue: Self.text(for: price.wrappedValue, in: currencyCode))
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.decimalPad)
            .focused($isFocused, startsEditing: startsEditing)
            .onChange(of: text) {
                // What this view writes is rounded, so it isn't a new price.
                if text != formattedPrice { price = CurrencyFormat.amount(in: text, code: currencyCode) }
            }
            .onChange(of: price) {
                if price != CurrencyFormat.amount(in: text, code: currencyCode) { text = formattedPrice }
            }
            .onChange(of: isFocused) {
                if !isFocused { text = formattedPrice }
            }
    }

    private var formattedPrice: String { Self.text(for: price, in: currencyCode) }

    private static func text(for price: Decimal?, in currencyCode: String) -> String {
        price.map { CurrencyFormat.string(from: $0, code: currencyCode) } ?? ""
    }
}
