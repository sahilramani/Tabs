import XCTest

/// Temporary. `RUNS` is "flags:scenario;flags:scenario;...", one launch each.
@MainActor
final class ScratchTests: XCTestCase {
    private let app = XCUIApplication()
    private var run = ""

    func testRuns() {
        continueAfterFailure = true
        for run in (ProcessInfo.processInfo.environment["RUNS"] ?? "none:detail").split(separator: ";") {
            let parts = run.split(separator: ":").map(String.init)
            self.run = String(run)
            start(parts[0], parts[1])
            app.terminate()
        }
    }

    private func start(_ flags: String, _ scenario: String) {
        app.launchArguments = (flags.contains("onDisk") ? [] : ["--in-memory"]) + ["--seed-demo", "--scratch", flags]
        app.launch()
        let row = element("Netflix, ")
        guard step("launch", { _ = row.waitForExistence(timeout: 60) }) else { return }
        if scenario == "detail" || scenario == "walk" {
            guard step("open detail", { row.tap() }) else { return }
            guard step("back", { app.navigationBars.buttons.element(boundBy: 0).tap() }) else { return }
            _ = row.waitForExistence(timeout: 10)
        }
        guard scenario != "detail" else { return }
        guard step("swipe", { row.swipeLeft() }) else { return }
        guard step("move to trash", { app.buttons["Trash"].firstMatch.tap() }) else { return }
        guard step("open trash", { element("Trash, 1 item").tap() }) else { return }
        _ = step("back", { app.navigationBars.buttons.element(boundBy: 0).tap() })
    }

    /// The watchdog kills the app when it hangs, so a hang ends here as well.
    private func step(_ name: String, _ action: () -> Void) -> Bool {
        let start = Date.now
        action()
        let isAlive = app.state == .runningForeground
        let bars = isAlive ? app.navigationBars.allElementsBoundByIndex.map(\.identifier).joined(separator: ",") : ""
        print("RESULT \(run) \(name): \(isAlive ? "ok" : "HANGS") (\(Int(Date.now.timeIntervalSince(start))) s) [\(bars)]")
        return isAlive
    }

    private func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
}
