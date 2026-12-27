//
//  SubscriptionMatcher.swift
//  Tabs
//
//  PRIVACY: Pure on-device comparison. No network, no disk, no logging.
//
//  Finds the saved subscriptions among the drafts of a new scan, so that
//  importing the next statement continues them instead of adding them again.
//

import Foundation

struct SubscriptionMatcher {

    var detector = RecurringChargeDetector()

    /// The saved subscription that each draft continues, by the draft's id.
    ///
    /// They need the same merchant **and** a similar price, because one brand
    /// can bill several subscriptions under the same descriptor: Apple One and
    /// Apple Music both read as "Apple". Matching by price *band* (not exact
    /// value) still absorbs the normal drift of a single plan. Each saved
    /// subscription is matched at most once, an active one before a cancelled
    /// one, and never one in the trash: importing a deleted subscription again
    /// adds it back.
    func matches(
        for drafts: [ScannedSubscriptionDraft], among saved: [Subscription]
    ) -> [ScannedSubscriptionDraft.ID: Subscription] {
        var candidates = (saved.filter(\.isActive) + saved.filter { !$0.isActive && !$0.isTrashed })
            .map { (subscription: $0, merchants: merchants($0.name, lines: $0.charges.map(\.rawLine))) }

        var matches: [ScannedSubscriptionDraft.ID: Subscription] = [:]
        for draft in drafts {
            let wanted = merchants(draft.name, lines: draft.transactions.map(\.rawLine))
            func distance(_ index: Int) -> Decimal { abs(candidates[index].subscription.price - draft.price) }
            let closest = candidates.indices
                .filter {
                    haveSameMerchant(candidates[$0].merchants, wanted)
                        && Self.pricesMatch(candidates[$0].subscription.price, draft.price)
                }
                .min { distance($0) < distance($1) }
            if let closest { matches[draft.id] = candidates.remove(at: closest).subscription }
        }
        return matches
    }

    /// Keys of the merchants that a subscription goes by. Its statement lines
    /// still name them after the user has renamed it.
    private func merchants(_ name: String, lines: [String]) -> Set<String> {
        Set(([name] + lines.compactMap(detector.merchantName(in:))).map(RecurringChargeDetector.key(for:)))
    }

    private func haveSameMerchant(_ a: Set<String>, _ b: Set<String>) -> Bool {
        a.contains { a in b.contains { RecurringChargeDetector.isSameMerchant(a, $0) } }
    }

    /// Whether two prices are close enough to be the same subscription seen
    /// across two statements. The 15% band absorbs a plan's normal drift while
    /// keeping a brand's distinct price points (Apple Music $10.99 vs Apple One
    /// $19.99) firmly apart.
    static func pricesMatch(_ a: Decimal, _ b: Decimal) -> Bool {
        let hi = max(a, b)
        let lo = min(a, b)
        guard hi > 0 else { return true }
        return (hi - lo) <= hi * Decimal(0.15)
    }
}
