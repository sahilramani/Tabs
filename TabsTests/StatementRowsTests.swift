//
//  StatementRowsTests.swift
//  TabsTests
//
//  Puts charges back together from texts at made-up positions, laid out the
//  way bank apps and statements do. ScreenshotScanTests does the same with
//  pictures.
//

import XCTest
@testable import Tabs

final class StatementRowsTests: XCTestCase {

    private let detector = RecurringChargeDetector()

    /// A text whose left edge or, for an amount, right edge is at `x`, in points
    /// of a screen of 400 x 800.
    private func text(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat = 16) -> PositionedText {
        let width = CGFloat(string.count) * size / 2
        let middle = detector.isAmount(string) ? x - width / 2 : x + width / 2
        return PositionedText(text: string, x: middle / 400, y: y / 800, width: width / 400, height: size / 800)
    }

    private func charges(_ texts: [PositionedText]) -> [StatementLine] {
        // Vision's order doesn't matter, only the positions.
        StatementRows(detector: detector).charges(in: texts.sorted { $0.text < $1.text })
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func assertEqual(
        _ lines: [StatementLine], _ expected: [(String, Date?)], file: StaticString = #filePath, line: UInt = #line
    ) {
        let day = { (date: Date?) in date.map { Calendar.current.startOfDay(for: $0) } }
        XCTAssertEqual(
            lines.map { StatementLine(text: $0.text, date: day($0.date)) },
            expected.map { StatementLine(text: $0.0, date: day($0.1)) },
            file: file, line: line
        )
    }

    // MARK: - Lists

    func testDayHeadingsDateTheChargesBelowThem() {
        assertEqual(charges([
            text("9:41", x: 30, y: 20),
            text("Friday, December 18, 2026", x: 20, y: 100, size: 13),
            text("Netflix.com", x: 60, y: 140), text("Entertainment", x: 60, y: 158, size: 13),
            text("-$15.49", x: 380, y: 140),
            text("Shell Oil 57444", x: 60, y: 200), text("Gas", x: 60, y: 218, size: 13),
            text("-$41.90", x: 380, y: 200),
            text("Monday, December 14, 2026", x: 20, y: 260, size: 13),
            text("Spotify USA", x: 60, y: 300), text("Music", x: 60, y: 318, size: 13),
            text("-$11.99", x: 380, y: 300),
        ]), [
            ("Netflix.com -$15.49", date(2026, 12, 18)),
            ("Shell Oil 57444 -$41.90", date(2026, 12, 18)),
            ("Spotify USA -$11.99", date(2026, 12, 14)),
        ])
    }

    func testDateBelowTheMerchantOrTheAmount() {
        assertEqual(charges([
            text("NETFLIX.COM", x: 20, y: 100), text("Dec 18, 2026", x: 20, y: 118, size: 13),
            text("$15.49", x: 380, y: 109),
            text("iCloud+", x: 20, y: 160), text("Cupertino, CA", x: 20, y: 178, size: 13),
            text("$2.99", x: 380, y: 160), text("3% · 12/08/26", x: 290, y: 178, size: 13),
        ]), [
            ("NETFLIX.COM $15.49", date(2026, 12, 18)),
            ("iCloud+ $2.99", date(2026, 12, 8)),
        ])
    }

    /// The amount is level with the second of three lines, and the heading has
    /// the total of its day.
    func testAmountInTheMiddleOfThreeLines() {
        assertEqual(charges([
            text("Fri, Dec 18, 2026", x: 20, y: 100, size: 13), text("-$27.48", x: 380, y: 100, size: 13),
            text("Netflix.com", x: 60, y: 140), text("Visa ending 4412", x: 60, y: 158, size: 13),
            text("Entertainment", x: 60, y: 175, size: 13), text("-$15.49", x: 380, y: 158),
            text("Spotify USA", x: 60, y: 220), text("Visa ending 4412", x: 60, y: 238, size: 13),
            text("Music", x: 60, y: 255, size: 13), text("-$11.99", x: 380, y: 238),
        ]), [
            ("Netflix.com -$15.49", date(2026, 12, 18)),
            ("Spotify USA -$11.99", date(2026, 12, 18)),
        ])
    }

    func testBalanceBelowTheAmountIsNotACharge() {
        assertEqual(charges([
            // The date is level with neither line.
            text("12/17/26", x: 10, y: 110, size: 13),
            text("TRADER JOE S #203", x: 80, y: 100), text("Groceries", x: 80, y: 120, size: 13),
            text("-52.08", x: 380, y: 100), text("3,020.45", x: 380, y: 120, size: 13),
        ]), [("TRADER JOE S #203 -52.08", date(2026, 12, 17))])
    }

    func testFirstChargeAboveAnyDateHasNone() {
        assertEqual(charges([
            text("Netflix.com", x: 60, y: 20), text("-$15.49", x: 380, y: 20),
            text("Friday, December 18, 2026", x: 20, y: 80, size: 13),
            text("Spotify USA", x: 60, y: 120), text("-$11.99", x: 380, y: 120),
        ]), [
            ("Netflix.com -$15.49", nil),
            ("Spotify USA -$11.99", date(2026, 12, 18)),
        ])
    }

    // MARK: - Tables

    private var table: [PositionedText] {
        [
            text("Date", x: 10, y: 100, size: 12), text("Description", x: 70, y: 100, size: 12),
            text("12/08/26", x: 10, y: 118, size: 12), text("APPLE.COM/BILL 866-712-7753 CA", x: 70, y: 118, size: 12),
            text("2.99", x: 320, y: 118, size: 12), text("3,126.91", x: 390, y: 118, size: 12),
            text("12/13/26", x: 10, y: 136, size: 12), text("HULU 877-8244858 CA", x: 70, y: 136, size: 12),
            text("18.99", x: 320, y: 136, size: 12), text("3,107.92", x: 390, y: 136, size: 12),
        ]
    }

    private var tableCharges: [(String, Date?)] {
        [
            ("12/08/26 APPLE.COM/BILL 866-712-7753 CA 2.99 3,126.91", date(2026, 12, 8)),
            ("12/13/26 HULU 877-8244858 CA 18.99 3,107.92", date(2026, 12, 13)),
        ]
    }

    func testEveryLineOfATableIsACharge() {
        assertEqual(charges(table), tableCharges)
    }

    func testPhotoAtAnAngle() {
        // The right end of a line is further down than the left end of the next.
        for slope in [-0.08, 0.08] {
            // Up to iOS 18, Vision finds many of the texts level.
            for level in [[], table.map(\.text).filter { !$0.hasPrefix("HULU") }] {
                assertEqual(charges(table.map { text in
                    var text = text
                    text.y += slope * text.x
                    text.slope = level.contains(text.text) ? 0 : slope
                    return text
                }), tableCharges)
            }
        }
    }

    func testFewTextsDoNotMakeAnAngle() {
        // Where Vision puts the corners of a short text is a little off.
        var amount = text("$2.99", x: 380, y: 102)
        amount.slope = 0.06
        assertEqual(charges([text("iCloud+", x: 20, y: 100), amount]), [("iCloud+ $2.99", nil)])
    }

    // MARK: - No charges

    func testPictureWithoutChargesHasNone() {
        assertEqual(charges([]), [])
        assertEqual(charges([text("$15.49", x: 380, y: 100)]), [])
        assertEqual(charges([text("Available balance", x: 20, y: 80), text("$182.44", x: 120, y: 100)]), [])
        assertEqual(charges([text("Hello there", x: 20, y: 80), text("12/08/26", x: 20, y: 100)]), [])
    }
}
