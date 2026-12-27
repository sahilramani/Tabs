//
//  PendingReminderTests.swift
//  TabsTests
//
//  What actually reaches the notification center, as opposed to the plan, and
//  what happens when iOS refuses it. Provisional permission is granted without
//  a prompt, so this runs unattended.
//

import SwiftData
import UserNotifications
import XCTest
@testable import Tabs

@MainActor
final class PendingReminderTests: XCTestCase {

    private let center = UNUserNotificationCenter.current()

    override func setUp() async throws {
        // Without it the host app runs its launch refresh, which races ours.
        XCTAssertNotNil(
            ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"],
            "XCTestConfigurationFilePath isn't set, so the host app ran its launch work"
        )
        let isAllowed = await NotificationManager.shared.requestAuthorization(options: [.alert, .provisional])
        try XCTSkipUnless(isAllowed, "Notifications are turned off for Tabs on this simulator")
        try await skipIfSimulatorRefusesEverything()
        center.removeAllPendingNotificationRequests()
    }

    /// Some new simulators with iOS 27 take minutes to answer the question
    /// above, and then refuse any request although they said yes. Nothing that
    /// Tabs schedules can arrive there. `RefusedReminderTests` covers that case.
    private func skipIfSimulatorRefusesEverything() async throws {
        do {
            try await center.add(UNNotificationRequest(
                identifier: "probe",
                content: UNNotificationContent(),
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3_600, repeats: false)
            ))
        } catch let error as NSError where error.domain == UNErrorDomain && error.code == 2003 {
            throw XCTSkip("This simulator refuses all notifications although they are allowed")
        }
    }

    override func tearDown() async throws {
        center.removeAllPendingNotificationRequests()
    }

    func testRemindersArePendingUntilCancelled() async throws {
        let container = try ModelContainer(
            for: Subscription.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let renewal = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 10, to: .now))
        let netflix = Subscription(
            name: "Netflix", price: 15.49, billingCycle: .monthly, renewalDate: renewal, currencyCode: "USD"
        )
        container.mainContext.insert(netflix)

        await NotificationManager.shared.refreshReminders(in: container.mainContext)
        let pending = try await requests(count: NotificationManager.occurrencesPerSubscription)
        let next = try XCTUnwrap(pending.first { $0.identifier == "\(netflix.id.uuidString).0" })
        XCTAssertEqual(next.content.body, "Netflix renews in 3 days ($15.49). Cancel it now if you don't need it.")
        let fires = try XCTUnwrap((next.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate())
        let expected = NotificationManager.fireDate(for: renewal, daysBefore: 3)
        XCTAssertEqual(fires.timeIntervalSince(expected), 0, accuracy: 60)

        NotificationManager.shared.cancelReminder(for: netflix)
        _ = try await requests(count: 0)
    }

    /// The center applies changes in the background, so give them a moment.
    private func requests(count: Int) async throws -> [UNNotificationRequest] {
        var pending = await center.pendingNotificationRequests()
        for _ in 0..<50 where pending.count != count {
            try await Task.sleep(for: .milliseconds(100))
            pending = await center.pendingNotificationRequests()
        }
        XCTAssertEqual(pending.count, count)
        return pending
    }
}

/// How reminders recover when iOS refuses them, on a stand-in for its
/// notification center.
@MainActor
final class RefusedReminderTests: XCTestCase {

    private func refreshReminders(with center: StandInCenter) async throws -> NotificationManager {
        let container = try ModelContainer(
            for: Subscription.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let renewal = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 10, to: .now))
        container.mainContext.insert(
            Subscription(name: "Netflix", price: 15.49, billingCycle: .monthly, renewalDate: renewal)
        )
        let manager = NotificationManager(center: center, retryDelay: .zero)
        await manager.refreshReminders(in: container.mainContext)
        return manager
    }

    func testRefusedRemindersArriveAfterAskingAgain() async throws {
        let center = StandInCenter(.authorized, refusesUntilAsked: 2)
        let manager = try await refreshReminders(with: center)
        XCTAssertEqual(center.pending.count, NotificationManager.occurrencesPerSubscription)
        XCTAssertEqual(center.timesAsked, 2)
        XCTAssertFalse(manager.areRemindersOff)
    }

    func testRemindersAreOffWhenTheyKeepBeingRefused() async throws {
        let manager = try await refreshReminders(with: StandInCenter(.authorized, refusesUntilAsked: .max))
        XCTAssertTrue(manager.areRemindersOff)
    }

    func testDeniedPermissionIsNotAskedForAgain() async throws {
        let center = StandInCenter(.denied, refusesUntilAsked: .max)
        let manager = try await refreshReminders(with: center)
        XCTAssertEqual(center.timesAsked, 0)
        XCTAssertTrue(manager.areRemindersOff)
    }

    func testNothingNagsBeforePermissionWasAskedFor() async throws {
        let center = StandInCenter(.notDetermined, refusesUntilAsked: .max)
        let manager = try await refreshReminders(with: center)
        XCTAssertEqual(center.timesAsked, 0)
        XCTAssertFalse(manager.areRemindersOff)
    }
}

/// Refuses requests, the way iOS 27 does, until it has been asked for
/// permission often enough.
private final class StandInCenter: ReminderCenter {
    private let status: UNAuthorizationStatus
    private let refusesUntilAsked: Int
    private(set) var timesAsked = 0
    private(set) var pending: [String] = []

    init(_ status: UNAuthorizationStatus, refusesUntilAsked: Int) {
        self.status = status
        self.refusesUntilAsked = refusesUntilAsked
    }

    func authorizationStatus() async -> UNAuthorizationStatus { status }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        timesAsked += 1
        return true
    }

    func pendingIdentifiers() async -> [String] { pending }

    func add(_ request: UNNotificationRequest) async throws {
        guard timesAsked >= refusesUntilAsked else { throw NSError(domain: UNErrorDomain, code: 2003) }
        pending.append(request.identifier)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        pending.removeAll(where: identifiers.contains)
    }
}
