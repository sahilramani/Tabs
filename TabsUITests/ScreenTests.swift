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

import UIKit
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
    private var isDark = false
    private var maxPages = 1
    /// Layout faults found on the way, reported together at the end.
    private var faults: [String] = []
    private var display = XCUIScreen.main
    private var posture = ""

    override func setUp() async throws {
        continueAfterFailure = false
    }

    /// Here, so that a walk which stops halfway still reports what it saw.
    override func tearDown() async throws {
        // Stopping at a failure here never returns.
        continueAfterFailure = true
        if let testRun, testRun.totalFailureCount > 0, app.state == .runningForeground {
            let attachment = XCTAttachment(screenshot: display.screenshot(), quality: .medium)
            attachment.name = "\(walk)-failed"
            attachment.lifetime = .keepAlways
            add(attachment)
            print("On screen when \(name) failed: \(app.debugDescription)")
        }
        XCTAssertEqual(faults, [])
    }

    // MARK: - Every screen

    func testStandardLight() { walkEveryScreen(.standard) }
    func testStandardDark() { walkEveryScreen(.standard, isDark: true) }
    func testXXXLarge() { walkEveryScreen(.xxxLarge, isDark: true) }
    func testAccessibilitySize() { walkEveryScreen(.accessibility) }
    func testLargestSize() { walkEveryScreen(.largest, isDark: true) }

    /// On iPhone Duo's inner display. No simulator up to iOS 27.2 lets a test
    /// move its hinge, so unfold it by hand first.
    func testUnfolded() throws {
        launch(.standard)
        try XCTSkipUnless(textAndControls().width > 600, "Only for an unfolded iPhone Duo")

        // Both displays are listed, and the one that is off captures black.
        display = XCUIScreen.screens.max { area(of: $0) < area(of: $1) } ?? .main
        posture = "unfolded-"
        walkEveryScreen(.standard)
        walkEveryScreen(.largest, isDark: true)
    }

    private func area(of screen: XCUIScreen) -> CGFloat {
        let size = screen.screenshot().image.size
        return size.width * size.height
    }

    private func walkEveryScreen(_ size: TextSize, isDark: Bool = false) {
        self.isDark = isDark
        walk = "\(posture)\(size)-\(isDark ? "dark" : "light")"
        maxPages = size.pages

        launch(size)
        capture("empty")

        launch(size, "--seed-demo")
        capture("home")
        scrollUp(to: row("Netflix")).tap()
        capture("detail")
        // On iPhone Duo, it scrolls away with the top of the screen.
        scrollUp(to: app.buttons["Edit"]).tap()
        XCTAssertTrue(fieldWithCursor.waitForExistence(timeout: 10), "Edit doesn't start with the name at \(walk)")
        capture("edit")
        app.buttons["Cancel"].firstMatch.tap()
        openCalendar()
        scrollDown(to: element("Matched charges")).tap()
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
        closeButton.tap()

        addSubscriptions.tap()
        capture("import")
        scrollUp(to: element("Add manually")).tap()
        capture("add")
        app.buttons["Cancel"].firstMatch.tap()

        addSubscriptions.tap()
        scrollDown(to: element("Try sample statements")).tap()
        capture("samples")
        importSamples()
        capture("review")
        scrollUp(to: app.buttons["View detected charges"].firstMatch).tap()
        capture("evidence")
        app.buttons["Cancel"].firstMatch.tap()

        launch(size, "--seed-nothing-found")
        XCTAssertTrue(element("No subscriptions detected").waitForExistence(timeout: 10))
        capture("nothing-found")
        tap(scrollUp(to: app.buttons["Add Manually"]), toShow: app.buttons["Add"])
        XCTAssertTrue(app.buttons["Add"].exists, "Nothing to add by hand at \(walk)")

        launch(size, "--seed-demo", "--seed-reminders-off")
        capture("reminders-off", pages: 1)

        launch(size, "--seed-demo", "--seed-scanning")
        capture("scanning", pages: 1)
        XCTAssertTrue(
            screen.frame.contains(app.buttons["Cancel"].firstMatch.frame),
            "The button that cancels a scan is off the screen at \(walk)"
        )
    }

    /// Each size makes the empty message a different height, and at some of
    /// them it only just outgrows the screen. Scrolling there once hung Tabs.
    func testEmptyHomeScrollsAtLargeSizes() {
        let sizes = ["XXL", "XXXL"] + ["M", "L", "XL", "XXL", "XXXL"].map { "Accessibility\($0)" }
        for size in sizes {
            walk = size
            launch(category: "UICTContentSizeCategory\(size)")
            screen.swipeUp()
            screen.swipeDown()
            XCTAssertTrue(app.buttons["Settings and about"].isHittable, "The empty home screen is stuck at \(size)")
        }
    }

    // MARK: - Main flow

    func testImportAndSave() {
        walk = "saved"
        launch(.standard)
        choose("Try sample statements")
        importSamples()

        let save = app.buttons.matching(NSPredicate(format: "label MATCHES 'Save [0-9]+ subscriptions'")).firstMatch
        let count = save.label.filter(\.isNumber)
        save.tap()
        allowNotifications()
        XCTAssertTrue(
            element("across \(count) active subscriptions").waitForExistence(timeout: 10),
            "Home doesn't show the \(count) saved subscriptions"
        )
        capture("home", pages: 2)

        choose("Try sample statements")
        importSamples()
        XCTAssertTrue(element("Already tracked").waitForExistence(timeout: 5), "Nothing is recognized the second time")
        capture("again", pages: 1)
        save.tap()
        // Not twice as many. The list is still at its end, below the total.
        scrollUp(to: element("across \(count) active subscriptions"))
    }

    /// Several screenshots at once, from the photo library:
    /// `xcrun simctl addmedia booted TabsTests/Screens/{card,days,search}.png`
    func testImportScreenshots() throws {
        walk = "screenshots"
        launch(.standard)
        choose("Scan a screenshot")

        let today = Date.now.formatted(.dateTime.month(.wide).day().locale(Locale(identifier: "en_US")))
        let pictures = app.images.matching(NSPredicate(format: "label CONTAINS %@", today))
        guard pictures.element(boundBy: 2).waitForExistence(timeout: 30) else {
            throw XCTSkip("The three screenshots weren't added to the photo library today")
        }
        // A sheet ignores taps while it slides in. And by position, because on
        // iOS 26.5 the pictures in it are never hittable.
        Thread.sleep(forTimeInterval: 1)
        for index in 0..<3 {
            pictures.element(boundBy: index).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        app.buttons.matching(NSPredicate(format: "label IN {'Add', 'Done'}")).firstMatch.tap()

        // Netflix and Spotify are in more than one of them.
        let save = app.buttons["Save 2 subscriptions"]
        XCTAssertTrue(
            save.waitForExistence(timeout: 60),
            "The review doesn't have two subscriptions selected. On screen: \(app.debugDescription)"
        )
        XCTAssertTrue(element("from 3 screenshots").exists, "Not all three screenshots were read")
        capture("review", pages: 2)
        save.tap()
        allowNotifications()
        XCTAssertTrue(
            element("across 2 active subscriptions").waitForExistence(timeout: 10), "Home doesn't show what was saved"
        )
    }

    /// A subscription typed in by hand ends up on the list.
    ///
    /// The name makes it run after the test above, which answers the question
    /// about notifications. On iOS 17, the library Xcode 26 puts in a tested
    /// app crashes once an alert closes after something was typed.
    func testManualEntry() {
        walk = "manual"
        launch(.standard)
        choose("Add manually")

        let add = app.buttons["Add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "Nowhere to add a subscription by hand")
        XCTAssertFalse(add.isEnabled, "Add works without a name and a price")
        enter("Gym", into: textFields.element(boundBy: 0))
        enter("25", into: textFields.element(boundBy: 1))
        XCTAssertTrue(waitUntil(add, "isEnabled == true"), "Add doesn't work with a name and a price")
        pickRenewal()
        add.tap()
        allowNotifications()
        XCTAssertTrue(
            element("Gym, ", " 15, ", "$25.00").waitForExistence(timeout: 10),
            "The list doesn't show the new subscription"
        )
    }

    /// What is changed on the detail screen shows there and on the list.
    func testMakingChanges() {
        walk = "changes"
        launch(.standard, "--seed-demo")
        row("Netflix").tap()
        for (label, choice) in [("Billing cycle", "Yearly"), ("Reminder", "1 day before")] {
            scrollDown(to: element(label)).tap()
            app.buttons[choice].firstMatch.tap()
            XCTAssertTrue(element(label, choice).waitForExistence(timeout: 5), "\(label) didn't change")
        }
        pickRenewal()

        app.buttons["Edit"].tap()
        replace("Netflix", with: "Cinema")
        scrollUp(to: element("Price, ")).tap()
        replace("15.49", with: "20")

        XCTAssertTrue(element("Price", "$20.00").waitForExistence(timeout: 5), "The price didn't change")
        capture("detail", pages: 1)
        goBack()
        XCTAssertTrue(
            element("Cinema, ", " 15, ", "$20.00", "/yr").waitForExistence(timeout: 10),
            "The list doesn't show the changes"
        )
    }

    /// Return ends editing. It must not split the name or change it.
    ///
    /// Not part of the import, because no alert may close after it.
    func testReturnEndsEditing() {
        walk = "editing"
        launch(.standard, "--seed-review")
        // The first name on screen. The price fields are labeled.
        let name = textFields.matching(NSPredicate(format: "NOT (label BEGINSWITH 'Price')")).firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10), "No name field in the review")
        let before = name.value as? String
        name.tap()
        name.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Return left the keyboard up")
        XCTAssertEqual(name.value as? String, before, "Return changed the name")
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
        capture("delete-question", pages: 1)
        // The button behind the question has the same name.
        app.buttons.matching(identifier: "Delete Subscription").allElementsBoundByIndex.last(where: \.isHittable)?.tap()
        XCTAssertTrue(home.waitForExistence(timeout: 10), "Deleting didn't lead back")

        element("Trash, 1 item").tap()
        swipe("Spotify", for: "Restore")
        XCTAssertTrue(home.waitForExistence(timeout: 10), "Restoring the last item didn't lead back")
        XCTAssertTrue(element("Trash, ").waitForNonExistence(timeout: 5), "The empty trash is still offered")

        swipe("Netflix", for: "Trash")
        element("Trash, 1 item").tap()
        app.buttons["Empty"].tap()
        let confirm = app.buttons["Delete 1 Permanently"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "Emptying the trash didn't ask first")
        capture("empty-question", pages: 1)
        confirm.tap()
        XCTAssertTrue(home.waitForExistence(timeout: 10), "Emptying the trash didn't lead back")
        XCTAssertTrue(row("Netflix").waitForNonExistence(timeout: 5), "Netflix is still listed")
    }

    // MARK: - Touches

    /// Rows beside the add button open, and the list scrolls from there. A bar
    /// around the button once kept those touches to itself on iOS 18 and 26.
    func testRowsBesideTheAddButton() {
        walk = "beside the add button"
        // Smaller rows end above the button on a tall phone.
        launch(.xxxLarge, "--seed-demo")
        let screen = app.windows.firstMatch
        let spot = CGPoint(x: screen.frame.midX, y: addSubscriptions.frame.midY)
        let finger = screen.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: spot.x, dy: spot.y))
        func rowThere() -> XCUIElement? {
            ["Netflix", "Spotify", "iCloud+", "Disney+", "Notion", "Hulu"].map(row)
                .first { $0.exists && $0.frame.insetBy(dx: 0, dy: 4).contains(spot) }
        }
        for _ in 1...4 where rowThere() == nil { drag(by: 0.06) }
        guard let target = rowThere() else { return XCTFail("No row is beside the add button") }

        finger.tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5), "A row beside the add button didn't open")
        goBack()

        let before = target.frame.minY
        let end = finger.withOffset(CGVector(dx: 0, dy: -150))
        finger.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertLessThan(target.frame.minY, before - 20, "The list doesn't scroll from beside the add button")
    }

    /// A finger that pulls a sheet down or scrolls it hasn't picked the button
    /// it landed on. From iOS 18 on it has, unless the button says otherwise.
    func testPullingASheetPicksNothing() {
        continueAfterFailure = true
        walk = "pulling"
        launch(.standard)
        addSubscriptions.tap()
        let option = element("Scan a screenshot")
        pull(option, by: 120)
        XCTAssertTrue(option.isHittable, "Pulling the import sheet down picked an option")
        scrollDown(to: element("Add manually")).tap()
        pull(element("Next renewal"), by: 120)
        XCTAssertFalse(app.datePickers.firstMatch.exists, "Pulling the form down opened its calendar")

        launch(.standard)
        app.buttons["Settings and about"].tap()
        pull(scrollDown(to: element("Developer")), by: 120)
        XCTAssertEqual(app.state, .runningForeground, "Pulling About down opened its link")

        launch(.standard, "--seed-review")
        let circle = app.buttons["Include Netflix"], charges = app.buttons["View detected charges"].firstMatch
        for distance in [120, -120] as [CGFloat] {
            pull(circle, by: distance)
            XCTAssertEqual(circle.value as? String, "selected", "Moving the review by \(distance) deselected Netflix")
            pull(charges, by: distance)
            XCTAssertFalse(element("NETFLIX.COM").exists, "Moving the review by \(distance) showed its charges")
        }
        scrollUp(to: circle).tap()
        XCTAssertTrue(waitUntil(circle, "value == 'not selected'"), "A tap didn't deselect Netflix")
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
        app.launchArguments.append(isDark ? "--dark" : "--light")
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 60), "Tabs didn't launch at \(walk)")
    }

    /// The first element whose label contains all of `texts`. Rows read as one
    /// label.
    private func element(_ texts: String...) -> XCUIElement {
        let parts = texts.map { NSPredicate(format: "label CONTAINS %@", $0) }
        return app.descendants(matching: .any)
            .matching(NSCompoundPredicate(andPredicateWithSubpredicates: parts)).firstMatch
    }

    /// Everything to type in. A field that wraps can be a text view.
    private var textFields: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "elementType == %d OR elementType == %d",
            XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue
        ))
    }

    /// The system asks once per install.
    private func allowNotifications() {
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
    }

    /// Opens the calendar below the next renewal.
    @discardableResult
    private func openCalendar() -> XCUIElement {
        scrollUp(to: element("Next renewal")).tap()
        let calendar = app.datePickers.firstMatch
        XCTAssertTrue(calendar.waitForExistence(timeout: 5), "The calendar didn't open at \(walk)")
        capture("calendar", pages: 1)
        return calendar
    }

    /// Picks the 15th of the month after the one the calendar opens with.
    private func pickRenewal() {
        let calendar = openCalendar()
        XCTAssertTrue(
            screen.frame.contains(calendar.frame) && !app.keyboards.firstMatch.exists,
            "The calendar at \(calendar.frame) isn't all in view"
        )

        app.buttons["Next Month"].firstMatch.tap()
        // Let the month slide in.
        Thread.sleep(forTimeInterval: 1)
        let the15th = calendar.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES '(.*[^0-9])?15([^0-9].*)?'"))
            .allElementsBoundByIndex.first(where: \.isHittable)
        XCTAssertNotNil(the15th, "The calendar has no 15th")
        the15th?.tap()
        XCTAssertTrue(element("Next renewal", " 15, ").waitForExistence(timeout: 5), "The next renewal didn't change")

        element("Next renewal").tap()
        XCTAssertTrue(calendar.waitForNonExistence(timeout: 5), "The calendar didn't close")
    }

    private func enter(_ text: String, into field: XCUIElement) {
        field.tap()
        field.typeText(text)
        XCTAssertTrue(waitUntil(field, "value CONTAINS %@", text), "Typing \(text) left \(field.value ?? "nothing")")
    }

    /// Gives `element` a moment to match `state`. What was typed or tapped just
    /// before may not show yet, above all on a busy Mac.
    private func waitUntil(_ element: XCUIElement, _ state: String, _ arguments: Any...) -> Bool {
        let predicate = NSPredicate(format: state, argumentArray: arguments)
        let match = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [match], timeout: 5) == .completed
    }

    /// The field that takes what is typed.
    private var fieldWithCursor: XCUIElement {
        textFields.matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
    }

    /// Types over what the sheet that just opened has its cursor behind, and
    /// saves it.
    private func replace(_ old: String, with text: String) {
        let field = fieldWithCursor
        XCTAssertTrue(field.waitForExistence(timeout: 10), "There is no cursor to replace \(old) with")
        let value = field.value as? String ?? ""
        XCTAssertTrue(value.contains(old), "The cursor is in \(value), not in \(old)")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count))
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(waitUntil(save, "isEnabled == false"), "Save works without the \(old) that was deleted")
        enter(text, into: field)
        save.tap()
        XCTAssertTrue(
            app.navigationBars["Edit Subscription"].waitForNonExistence(timeout: 10), "Save doesn't close the sheet"
        )
    }

    private func row(_ name: String) -> XCUIElement { element("\(name), ") }

    /// Opens the import sheet: the button in the middle of the empty screen, or
    /// the one that floats above the list.
    private var addSubscriptions: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label ==[c] 'Add subscriptions'")).firstMatch
    }

    /// Opens the import sheet and picks one of its options. A sheet ignores
    /// taps while it slides in.
    private func choose(_ option: String) {
        addSubscriptions.tap()
        Thread.sleep(forTimeInterval: 1)
        scrollDown(to: element(option)).tap()
    }

    /// Now and then, iOS 18 ignores a tap on a sheet, mostly while it still
    /// slides in. So this taps again if nothing happened, as a person would.
    private func tap(_ button: XCUIElement, toShow next: XCUIElement) {
        button.tap()
        if !next.waitForExistence(timeout: 10), button.exists {
            print("\(walk): the first tap on \(button) did nothing")
            button.tap()
            _ = next.waitForExistence(timeout: 10)
        }
    }

    /// From the sample statements sheet to the review of what they contain.
    private func importSamples() {
        let start = app.buttons["Import all 4 statements"]
        let review = app.navigationBars["Review"]
        _ = start.waitForExistence(timeout: 10)
        tap(start, toShow: review)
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

    /// Closes a sheet that has nothing to save.
    private var closeButton: XCUIElement {
        if #available(iOS 26.0, *) { return app.buttons["Close"].firstMatch }
        return app.buttons["Done"].firstMatch
    }

    private func goBack() {
        // The screen from the last tap may still be sliding out, with a back
        // button of its own.
        Thread.sleep(forTimeInterval: 1)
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
        // Rows at the edges count as hittable too. But a tap there goes to the
        // navigation bar, to the status bar, which scrolls to the top, or to
        // the home indicator.
        let reach = screen.frame.minY + screen.frame.height * 0.16...screen.frame.maxY - 40
        var lastY: CGFloat?
        for step in 1...60 {
            if element.exists {
                let y = element.frame.midY
                // Unless it doesn't go any further.
                if element.isHittable, reach.contains(y) || y == lastY { return element }
                lastY = y
                drag(towardMiddle: element)
            } else if step <= 12 {
                isAbove ? screen.swipeDown() : screen.swipeUp()
            } else {
                drag(by: isAbove ? 0.3 : -0.3)
            }
        }
        XCTFail("\(element) can't be reached at \(walk). On screen: \(app.debugDescription)")
        return element
    }

    private func drag(towardMiddle element: XCUIElement) {
        let frame = screen.frame
        drag(by: (element.frame.midY - frame.midY) / frame.height)
    }

    /// Moves the content up by a part of the screen's height, a third at most,
    /// and holds still at the end so that nothing coasts on.
    private func drag(by part: CGFloat) {
        guard abs(part) > 0.05 else { return }
        let start = screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        let end = screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6 - min(max(part, -0.3), 0.3)))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.5)
    }

    /// Puts a finger on `element` and moves it down, or up when `distance` is
    /// negative, then lifts it.
    private func pull(_ element: XCUIElement, by distance: CGFloat) {
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        // A sheet that is still sliding in ignores touches.
        Thread.sleep(forTimeInterval: 1)
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 0, dy: distance))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        // Whatever it picked by mistake needs a moment to show.
        Thread.sleep(forTimeInterval: 2)
    }

    /// Not the app itself, which reports the size of iPhone Duo's cover display
    /// even when unfolded.
    private var screen: XCUIElement { app.windows.firstMatch }

    /// Attaches the screen page by page, stopping once a swipe moves nothing.
    /// Text and controls must stay inside the screen's width.
    private func capture(_ screen: String, pages: Int? = nil) {
        var previous: [String] = []
        for page in 1...(pages ?? maxPages) {
            if page > 1 { self.screen.swipeUp() }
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
            if (brightness(of: shot.image) < 0.5) != isDark {
                faults.append("\(walk) \(screen): not in \(isDark ? "dark" : "light") mode")
            }
        }
    }

    /// From 0, all black, to 1, all white.
    private func brightness(of image: UIImage) -> CGFloat {
        var pixel: UInt8 = 0
        CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        )?.draw(image.cgImage!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return CGFloat(pixel) / 255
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
}
