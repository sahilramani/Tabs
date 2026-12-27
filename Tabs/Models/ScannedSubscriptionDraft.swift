//
//  ScannedSubscriptionDraft.swift
//  Tabs
//
//  PRIVACY: A draft is an in-memory, transient value produced entirely by
//  on-device text parsing. It is never written to disk or sent anywhere until
//  the user explicitly approves it in the review screen.
//

import Foundation

/// A single detected charge that contributed to a draft — its amount, the date
/// we parsed from the statement line (if any), and the raw source line.
struct ScannedTransaction: Identifiable, Hashable {
    let id = UUID()

    /// The charge amount (positive `Decimal`).
    var amount: Decimal

    /// The transaction date parsed from the statement, if one was found.
    var date: Date?

    /// The raw statement line this charge came from.
    var rawLine: String

    /// ISO currency code detected from the line's symbol (e.g. "USD", "EUR").
    /// `nil` when no symbol was present — the device currency is assumed.
    var currencyCode: String?

    /// Currency-formatted amount in its detected currency.
    var formattedAmount: String { CurrencyFormat.string(from: amount, code: currencyCode) }

    /// Human-readable date, or a placeholder when none was detected.
    var dateText: String {
        guard let date else { return "Undated" }
        return date.formatted(.dateTime.year().month().day())
    }
}

/// A *candidate* subscription detected by the local statement scanner.
///
/// Drafts are what the review UI binds to. The user confirms (and can edit)
/// them before any are committed to the SwiftData store.
struct ScannedSubscriptionDraft: Identifiable, Hashable {
    let id = UUID()

    /// The detected brand / merchant name (e.g. "Netflix").
    var name: String

    /// The latest charge, or the average if amounts vary. Stored as `Decimal`
    /// for monetary accuracy.
    var price: Decimal

    /// Defaults to `.monthly` for statement imports per product requirements.
    var billingCycle: BillingCycle = .monthly

    /// ISO currency code for `price`, detected from the statement (e.g. "EUR").
    /// `nil` falls back to the device currency.
    var currencyCode: String?

    /// Placeholder renewal date — one cycle from "today" at detection time.
    var renewalDate: Date

    /// Whether the user has this row checked for saving. Defaults to on so the
    /// common case ("save everything I found") is one tap.
    var isSelected: Bool = true

    /// Every charge we detected for this brand, newest first, so the user can
    /// verify the draft against the source.
    var transactions: [ScannedTransaction] = []

    /// What is already saved of a subscription that a draft continues.
    enum SavedState: Hashable {
        case active
        case cancelled(Date)
        /// The user cancelled it, and it was charged again after that.
        case chargedAfterCancelling
    }

    /// Set by the review screen, which shows it as a badge. Saving then updates
    /// the existing record in place instead of duplicating it.
    private(set) var savedState: SavedState?

    /// Set by the detector when this merchant recurs on a regular cadence but
    /// with varying amounts (gas stations, restaurants) — probably not a
    /// subscription, so it arrives deselected and badged for the user to judge.
    var amountsVary: Bool = false

    /// True when the cycle could not be measured — a single sighting has no
    /// gap to read one from, so `billingCycle` is a default rather than a
    /// finding. Such a draft arrives deselected for the user to confirm.
    var cycleUnknown: Bool = false

    init(
        name: String,
        price: Decimal,
        billingCycle: BillingCycle = .monthly,
        currencyCode: String? = nil,
        renewalDate: Date? = nil,
        isSelected: Bool = true,
        transactions: [ScannedTransaction] = [],
        amountsVary: Bool = false,
        cycleUnknown: Bool = false
    ) {
        self.name = name
        self.price = price
        self.billingCycle = billingCycle
        self.currencyCode = currencyCode
        self.renewalDate = renewalDate ?? billingCycle.nextRenewalDate(from: Date())
        self.isSelected = isSelected
        self.transactions = transactions
        self.amountsVary = amountsVary
        self.cycleUnknown = cycleUnknown
    }

    /// Switches to `cycle` and recomputes `renewalDate` to match: one cycle
    /// after the most recent detected charge (or detection time when undated),
    /// rolled forward to today or later. Mirrors the detector's import-time rule
    /// so changing the cycle during review keeps the renewal consistent.
    mutating func realignRenewal(to cycle: BillingCycle, now: Date = Date(), calendar: Calendar = .current) {
        billingCycle = cycle
        let anchor = transactions.compactMap(\.date).max() ?? now
        renewalDate = RecurringChargeDetector.nextRenewal(after: anchor, cycle: cycle, now: now, calendar: calendar)
    }

    /// Continues a saved subscription. Its name stays, and its earlier charges
    /// fill in what this scan alone doesn't show.
    mutating func adopt(_ saved: Subscription, now: Date = Date(), calendar: Calendar = .current) {
        let earlier = saved.charges.compactMap(\.date)
        let dates = transactions.compactMap(\.date)

        name = saved.name
        billingCycle = RecurringChargeDetector.inferredCycle(fromDates: dates, calendar: calendar)
            ?? RecurringChargeDetector.inferredCycle(fromDates: earlier + dates, calendar: calendar)
            ?? saved.billingCycle

        // Only a newer charge says something new about the price and the date,
        // which the user may have corrected.
        let isNewer = if let last = dates.max(), let lastSaved = earlier.max() { lastSaved < last } else { true }
        if !isNewer { price = saved.price }
        if isNewer || billingCycle != saved.billingCycle, let last = (earlier + dates).max() {
            renewalDate = RecurringChargeDetector.nextRenewal(
                after: last, cycle: billingCycle, now: now, calendar: calendar
            )
        } else {
            renewalDate = saved.renewalDate
        }

        cycleUnknown = false
        amountsVary = false
        isSelected = true
        savedState = .active
        if let cancelledAt = saved.cancelledAt {
            let isChargedAgain = dates.contains {
                calendar.startOfDay(for: cancelledAt) < calendar.startOfDay(for: $0)
            }
            isSelected = isChargedAgain
            savedState = isChargedAgain ? .chargedAfterCancelling : .cancelled(cancelledAt)
        }
    }

    /// Currency-formatted price for display, in its detected currency.
    var formattedPrice: String { CurrencyFormat.string(from: price, code: currencyCode) }

    /// Cost normalized to a monthly figure (for the review-screen running total).
    var monthlyEquivalentPrice: Decimal { price * billingCycle.monthlyCostFactor }

    /// How many charges were found. 1 means a single detection.
    var transactionCount: Int { transactions.count }

    /// The most recent raw line, kept for the existing "From:" hint.
    var matchedLine: String? { transactions.first?.rawLine }
}
