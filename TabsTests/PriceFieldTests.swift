//
//  PriceFieldTests.swift
//  TabsTests
//
//  How a price field reads what is in it: its own text, and what is typed.
//

import XCTest
@testable import Tabs

final class PriceFieldTests: XCTestCase {

    func testWhatIsShownReadsBack() {
        for code in ["USD", "CAD", "EUR", "GBP", "CHF", "JPY"] {
            for amount in [1, 25, 1234] as [Decimal] {
                let text = CurrencyFormat.string(from: amount, code: code)
                XCTAssertEqual(CurrencyFormat.amount(in: text, code: code), amount, text)
            }
        }
    }

    func testEveryKeyMakesANumber() {
        let point = Locale.current.decimalSeparator ?? "."
        let typed = ["2": "2", "25": "25", "25\(point)": "25", "25\(point)4": "25.4", "25\(point)49": "25.49"]
        for code in ["USD", "EUR"] {
            for (text, amount) in typed {
                XCTAssertEqual(CurrencyFormat.amount(in: text, code: code), Decimal(string: amount), "\(text) in \(code)")
            }
        }
    }

    func testDeletingAPrice() throws {
        let price = try XCTUnwrap(Decimal(string: "15.49"))
        for (code, symbol) in [("USD", "$"), ("EUR", "€")] {
            let shown = CurrencyFormat.string(from: price, code: code)
            let oneDigitLess = shown.replacingOccurrences(of: "49", with: "4")
            XCTAssertEqual(CurrencyFormat.amount(in: oneDigitLess, code: code), Decimal(string: "15.4"), oneDigitLess)
            for text in [symbol, ""] { XCTAssertNil(CurrencyFormat.amount(in: text, code: code), text) }
        }
    }
}
