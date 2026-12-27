import XCTest

/// Temporary: "25" typed as a price ended up as $2.00 twice, each time right after Tabs started. Does that take a robot?
@MainActor
final class TypingTests: XCTestCase {
    private let app = XCUIApplication()

    func testTyping() {
        continueAfterFailure = true
        let ways: [(String, (XCUIElement) -> Void)] = [
            ("at once", { $0.typeText("25") }),
            ("a second later", { Thread.sleep(forTimeInterval: 1); $0.typeText("25") }),
            ("key by key", { _ in for key in ["2", "5"] { self.app.keys[key].firstMatch.tap() } }),
        ]
        var wrong = [[String]](repeating: [], count: ways.count)
        let times = 12
        for _ in 1...times {
            for (index, way) in ways.enumerated() {
                app.launchArguments = ["--in-memory"]
                app.launch()
                app.buttons.matching(NSPredicate(format: "label ==[c] 'Add subscriptions'")).firstMatch.tap()
                Thread.sleep(forTimeInterval: 1)
                app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add manually'")).firstMatch.tap()
                let fields = app.descendants(matching: .any).matching(NSPredicate(
                    format: "elementType == %d OR elementType == %d",
                    XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue
                ))
                let name = fields.element(boundBy: 0), price = fields.element(boundBy: 1)
                XCTAssertTrue(name.waitForExistence(timeout: 20))
                name.tap()
                name.typeText("Gym")
                price.tap()
                way.1(price)
                let atOnce = value(of: price)
                Thread.sleep(forTimeInterval: 1)
                let later = value(of: price)
                if atOnce != "25" || later != "25" {
                    let hasCursor = price.value(forKey: "hasKeyboardFocus") as? Bool ?? false
                    wrong[index].append("\(atOnce), then \(later), name \(value(of: name)), cursor \(hasCursor)")
                }
            }
        }
        for (index, way) in ways.enumerated() {
            print("TYPING 25 \(way.0): \(wrong[index].count) of \(times) wrong \(wrong[index])")
        }
    }

    private func value(of field: XCUIElement) -> String { field.value as? String ?? "?" }
}
