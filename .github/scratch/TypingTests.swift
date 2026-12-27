import XCTest

/// Temporary: once, "25" typed as a price ended up as $2.00. How often, and is it the app or the typing?
@MainActor
final class TypingTests: XCTestCase {
    private let app = XCUIApplication()

    func testTyping() {
        continueAfterFailure = true
        app.launchArguments = ["--in-memory"]
        app.launch()
        app.buttons["Add subscriptions"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add manually'")).firstMatch.tap()
        let fields = app.descendants(matching: .any).matching(NSPredicate(
            format: "elementType == %d OR elementType == %d",
            XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue
        ))
        let name = fields.element(boundBy: 0), price = fields.element(boundBy: 1)
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        name.tap()
        name.typeText("Gym")
        let add = app.buttons["Add"].firstMatch
        let empty = value(of: price)

        let ways: [(String, Int, String, (String) -> Void)] = [
            ("right after the tap", 25, "25", { price.typeText($0) }),
            ("right after the tap", 10, "1234.56", { price.typeText($0) }),
            ("a second after the tap", 25, "25", { Thread.sleep(forTimeInterval: 1); price.typeText($0) }),
            ("a second after the tap", 10, "1234.56", { Thread.sleep(forTimeInterval: 1); price.typeText($0) }),
            ("key by key", 10, "25", { text in for key in text { self.app.keys[String(key)].firstMatch.tap() } }),
            ("key by key", 4, "1234.56", { text in for key in text { self.app.keys[String(key)].firstMatch.tap() } }),
        ]
        for (way, times, text, type) in ways {
            var wrong: [String] = []
            for _ in 1...times {
                // Back to the letters first, as in the test that failed.
                name.tap()
                price.tap()
                type(text)
                let atOnce = value(of: price)
                Thread.sleep(forTimeInterval: 1)
                let later = value(of: price)
                if atOnce != text || later != text || !add.isEnabled {
                    wrong.append("\(atOnce) then \(later)\(add.isEnabled ? "" : ", Add off")")
                }
                for _ in 1...5 where value(of: price) != empty {
                    price.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
                }
            }
            print("TYPING \(text) \(way): \(wrong.count) of \(times) wrong \(wrong)")
        }
    }

    private func value(of field: XCUIElement) -> String { field.value as? String ?? "?" }
}
