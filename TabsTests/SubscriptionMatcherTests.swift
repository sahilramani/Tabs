//
//  SubscriptionMatcherTests.swift
//  TabsTests
//
//  Importing the next statement: which drafts continue a saved subscription,
//  and what happens to what is already known about it.
//

import XCTest
@testable import Tabs

final class SubscriptionMatcherTests: XCTestCase {

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func money(_ string: String) -> Decimal { Decimal(string: string)! }

    private func saved(
        _ name: String, _ price: String, cycle: BillingCycle = .monthly, charges: [Date] = [],
        line: String = "", cancelledAt: Date? = nil, deletedAt: Date? = nil
    ) -> Subscription {
        Subscription(
            name: name, price: money(price), billingCycle: cycle, renewalDate: date(2026, 7, 9),
            charges: charges.map { ChargeRecord(amount: money(price), date: $0, rawLine: line) },
            cancelledAt: cancelledAt, deletedAt: deletedAt
        )
    }

    private func draft(_ name: String, _ price: String, charges: [Date] = []) -> ScannedSubscriptionDraft {
        ScannedSubscriptionDraft(
            name: name, price: money(price),
            transactions: charges.map { ScannedTransaction(amount: money(price), date: $0, rawLine: "\(name) \(price)") },
            cycleUnknown: charges.count < 2
        )
    }

    /// The draft, once it continues the subscription.
    private func adopted(
        _ draft: ScannedSubscriptionDraft, _ subscription: Subscription
    ) -> ScannedSubscriptionDraft {
        var draft = draft
        draft.adopt(subscription, now: date(2026, 7, 20))
        return draft
    }

    // MARK: - Matching

    private func match(_ drafts: [ScannedSubscriptionDraft], _ saved: [Subscription]) -> [Subscription?] {
        let matches = SubscriptionMatcher().matches(for: drafts, among: saved)
        return drafts.map { matches[$0.id] }
    }

    func testModestPriceChangeIsTheSameSubscription() {
        let netflix = saved("Netflix", "15.49")
        XCTAssertIdentical(match([draft("Netflix", "16.49")], [netflix])[0], netflix)
    }

    func testOtherMerchantIsNew() {
        XCTAssertNil(match([draft("Spotify", "11.99")], [saved("Netflix", "11.99")])[0])
    }

    func testDeletedSubscriptionIsNew() {
        // Importing a statement again after deleting the subscription must add
        // it back, not silently change the hidden record in the trash.
        let trashed = saved("Amazon Prime", "151.68", deletedAt: date(2026, 6, 14))
        XCTAssertNil(match([draft("Amazon Prime", "151.68")], [trashed])[0])
    }

    func testOneBrandMatchesByPrice() {
        let music = saved("Apple", "10.99"), one = saved("Apple", "19.95")
        let result = match([draft("Apple", "19.95"), draft("Apple", "10.99"), draft("Apple", "2.99")], [music, one])
        XCTAssertIdentical(result[0], one)
        XCTAssertIdentical(result[1], music)
        XCTAssertNil(result[2])
    }

    func testRenamedSubscriptionMatchesByItsCharges() {
        let renamed = saved("TV", "15.49", charges: [date(2026, 6, 15)], line: "06/15 NETFLIX.COM CA 15.49")
        XCTAssertIdentical(match([draft("Netflix", "15.49")], [renamed])[0], renamed)
    }

    func testMisreadNameMatches() {
        let gym = saved("Planet Fitness", "24.99")
        XCTAssertIdentical(match([draft("Planet Fitnessr", "24.99")], [gym])[0], gym)
    }

    func testActiveSubscriptionMatchesBeforeACancelledOne() {
        let old = saved("Netflix", "15.49", cancelledAt: date(2026, 1, 5)), current = saved("Netflix", "15.49")
        XCTAssertIdentical(match([draft("Netflix", "15.49")], [old, current])[0], current)
    }

    // MARK: - What a draft takes over

    func testNewerChargeChangesPriceAndRenewalButNotTheName() {
        let renamed = saved("TV", "15.49", charges: [date(2026, 5, 15), date(2026, 6, 15)])
        let result = adopted(draft("Netflix", "17.99", charges: [date(2026, 7, 15)]), renamed)
        XCTAssertEqual(result.name, "TV")
        XCTAssertEqual(result.price, money("17.99"))
        XCTAssertEqual(result.billingCycle, .monthly)
        XCTAssertEqual(result.renewalDate, date(2026, 8, 15))
        XCTAssertEqual(result.savedState, .active)
        XCTAssertTrue(result.isSelected)
        XCTAssertFalse(result.cycleUnknown)
    }

    func testOlderStatementChangesNeitherPriceNorRenewal() {
        let current = saved("Netflix", "17.99", charges: [date(2026, 6, 15), date(2026, 7, 15)])
        let result = adopted(draft("Netflix", "15.49", charges: [date(2026, 2, 15), date(2026, 3, 15)]), current)
        XCTAssertEqual(result.price, money("17.99"))
        XCTAssertEqual(result.renewalDate, current.renewalDate)
    }

    func testOneNewChargeKeepsTheCycle() {
        // Tabs can't tell a cycle from a single charge, and used to turn a
        // yearly subscription into a monthly one here.
        let yearly = saved("Netflix", "99.00", cycle: .yearly)
        XCTAssertEqual(adopted(draft("Netflix", "99.00", charges: [date(2026, 7, 15)]), yearly).billingCycle, .yearly)
    }

    func testCycleComesFromOldAndNewCharges() {
        let guessed = saved("Netflix", "99.00", charges: [date(2025, 7, 15)])
        let result = adopted(draft("Netflix", "99.00", charges: [date(2026, 7, 15)]), guessed)
        XCTAssertEqual(result.billingCycle, .yearly)
        XCTAssertEqual(result.renewalDate, date(2027, 7, 15))
    }

    // MARK: - Cancelled subscriptions

    func testChargeAfterCancellingIsPointedOut() {
        let cancelled = saved("Hulu", "18.99", charges: [date(2026, 6, 2)], cancelledAt: date(2026, 6, 20))
        let result = adopted(draft("Hulu", "18.99", charges: [date(2026, 7, 2)]), cancelled)
        XCTAssertEqual(result.savedState, .chargedAfterCancelling)
        XCTAssertTrue(result.isSelected)
    }

    func testCancelledSubscriptionStaysCancelledUnlessPicked() {
        // Also on the day itself, which is when people cancel.
        let cancelled = saved("Hulu", "18.99", cancelledAt: date(2026, 6, 20))
        let result = adopted(draft("Hulu", "18.99", charges: [date(2026, 6, 20)]), cancelled)
        XCTAssertEqual(result.savedState, .cancelled(date(2026, 6, 20)))
        XCTAssertFalse(result.isSelected)
    }

    // MARK: - Saving

    func testSavingAddsTheNewCharges() {
        let hulu = saved("Hulu", "18.99", charges: [date(2026, 6, 2), date(2026, 5, 2)], cancelledAt: date(2026, 6, 20))
        let id = hulu.id
        hulu.update(from: adopted(draft("Hulu", "18.99", charges: [date(2026, 7, 2), date(2026, 6, 2)]), hulu))
        XCTAssertEqual(hulu.id, id)
        XCTAssertEqual(hulu.charges.map(\.date), [date(2026, 7, 2), date(2026, 6, 2), date(2026, 5, 2)])
        XCTAssertTrue(hulu.isActive)
        XCTAssertEqual(hulu.renewalDate, date(2026, 8, 2))
    }
}
