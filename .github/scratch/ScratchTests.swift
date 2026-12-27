import XCTest

/// Temporary. `RUNS` is "flags:scenario;flags:scenario;...". One test each,
/// because a killed app ends the test it hung in.
@MainActor
final class ScratchTests: XCTestCase {
    private let app = XCUIApplication()

    private func run(_ index: Int) {
        let runs = (ProcessInfo.processInfo.environment["RUNS"] ?? "none:detail").split(separator: ";").map(String.init)
        guard index < runs.count else { return }
        let parts = runs[index].split(separator: ":").map(String.init)
        print("START \(runs[index])")
        start(parts[0], parts[1])
        print("DONE \(runs[index])")
    }

    private func start(_ flags: String, _ scenario: String) {
        app.launchArguments = (flags.contains("onDisk") ? [] : ["--in-memory"]) + ["--seed-demo", "--scratch", flags + ",@" + scenario]
        app.launch()
        let row = element("Netflix, ")
        XCTAssertTrue(row.waitForExistence(timeout: 60))
        switch scenario {
        case "detail":
            row.tap()
            app.navigationBars.buttons.element(boundBy: 0).tap()
        case "quick":
            // No pause at all, which once opened the detail screen instead.
            row.swipeLeft()
            app.buttons["Trash"].firstMatch.tap()
        default:
            if scenario == "walk" {
                row.tap()
                app.navigationBars.buttons.element(boundBy: 0).tap()
                XCTAssertTrue(row.waitForExistence(timeout: 10))
            } else {
                Thread.sleep(forTimeInterval: 2)
            }
            row.swipeLeft()
            app.buttons["Trash"].firstMatch.tap()
            element("Trash, 1 item").tap()
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func test00() { run(0) }
    func test01() { run(1) }
    func test02() { run(2) }
    func test03() { run(3) }
    func test04() { run(4) }
    func test05() { run(5) }
    func test06() { run(6) }
    func test07() { run(7) }
    func test08() { run(8) }
    func test09() { run(9) }
    func test10() { run(10) }
    func test11() { run(11) }
    func test12() { run(12) }
    func test13() { run(13) }
    func test14() { run(14) }
    func test15() { run(15) }
    func test16() { run(16) }
    func test17() { run(17) }
    func test18() { run(18) }
    func test19() { run(19) }
    func test20() { run(20) }
    func test21() { run(21) }
    func test22() { run(22) }
    func test23() { run(23) }
    func test24() { run(24) }
    func test25() { run(25) }
    func test26() { run(26) }
    func test27() { run(27) }
    func test28() { run(28) }
    func test29() { run(29) }
    func test30() { run(30) }
    func test31() { run(31) }
    func test32() { run(32) }
    func test33() { run(33) }
    func test34() { run(34) }
    func test35() { run(35) }
    func test36() { run(36) }
    func test37() { run(37) }
    func test38() { run(38) }
    func test39() { run(39) }
}
