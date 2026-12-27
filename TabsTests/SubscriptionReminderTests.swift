//
//  SubscriptionReminderTests.swift
//  TabsTests
//
//  Reminder lead-time: the persisted per-subscription offset and the pure
//  fire-date math used by NotificationManager. No I/O — the notification
//  center itself is never touched here.
//

import XCTest
@testable import Tabs

@MainActor
final class SubscriptionReminderTests: XCTestCase {

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        return Calendar.current.date(from: components)!
    }

    func testReminderDaysBeforeDefaultsToThree() {
        let subscription = Subscription(
            name: "Netflix", price: 15.49, billingCycle: .monthly, renewalDate: .now
        )
        XCTAssertEqual(subscription.reminderDaysBefore, 3)
    }

    func testFireDateIsLeadDaysBeforeRenewal() {
        let renewal = date(2026, 7, 19)
        let fire = NotificationManager.fireDate(for: renewal, daysBefore: 3)
        XCTAssertEqual(
            Calendar.current.startOfDay(for: fire),
            Calendar.current.startOfDay(for: date(2026, 7, 16))
        )
    }

    func testZeroDaysMeansRenewalDay() {
        let renewal = date(2026, 7, 19)
        let fire = NotificationManager.fireDate(for: renewal, daysBefore: 0)
        XCTAssertEqual(
            Calendar.current.startOfDay(for: fire),
            Calendar.current.startOfDay(for: renewal)
        )
    }

    func testRemindersArriveInTheMorning() {
        // Not at the time of day when the subscription was entered.
        let renewal = date(2026, 7, 19, hour: 23)
        XCTAssertEqual(NotificationManager.fireDate(for: renewal, daysBefore: 3), date(2026, 7, 16, hour: 9))
    }

    // MARK: - The plan

    private func subscription(
        _ name: String = "Netflix", cycle: BillingCycle = .monthly, renews: Date, lead: Int = 3
    ) -> Subscription {
        Subscription(name: name, price: 10, billingCycle: cycle, renewalDate: renews, reminderDaysBefore: lead)
    }

    private func days(_ dates: [Date]) -> [Date] { dates.map { Calendar.current.startOfDay(for: $0) } }

    func testPlanCoversAYearOfMonthlyRenewals() {
        let plan = NotificationManager.plan(
            for: [subscription(renews: date(2026, 7, 19))], now: date(2026, 7, 1)
        )
        XCTAssertEqual(plan.count, 12)
        XCTAssertEqual(
            days(plan.prefix(3).map(\.fireDate)),
            days([date(2026, 7, 16), date(2026, 8, 16), date(2026, 9, 16)])
        )
    }

    func testReminderSaysWhenItRenews() {
        for (lead, when) in [(0, "today"), (1, "tomorrow"), (7, "in 7 days")] {
            let plan = NotificationManager.plan(
                for: [subscription(renews: date(2026, 7, 19), lead: lead)], now: date(2026, 7, 1)
            )
            XCTAssertTrue(plan[0].body.hasPrefix("Netflix renews \(when) ("), plan[0].body)
        }
    }

    func testReminderWhoseMomentHasPassedIsSkippedNotFired() {
        let plan = NotificationManager.plan(
            for: [subscription(renews: date(2026, 7, 19))], now: date(2026, 7, 18)
        )
        XCTAssertEqual(days([plan[0].fireDate]), days([date(2026, 8, 16)]))
    }

    func testPlanStaysUnderTheLimitAndKeepsEveryNextReminder() {
        let weekly = (0..<20).map { subscription("W\($0)", cycle: .weekly, renews: date(2026, 7, 10)) }
        let yearly = subscription("Yearly", cycle: .yearly, renews: date(2027, 6, 1))
        let plan = NotificationManager.plan(for: weekly + [yearly], now: date(2026, 7, 1))
        XCTAssertEqual(plan.count, NotificationManager.pendingLimit)
        XCTAssertTrue(plan.contains { $0.identifier == "\(yearly.id.uuidString).0" })
    }

    func testCancelledAndTrashedAreNotPlanned() {
        let cancelled = subscription(renews: date(2026, 7, 19)); cancelled.cancelledAt = date(2026, 7, 1)
        let trashed = subscription(renews: date(2026, 7, 19)); trashed.moveToTrash()
        XCTAssertTrue(NotificationManager.plan(for: [cancelled, trashed], now: date(2026, 7, 1)).isEmpty)
    }

    func testRequestIdentifiersIncludeTheLegacySingleReminder() {
        let ids = NotificationManager.requestIdentifiers(base: "ABC")
        XCTAssertEqual(ids.first, "ABC")
        XCTAssertEqual(ids.count, NotificationManager.occurrencesPerSubscription + 1)
    }
}
