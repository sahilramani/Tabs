//
//  ScreenTests.swift
//  TabsUITests
//
//  Walks through every screen at several text sizes, in light and dark, and
//  attaches a screenshot of each page to look over. Each walk goes through the
//  real flow: it imports the bundled statements and reviews what they contain.
//
//  Not part of the Tabs scheme, because a walk takes minutes. Run it with
//  `make screens`, or on every supported iOS version with the "iOS versions"
//  workflow.
//

import XCTest

@MainActor
final class ScreenTests: XCTestCase {

    private enum TextSize: String {
        case standard = "UICTContentSizeCategoryL"
        /// The largest size before the accessibility range, where rows still
        /// sit side by side and are at their tightest.
        case xxxLarge = "UICTContentSizeCategoryXXXL"
        case accessibility = "UICTContentSizeCategoryAccessibilityL"
        case largest = "UICTContentSizeCategoryAccessibilityXXXL"

        /// Enough pages to reach the end of the longest screen.
        var pages: Int {
            switch self {
            case .standard: return 2
            case .xxxLarge: return 3
            case .accessibility: return 5
            case .largest: return 8
            }
        }

        var isAccessibilitySize: Bool { self == .accessibility || self == .largest }
    }

    private var app = XCUIApplication()
    /// Names the current walk in attachments and failures.
    private var walk = ""
    private var maxPages = 1
    /// Layout faults found on the way, reported together at the end.
    private var faults: [String] = []
    private var display = XCUIScreen.main
    private var posture = ""

    override func setUp() async throws {
        continueAfterFailure = false
    }

    // MARK: - Every screen

    func testStandardLight() { walkEveryScreen(.standard, .light) }
    func testStandardDark() { walkEveryScreen(.standard, .dark) }
    func testXXXLarge() { walkEveryScreen(.xxxLarge, .dark) }
    func testAccessibilitySize() { walkEveryScreen(.accessibility, .light) }
    func testLargestSize() { walkEveryScreen(.largest, .dark) }

    #if compiler(>=6.4)
    /// On iPhone Duo's inner display. Some simulators refuse to move the hinge
    /// (iOS 27.1's does), so there, unfold it by hand first.
    func testUnfolded() throws {
        guard let hinge = XCUIDevice.shared.hinge else { throw XCTSkip("Only iPhone Duo unfolds") }
        setAngle(.pi, of: hinge)
        defer { setAngle(0, of: hinge) }
        launch(.standard)
        try XCTSkipUnless(textAndControls().width > 600, "iPhone Duo is folded, and its hinge won't move")

        // Both displays are listed, and the one that is off captures black.
        display = XCUIScreen.screens.max { area(of: $0) < area(of: $1) } ?? .main
        posture = "unfolded-"
        walkEveryScreen(.standard, .light)
        walkEveryScreen(.largest, .dark)
    }

    private func setAngle(_ angle: CGFloat, of hinge: XCUIHinge) {
        continueAfterFailure = true
        XCTExpectFailure("This simulator can't move its hinge", strict: false) { hinge.angle = angle }
        continueAfterFailure = false
    }

    private func area(of screen: XCUIScreen) -> CGFloat {
        let size = screen.screenshot().image.size
        return size.width * size.height
    }
    #endif

    private func walkEveryScreen(_ size: TextSize, _ appearance: XCUIDevice.Appearance) {
        XCUIDevice.shared.appearance = appearance
        walk = "\(posture)\(size)-\(appearance == .dark ? "dark" : "light")"
        maxPages = size.pages

        launch(size)
        capture("empty")

        launch(size, "--seed-demo")
        capture("home")
        scrollUp(to: row("Netflix")).tap()
        capture("detail")
        scrollUp(to: element("Matched charges")).tap()
        capture("charges")
        goBack()
        goBack()

        swipe("Netflix", for: "Trash")
        element("Trash, 1 item").tap()
        capture("trash")
        goBack()

        app.buttons["Settings and about"].tap()
        capture("about")
        let lineHeight = scrollUp(to: app.staticTexts["Version"]).frame.height
        XCTAssertEqual(lineHeight > 30, size.isAccessibilitySize, "The simulator ignored the text size for \(walk)")
        app.buttons["Done"].firstMatch.tap()

        app.buttons["Add subscriptions"].tap()
        capture("import")
        scrollUp(to: element("Add manually")).tap()
        capture("add")
        app.buttons["Cancel"].firstMatch.tap()

        app.buttons["Add subscriptions"].tap()
        scrollDown(to: element("Try sample statements")).tap()
        capture("samples")
        importSamples()
        capture("review")
        scrollUp(to: app.buttons["View detected charges"].firstMatch).tap()
        capture("evidence")
        app.buttons["Cancel"].firstMatch.tap()

        launch(size, "--seed-demo", "--seed-reminders-off")
        capture("reminders-off", pages: 1)

        launch(size, "--seed-demo", "--seed-scanning")
        capture("scanning", pages: 1)
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.isHittable, "A scan can't be cancelled at \(walk)")

        XCTAssertEqual(faults, [])
    }

    /// Each size makes the empty message a different height, and at some of
    /// them it only just outgrows the screen. Scrolling there once hung Tabs.
    func testEmptyHomeScrollsAtLargeSizes() {
        let sizes = ["XXL", "XXXL"] + ["M", "L", "XL", "XXL", "XXXL"].map { "Accessibility\($0)" }
        for size in sizes {
            walk = size
            launch(category: "UICTContentSizeCategory\(size)")
            app.swipeUp()
            app.swipeDown()
            XCTAssertTrue(app.buttons["Settings and about"].isHittable, "The empty home screen is stuck at \(size)")
        }
    }

    // MARK: - Main flow

    func testImportEditAndSave() {
        walk = "saved"
        launch(.standard)
        app.buttons["Add subscriptions"].firstMatch.tap()
        element("Try sample statements").tap()
        importSamples()

        // Return ends editing. It must not split the name or change it. The
        // first name on screen, whatever the statements called it: a field
        // that wraps can be a text view, and the price fields are labeled.
        let name = app.descendants(matching: .any).matching(NSPredicate(
            format: "(elementType == %d OR elementType == %d) AND NOT (label BEGINSWITH 'Price')",
            XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue
        )).firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "No name field in the review")
        let before = name.value as? String
        name.tap()
        name.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Return left the keyboard up")
        XCTAssertEqual(name.value as? String, before, "Return changed the name")

        let save = app.buttons.matching(NSPredicate(format: "label MATCHES 'Save [0-9]+ subscriptions'")).firstMatch
        let count = save.label.filter(\.isNumber)
        save.tap()
        // The system asks once per install.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(
            element("across \(count) active subscriptions").waitForExistence(timeout: 10),
            "Home doesn't show the \(count) saved subscriptions"
        )
        capture("home", pages: 2)
    }

    /// Cancelling, deleting, restoring the last item and emptying the trash
    /// each lead back to the list, without a tap on the back button.
    func testScreensCloseWhenDone() {
        walk = "closing"
        launch(.standard, "--seed-demo")
        let home = app.navigationBars["Tabs"]

        row("Spotify").tap()
        scrollDown(to: app.buttons["Cancel Subscription"]).tap()
        XCTAssertTrue(home.waitForExistence(timeout: 10), "Cancelling didn't lead back")

        scrollDown(to: element("Spotify, Cancelled")).tap()
        scrollDown(to: app.buttons["Delete Subscription"]).tap()
        XCTAssertTrue(element("Delete Subscription?").waitForExistence(timeout: 10), "Deleting didn't ask first")
        // The button behind the question has the same name.
        app.buttons.matching(identifier: "Delete Subscription").allElementsBoundByIndex.last(where: \.isHittable)?.tap()
        XCTAssertTrue(home.waitForExistence(timeout: 10), "Deleting didn't lead back")

        element("Trash, 1 item").tap()
        swipe("Spotify", for: "Restore")
        XCTAssertTrue(home.waitForExistence(timeout: 10), "Restoring the last item didn't lead back")
        XCTAssertFalse(element("Trash, ").exists, "The empty trash is still offered")

        swipe("Netflix", for: "Trash")
        element("Trash, 1 item").tap()
        app.buttons["Empty"].tap()
        let confirm = app.buttons["Delete 1 Permanently"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "Emptying the trash didn't ask first")
        confirm.tap()
        XCTAssertTrue(home.waitForExistence(timeout: 10), "Emptying the trash didn't lead back")
        XCTAssertFalse(row("Netflix").exists, "Netflix is still listed")
    }

    /// The only test on the real store: what was there stays there.
    func testListSurvivesARelaunch() {
        app.launchArguments = ["--seed-demo"]
        app.launch()
        XCTAssertTrue(row("Spotify").waitForExistence(timeout: 60))
        XCUIDevice.shared.press(.home)
        app.terminate()

        app.launchArguments = []
        app.launch()
        XCTAssertTrue(row("Spotify").waitForExistence(timeout: 60), "The list is gone after a relaunch")
    }

    // MARK: - Helpers

    /// Starts from an empty in-memory store, so walks can't affect each other.
    private func launch(_ size: TextSize, _ arguments: String...) {
        launch(category: size.rawValue, arguments)
    }

    private func launch(category: String, _ arguments: [String] = []) {
        app.launchArguments = ["--in-memory", "-UIPreferredContentSizeCategoryName", category] + arguments
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 60), "Tabs didn't launch at \(walk)")
    }

    /// The first element whose label contains `text`. Rows read as one label.
    private func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func row(_ name: String) -> XCUIElement { element("\(name), ") }

    /// From the sample statements sheet to the review of what they contain.
    /// iOS 18 ignores a tap on a sheet that is still sliding in, so this taps
    /// again if nothing happened, as a person would.
    private func importSamples() {
        let start = app.buttons["Import all 4 statements"]
        let review = app.navigationBars["Review"]
        start.tap()
        if !review.waitForExistence(timeout: 10), start.exists {
            print("\(walk): the first tap on Import did nothing")
            start.tap()
        }
        XCTAssertTrue(
            review.waitForExistence(timeout: 60),
            "The sample import never finished. On screen: \(app.debugDescription)"
        )
    }

    /// Swipes a row and taps one of its actions. The swipe is easy to miss when
    /// a row fills the screen.
    private func swipe(_ name: String, for action: String) {
        let button = app.buttons[action].firstMatch
        for _ in 1...3 where !button.exists {
            let target = scrollUp(to: row(name))
            drag(towardMiddle: target)
            target.swipeLeft()
            if !button.waitForExistence(timeout: 2) {
                print("\(walk): a swipe on \(name) at \(target.frame) showed no actions")
            }
        }
        button.tap()
    }

    private func goBack() {
        let back = app.buttons["BackButton"].firstMatch
        (back.exists ? back : app.navigationBars.buttons.element(boundBy: 0)).tap()
    }

    /// Screens are left at the end after `capture`, so most targets are above.
    @discardableResult
    private func scrollUp(to element: XCUIElement) -> XCUIElement {
        scroll(to: element, isAbove: true)
    }

    @discardableResult
    private func scrollDown(to element: XCUIElement) -> XCUIElement {
        scroll(to: element, isAbove: false)
    }

    /// Swipes to one end, then drags back the other way, because at the largest
    /// sizes a screen can be longer than its capture. A list only has the rows
    /// near the screen, and a swipe's momentum can carry a tall one right past,
    /// so once the element turns up it is dragged into view.
    private func scroll(to element: XCUIElement, isAbove: Bool) -> XCUIElement {
        _ = element.waitForExistence(timeout: 5)
        for step in 1...60 {
            if element.exists {
                if element.isHittable { return element }
                drag(towardMiddle: element)
            } else if step <= 12 {
                isAbove ? app.swipeDown() : app.swipeUp()
            } else {
                drag(by: isAbove ? 0.3 : -0.3)
            }
        }
        XCTFail("\(element) can't be reached at \(walk). On screen: \(app.debugDescription)")
        return element
    }

    private func drag(towardMiddle element: XCUIElement) {
        let screen = app.windows.firstMatch.frame
        drag(by: (element.frame.midY - screen.midY) / screen.height)
    }

    /// Moves the content up by a part of the screen's height, a third at most,
    /// and holds still at the end so that nothing coasts on.
    private func drag(by part: CGFloat) {
        guard abs(part) > 0.05 else { return }
        // Not the app itself, which reports the size of iPhone Duo's cover
        // display even when unfolded.
        let screen = app.windows.firstMatch
        let start = screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        let end = screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6 - min(max(part, -0.3), 0.3)))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.1)
    }

    /// Attaches the screen page by page, stopping once a swipe moves nothing.
    /// Text and controls must stay inside the screen's width.
    private func capture(_ screen: String, pages: Int? = nil) {
        var previous: [String] = []
        for page in 1...(pages ?? maxPages) {
            if page > 1 { app.swipeUp() }
            // Let the push, sheet or scroll animation finish.
            Thread.sleep(forTimeInterval: 1)
            let shot = display.screenshot()
            let (items, width) = textAndControls()
            // Not the pixels: the fading scroll indicator changes those.
            let layout = items.map { "\($0.label) \($0.frame)" }
            if page > 1, layout == previous { break }
            previous = layout

            let attachment = XCTAttachment(screenshot: shot, quality: .medium)
            attachment.name = "\(walk)-\(screen)-\(page)"
            attachment.lifetime = .keepAlways
            add(attachment)
            faults += items
                .filter { $0.frame.minX < -1 || $0.frame.maxX > width + 1 }
                .map { "\(walk) \(screen): \"\($0.label)\" runs off the side" }
            reportClippedText(on: screen)
        }
    }

    /// What there is to read or tap, and the width it has to fit in.
    private func textAndControls() -> (items: [XCUIElementSnapshot], width: CGFloat) {
        func collect(_ element: XCUIElementSnapshot) -> [XCUIElementSnapshot] {
            let isWanted = [.staticText, .button, .textField, .textView].contains(element.elementType)
                && !element.frame.isEmpty
            return (isWanted ? [element] : []) + element.children.flatMap(collect)
        }
        guard let root = try? app.snapshot() else {
            faults.append("\(walk): the screen couldn't be read")
            return ([], 0)
        }
        // From the windows, because the app itself reports the size of iPhone
        // Duo's cover display even when unfolded.
        return (collect(root), root.children.map(\.frame.maxX).max() ?? root.frame.maxX)
    }

    /// Printed for a person to judge, because the audit also lists text that
    /// has only scrolled partly out of view.
    private func reportClippedText(on screen: String) {
        try? app.performAccessibilityAudit(for: .textClipped) { issue in
            // A text field's own text is its value.
            let text = issue.element.map { $0.label.isEmpty ? "\($0.value ?? "")" : $0.label } ?? ""
            print("AUDIT \(self.walk) \(screen): \(issue.compactDescription) \"\(text)\"")
            return true
        }
    }
}
