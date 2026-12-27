//
//  PendingReminderTests.swift
//  TabsTests
//
//  What actually reaches the notification center, as opposed to the plan.
//  Provisional permission is granted without a prompt, so this runs unattended.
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
        let granted = try await center.requestAuthorization(options: [.alert, .provisional])
        try XCTSkipUnless(granted, "Notifications are turned off for Tabs on this simulator")
        // The app carries on when the center refuses a request, so say here
        // why one would be refused.
        let content = UNMutableNotificationContent()
        content.title = "Test"
        try await center.add(UNNotificationRequest(
            identifier: "test",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        ))
        center.removeAllPendingNotificationRequests()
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
        XCTAssertEqual(next.content.body, "Netflix renews soon ($15.49). Cancel it now if you don't need it.")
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
