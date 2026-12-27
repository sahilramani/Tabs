//
//  CurrencyFormat.swift
//  Tabs
//
//  Small, shared currency formatting helper so views and models don't repeat
//  the locale-currency dance. Pure formatting — no I/O, no network.
//

import Foundation

enum CurrencyFormat {
    /// The device's current currency code, defaulting to USD if unavailable.
    /// Used as the fallback when a record carries no detected currency.
    static var deviceCode: String { Locale.current.currency?.identifier ?? "USD" }

    /// Back-compat alias used by the manual-entry and detail screens.
    static var code: String { deviceCode }

    /// Formats a `Decimal` as a currency string in `code` (e.g. "$15.49",
    /// "€9,99"), defaulting to the device currency when `code` is nil. The
    /// *grouping and symbol placement* still follow the user's locale; only
    /// the currency itself is pinned, so a `$` charge never renders as `€`.
    static func string(from amount: Decimal, code: String? = nil) -> String {
        amount.formatted(.currency(code: code ?? deviceCode))
    }

    /// The amount in a string that `string(from:code:)` made or a person
    /// typed, with or without the symbol, or `nil` when it isn't a number.
    static func amount(in string: String, code: String? = nil) -> Decimal? {
        let format = Decimal.FormatStyle.Currency(code: code ?? deviceCode)
        if let amount = try? Decimal(string, format: format) { return amount }
        // Before iOS 26, it only knows the symbol of the region's own currency.
        let number = string.filter { !$0.isLetter && !$0.isCurrencySymbol && !$0.isWhitespace }
        return try? Decimal(number, format: format)
    }
}
