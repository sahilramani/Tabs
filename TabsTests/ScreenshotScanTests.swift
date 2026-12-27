//
//  ScreenshotScanTests.swift
//  TabsTests
//
//  Reads pictures of made-up bank screens with Vision, the way an import does.
//  They are in Screens, and no person or account in them exists.
//

import UIKit
import XCTest
@testable import Tabs

@MainActor
final class ScreenshotScanTests: XCTestCase {

    private let scanner = LocalStatementScannerService()
    private var progress: [String] = []

    private func picture(_ name: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: nil), name))
    }

    /// "12/18 netflix 15.49" for each charge in a picture, from the top.
    /// Without the year, because most of the pictures don't show one.
    private func charges(in name: String) async throws -> [String] {
        try await charges(in: picture(name))
    }

    private func charges(in image: Data) async throws -> [String] {
        try await scanner.charges(in: image).compactMap { line in
            // A credit isn't a charge.
            guard let amount = RecurringChargeDetector.chargeAmount(in: line.text, min: 0, max: 10_000) else { return nil }
            let merchant = RecurringChargeDetector().merchantName(in: line.text) ?? "nobody"
            return "\(line.date.map(day) ?? "undated") \(RecurringChargeDetector.key(for: merchant)) \(amount)"
        }
    }

    private func day(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(parts.month!)/\(parts.day!)"
    }

    // MARK: - One picture

    func testDaysAsHeadings() async throws {
        let charges = try await charges(in: "days.png")
        XCTAssertEqual(charges, [
            "12/18 wholefoodsmarket 84.17", "12/18 netflix 15.49", "12/16 shelloil 41.9", "12/14 spotify 11.99",
            "12/14 bluebottlecoffee 6.75", "12/12 apple 2.99", "12/12 gym 24.99",
        ])
    }

    func testTodayYesterdayAndTheTotalOfADay() async throws {
        let charges = try await charges(in: "today.png")
        let today = day(.now), yesterday = day(try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: .now)))
        XCTAssertEqual(charges, [
            "\(today) netflix 15.49", "\(today) lyftride 18.2", "\(yesterday) traderjoes 52.08",
            "12/18 spotify 11.99", "12/18 wholefoodsmarket 75.99",
        ])
    }

    func testDateBelowTheAmount() async throws {
        let charges = try await charges(in: "card.png")
        XCTAssertEqual(charges, [
            "12/18 netflix 15.49", "12/17 traderjoes 52.08", "12/14 spotify 11.99", "12/13 hulu 18.99",
            "12/11 ubertrip 23.4", "12/8 icloud 2.99", "12/5 adobe 59.99", "12/3 walgreens 14.22",
            "12/2 youtubepremium 13.99",
        ])
    }

    func testBalanceBelowTheAmount() async throws {
        let charges = try await charges(in: "balance.png")
        XCTAssertEqual(charges, [
            "12/18 netflix 15.49", "12/17 traderjoe 52.08", "12/14 spotify 11.99", "12/13 hulu 18.99",
            "12/11 ubertrip 23.4", "12/8 apple 2.99",
        ])
    }

    /// Taken at an angle, and with a balance beside each amount.
    func testPhotoOfATable() async throws {
        let charges = try await charges(in: "table-photo.jpg")
        XCTAssertEqual(charges, [
            "12/2 youtubepremium 13.99", "12/3 walgreensoakland 14.22", "12/5 adobe 59.99", "12/8 apple 2.99",
            "12/11 ubertriphelpuber 23.4", "12/13 hulu 18.99", "12/14 spotify 11.99", "12/17 traderjoe 52.08",
            "12/18 netflix 15.49",
        ])
    }

    // MARK: - Sizes and fonts

    /// Draws a list of charges in light and dark, and checks that all of them
    /// are found.
    private func assertReadable(
        _ name: String, _ amounts: [String], font: String? = nil, sizes: [CGFloat] = [15, 16, 17]
    ) async throws {
        for size in sizes {
            for (ink, paper) in [(UIColor.black, UIColor.white), (.white, .black)] {
                let frame = CGRect(x: 0, y: 0, width: 402, height: 60 * CGFloat(amounts.count) + 240)
                let font = font.flatMap { UIFont(name: $0, size: size) } ?? .systemFont(ofSize: size, weight: .medium)
                let picture = UIGraphicsImageRenderer(bounds: frame).pngData { context in
                    paper.setFill()
                    context.fill(frame)
                    for (row, amount) in amounts.enumerated() {
                        for (text, x) in [(name, 24), ("$\(amount)", 320)] as [(String, CGFloat)] {
                            (text as NSString).draw(
                                at: CGPoint(x: x, y: 60 * CGFloat(row) + 140),
                                withAttributes: [.font: font, .foregroundColor: ink]
                            )
                        }
                    }
                }
                let charges = try await charges(in: picture)
                let key = RecurringChargeDetector.key(for: name)
                XCTAssertEqual(
                    charges, amounts.map { "undated \(key) \($0)" }, "\(font.fontName) at \(size) pt, \(paper == .black ? "dark" : "light")"
                )
            }
        }
    }

    /// Cut out of a screenshot, for example. Where Vision puts the corners of
    /// two short texts makes them look tilted at some sizes.
    func testPictureOfOneCharge() async throws {
        try await assertReadable("iCloud+", ["2.99"])
    }

    /// Vision takes some of these for upside down when it reads the picture as
    /// a whole.
    func testNamesAndAmountsAreReadTheRightWayUp() async throws {
        for font in [nil, "HelveticaNeue-Medium", "ArialMT"] {
            let amounts = ["18.88", "6.36", "14.99", "19.99", "7.77", "3.14", "8.08", "9.99"]
            try await assertReadable("Netflix", amounts, font: font, sizes: [15, 17])
        }
    }

    /// iOS can save all of a page that scrolls as one picture.
    func testLongPicture() async throws {
        try await assertReadable("Spotify", (1...40).map { "\($0).49" }, sizes: [16])
    }

    /// The camera stores a photo sideways, with a note on how it was held.
    func testPhotoStoredSideways() async throws {
        let screen = try XCTUnwrap(UIImage(data: picture("card.png")))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: screen.size.height, height: screen.size.width)
        let sideways = UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.translateBy(x: 0, y: size.height)
            context.cgContext.rotate(by: -.pi / 2)
            screen.draw(at: .zero)
        }
        let photo = UIImage(cgImage: try XCTUnwrap(sideways.cgImage), scale: 1, orientation: .right)
        let found = try await charges(in: try XCTUnwrap(photo.jpegData(compressionQuality: 0.9)))
        let expected = try await charges(in: "card.png")
        XCTAssertEqual(found, expected)
    }

    // MARK: - A whole import

    func testSeveralScreenshotsAreReadTogether() async throws {
        let batch = try await scanner.scanImages(
            ["card.png", "broken", "search.png"],
            onProgress: { self.progress.append("\($0) of \($1)") },
            load: { try $0 == "broken" ? Data("Not a picture".utf8) : self.picture($0) }
        )
        XCTAssertEqual(progress, ["0 of 3", "1 of 3", "2 of 3"])
        XCTAssertEqual(batch.statementCount, 2)

        // The charge of December is in both.
        let netflix = try XCTUnwrap(batch.drafts.first { $0.name == "Netflix" })
        XCTAssertEqual(netflix.transactions.compactMap(\.date).map(day), ["12/18", "11/18", "10/18", "9/18", "8/18", "7/18"])
        XCTAssertEqual(netflix.price, Decimal(string: "15.49")!)
        XCTAssertEqual(netflix.billingCycle, .monthly)
        XCTAssertTrue(netflix.isSelected)

        // Only seen once, so its cycle is a guess.
        let hulu = try XCTUnwrap(batch.drafts.first { $0.name == "Hulu" })
        XCTAssertTrue(hulu.cycleUnknown)
        XCTAssertFalse(hulu.isSelected)

        // Shops don't come back every month.
        XCTAssertFalse(batch.drafts.contains { $0.name.hasPrefix("Trader") })
    }

    func testPicturesWithNothingToRead() async throws {
        let blank = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 300)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
        }
        for (picture, expected) in [(Data("Not a picture".utf8), StatementScanError.invalidImage), (blank, .noTextFound)] {
            do {
                _ = try await scanner.scanImages([picture]) { $0 }
                XCTFail("The scan found something")
            } catch {
                XCTAssertEqual(error as? StatementScanError, expected)
            }
        }
    }

    func testCancellingStopsTheScan() async throws {
        let scan = Task {
            try await scanner.scanImages(Array(repeating: "card.png", count: 50)) { try self.picture($0) }
        }
        try await Task.sleep(for: .milliseconds(100))
        scan.cancel()
        do {
            _ = try await scan.value
            XCTFail("The scan went on")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }

    func testSampleStatements() async throws {
        let batch = try await scanner.scanPDFs(at: SampleStatements.urls)
        XCTAssertEqual(batch.statementCount, 4)
        XCTAssertEqual(batch.drafts.count, 10, "\(batch.drafts.map(\.name))")
        XCTAssertEqual(batch.drafts.first { $0.name == "Netflix" }?.transactionCount, 4)
    }
}
