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
        let now = date(2026, 7, 1)
        let fire = NotificationManager.fireDate(for: renewal, daysBefore: 3, now: now)
        XCTAssertEqual(
            Calendar.current.startOfDay(for: fire),
            Calendar.current.startOfDay(for: date(2026, 7, 16))
        )
    }

    func testFireDateNeverInThePast() {
        let renewal = date(2026, 7, 19)
        let now = date(2026, 7, 18)   // the 3-days-before moment is already gone
        let fire = NotificationManager.fireDate(for: renewal, daysBefore: 3, now: now)
        XCTAssertGreaterThan(fire, now)
    }

    func testZeroDaysMeansRenewalDay() {
        let renewal = date(2026, 7, 19)
        let now = date(2026, 7, 1)
        let fire = NotificationManager.fireDate(for: renewal, daysBefore: 0, now: now)
        XCTAssertEqual(
            Calendar.current.startOfDay(for: fire),
            Calendar.current.startOfDay(for: renewal)
        )
    }

    // MARK: - Upcoming reminders

    func testFireDatesCoverTheNextThreeRenewals() {
        let renewal = date(2026, 7, 19)
        let now = date(2026, 7, 1)
        let fires = NotificationManager.fireDates(
            for: renewal, cycle: .monthly, daysBefore: 3, now: now
        )
        let days = fires.map { Calendar.current.startOfDay(for: $0) }
        XCTAssertEqual(days, [date(2026, 7, 16), date(2026, 8, 16), date(2026, 9, 16)].map {
            Calendar.current.startOfDay(for: $0)
        })
    }

    func testMonthEndRenewalsDoNotDriftToTheTwentyEighth() {
        let dates = BillingCycle.monthly.renewalDates(startingAt: date(2026, 1, 31), count: 3)
        let days = dates.map { Calendar.current.component(.day, from: $0) }
        XCTAssertEqual(days, [31, 28, 31])
    }

    func testOnlyThePastDueFirstReminderIsClamped() {
        let renewal = date(2026, 7, 19)
        let now = date(2026, 7, 18)
        let fires = NotificationManager.fireDates(
            for: renewal, cycle: .weekly, daysBefore: 3, now: now
        )
        XCTAssertEqual(fires.count, 3)
        XCTAssertTrue(fires.allSatisfy { $0 > now })
        XCTAssertEqual(
            Calendar.current.startOfDay(for: fires[1]),
            Calendar.current.startOfDay(for: date(2026, 7, 23))
        )
    }

    func testRequestIdentifiersIncludeTheLegacySingleReminder() {
        let ids = NotificationManager.requestIdentifiers(base: "ABC")
        XCTAssertEqual(ids, ["ABC", "ABC.0", "ABC.1", "ABC.2"])
    }
}
