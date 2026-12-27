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
            // What Vision says about it is off by up to half, and up to iOS 18 it
            // finds many of the texts level.
            for said in [{ _ in 1 }, { $0 % 8 < 4 ? 0.7 : 1.5 }, { $0 == 7 ? 0.7 : 0 }] as [(Int) -> CGFloat] {
                assertEqual(charges(table.enumerated().map { index, text in
                    var text = text
                    text.y += slope * text.x
                    text.slope = slope * said(index)
                    return text
                }), tableCharges)
            }
        }
    }

    /// Where Vision finds small print on iOS 17.2 in a photo that is half a
    /// degree off. It calls all of these texts level.
    func testSmallPrintGoesToTheNearestMerchant() {
        assertEqual(charges([
            PositionedText(text: "UBER *TRIP HELP.UBER.COM", x: 0.254, y: 0.356, width: 0.158, height: 0.029),
            PositionedText(text: "23.40", x: 0.780, y: 0.367, width: 0.035, height: 0.033),
            PositionedText(text: "3,842.68", x: 0.904, y: 0.369, width: 0.054, height: 0.038),
            PositionedText(text: "HULU 877-8244858 CA", x: 0.241, y: 0.388, width: 0.131, height: 0.025),
            PositionedText(text: "18.99", x: 0.780, y: 0.400, width: 0.035, height: 0.033),
            PositionedText(text: "4,805.85", x: 0.904, y: 0.402, width: 0.054, height: 0.038),
            PositionedText(text: "SPOTIFY USA 877-7781161 NY", x: 0.258, y: 0.419, width: 0.167, height: 0.029),
            PositionedText(text: "11.99", x: 0.781, y: 0.431, width: 0.033, height: 0.029),
            PositionedText(text: "3,768.02", x: 0.904, y: 0.431, width: 0.054, height: 0.038),
        ]), [
            ("UBER *TRIP HELP.UBER.COM 23.40 3,842.68", nil),
            ("HULU 877-8244858 CA 18.99 4,805.85", nil),
            ("SPOTIFY USA 877-7781161 NY 11.99 3,768.02", nil),
        ])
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
