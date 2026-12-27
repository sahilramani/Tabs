import XCTest

/// Temporary: "25" typed as a price ended up as $2.00 now and then, right after Tabs started. The field Tabs had until now, and the new one, in turns.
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
        var wrong: [String: [String]] = [:]
        let times = 15
        for number in 1...times {
            for (label, type) in ways {
                for version in ["old", "new"] {
                    app.launchArguments = ["--in-memory", "--\(version)"]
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
                    type(price)
                    Thread.sleep(forTimeInterval: 0.5)
                    let typed = value(of: price)
                    if typed != "25" {
                        print("TYPING \(Date.now.formatted(.iso8601.time(includingFractionalSeconds: false))) \(version) \(label) \(number): \(typed)")
                        wrong["\(version), \(label)", default: []].append(typed)
                    }
                    // Editing ends, and it is a price.
                    name.tap()
                    let shown = value(of: price)
                    if typed == "25", shown != "$25.00" { wrong["\(version), shown", default: []].append(shown) }
                }
            }
        }
        for version in ["old", "new"] {
            for (label, _) in ways + [("shown", { _ in })] {
                let all = wrong["\(version), \(label)"] ?? []
                print("TYPING RESULT \(version), \(label): \(all.count) of \(times) wrong \(all)")
            }
        }
    }

    private func value(of field: XCUIElement) -> String { field.value as? String ?? "?" }
}
