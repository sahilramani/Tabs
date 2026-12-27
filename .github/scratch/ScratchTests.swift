import XCTest

@MainActor
final class ScratchTests: XCTestCase {
    func testVariants() {
        let app = XCUIApplication()
        let variants = ProcessInfo.processInfo.environment["VARIANTS"] ?? "original"
        for variant in variants.split(separator: ",") {
            app.launchArguments = ["--in-memory", "--seed-demo", "--trash-variant", String(variant)]
            app.launch()
            let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Netflix, '")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 60))
            row.swipeLeft()
            app.buttons["Trash"].firstMatch.tap()
            let trash = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Trash, 1 item'")).firstMatch
            XCTAssertTrue(trash.waitForExistence(timeout: 10))
            let start = Date.now
            trash.tap()
            // A hung app makes the tap wait a minute for it to settle.
            let seconds = Int(Date.now.timeIntervalSince(start))
            print("RESULT \(variant): \(seconds > 30 ? "HANGS" : "opens") (\(seconds) s)")
            app.terminate()
        }
    }
}
