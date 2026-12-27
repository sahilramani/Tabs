import XCTest

/// Temporary. Opens the trash right after a swipe put something in it.
@MainActor
final class ProbeTests: XCTestCase {
    private let app = XCUIApplication()
    private var step = ""

    private func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func say(_ text: String) { print("PROBE \(Date().formatted(date: .omitted, time: .standard)) \(step): \(text)") }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot(), quality: .medium)
        attachment.name = "\(step)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func timed(_ name: String, _ action: () -> Void) {
        let start = Date()
        action()
        say("\(name) took \(Int(Date().timeIntervalSince(start))) s")
    }

    private func trash(_ name: String) {
        element("\(name), ").swipeLeft()
        let action = app.buttons["Trash"].firstMatch
        if !action.waitForExistence(timeout: 5) { say("no actions"); return }
        timed("the tap on Trash") { action.tap() }
    }

    private func openAndEmpty() -> Bool {
        timed("the tap on the trash button") { element("Trash, ").tap() }
        Thread.sleep(forTimeInterval: 2)
        shot("open")
        timed("the tap on Empty") { app.buttons["Empty"].tap() }
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete' AND label ENDSWITH 'Permanently'")).firstMatch
        let isAsked = confirm.waitForExistence(timeout: 5)
        shot("asked")
        say("ASKED \(isAsked)")
        if !isAsked {
            app.debugDescription.split(separator: "\n").prefix(90).forEach { say(String($0)) }
            timed("another tap on Empty") { app.buttons["Empty"].tap() }
            say("ASKED after another tap \(confirm.waitForExistence(timeout: 5))")
            shot("again")
        }
        guard confirm.exists else { return false }
        timed("the confirmation") { confirm.tap() }
        Thread.sleep(forTimeInterval: 2)
        shot("done")
        return isAsked
    }

    func testProbe() {
        step = "first"
        app.launchArguments = ["--seed-demo"]
        app.launch()
        XCTAssertTrue(element("Netflix, ").waitForExistence(timeout: 60))
        trash("Netflix")
        guard openAndEmpty() else { return }

        step = "restored"
        trash("Spotify")
        timed("the tap on the trash button") { element("Trash, ").tap() }
        element("Spotify, ").swipeLeft()
        timed("the tap on Restore") { app.buttons["Restore"].firstMatch.tap() }
        Thread.sleep(forTimeInterval: 1)
        shot("back")
        trash("iCloud+")
        guard openAndEmpty() else { return }

        step = "slow"
        trash("Notion")
        Thread.sleep(forTimeInterval: 3)
        _ = openAndEmpty()
    }
}
