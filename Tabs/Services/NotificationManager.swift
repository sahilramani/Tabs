//
//  NotificationManager.swift
//  Tabs
//
//  PRIVACY: Uses only `UNUserNotificationCenter`. Local notifications are
//  scheduled and delivered entirely by the OS on-device. No push tokens, no
//  remote server, no APNs registration.
//

import Foundation
import UserNotifications

/// Schedules on-device reminders before a subscription renews.
///
/// `@MainActor`-isolated so the `Subscription` SwiftData model (which is not
/// `Sendable` and is bound to the main actor) is never passed across an actor
/// boundary — this keeps the type clean under strict concurrency checking.
/// `UNUserNotificationCenter`'s own `async` calls offload their work internally,
/// so main-actor isolation here costs nothing.
@MainActor
final class NotificationManager {

    static let shared = NotificationManager()
    private init() {}

    /// The moment a reminder should fire: `daysBefore` days ahead of the
    /// renewal, clamped so it never lands in the past. Pure, `nonisolated`
    /// (no notification-center state), and unit-tested.
    nonisolated static func fireDate(
        for renewalDate: Date,
        daysBefore: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date {
        let target = calendar.date(byAdding: .day, value: -daysBefore, to: renewalDate) ?? renewalDate
        // `<` rather than `max`, whose generic body uses `>=`: keeps this off
        // Date's back-deployed operators (see `rollRenewalForward`).
        let earliest = now.addingTimeInterval(5)
        return target < earliest ? earliest : target
    }

    /// How many upcoming renewals each subscription gets a reminder for.
    /// Reminders are one-shot, and the app can only reschedule when it runs,
    /// so a single reminder went silent after one cycle if Tabs was never
    /// reopened. Three cycles covers a quarter of monthly renewals. iOS keeps
    /// only the 64 soonest pending requests, so with many subscriptions the
    /// far-off ones are dropped first and refilled on the next launch.
    nonisolated static let remindersPerSubscription = 3

    /// Fire dates for the next `count` renewals starting at `renewalDate`,
    /// each `daysBefore` days ahead of its renewal and never in the past.
    nonisolated static func fireDates(
        for renewalDate: Date,
        cycle: BillingCycle,
        daysBefore: Int,
        count: Int = remindersPerSubscription,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Date] {
        cycle.renewalDates(startingAt: renewalDate, count: count, calendar: calendar).map {
            fireDate(for: $0, daysBefore: daysBefore, now: now, calendar: calendar)
        }
    }

    /// Request identifiers for one subscription's reminders. The bare base id
    /// is included because earlier builds scheduled a single request
    /// under it, and those must still be cancelled.
    nonisolated static func requestIdentifiers(base: String) -> [String] {
        [base] + (0..<remindersPerSubscription).map { "\(base).\($0)" }
    }

    /// Requests notification permission. Safe to call repeatedly.
    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            // Authorization failures are non-fatal: the subscription is still
            // saved, the user just won't get a local reminder.
            return false
        }
    }

    /// Whether reminders would actually fire. `false` only when the user has
    /// explicitly denied permission — `.notDetermined` returns `true` so we
    /// don't nag before the first save has even asked.
    func remindersEnabled() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus != .denied
    }

    /// Schedules local reminders for `subscription`'s next few renewals and
    /// stores the base request identifier on the model so they can be
    /// cancelled or replaced.
    func scheduleRenewalReminder(for subscription: Subscription) async {
        let center = UNUserNotificationCenter.current()

        // Replace any existing reminders for this subscription.
        if let existing = subscription.notificationIdentifier {
            center.removePendingNotificationRequests(withIdentifiers: Self.requestIdentifiers(base: existing))
        }

        let content = UNMutableNotificationContent()
        content.title = "Upcoming renewal"
        content.body = "\(subscription.name) renews soon (\(subscription.formattedPrice)). Cancel it now if you don't need it."
        content.sound = .default

        let base = subscription.id.uuidString
        let fireDates = Self.fireDates(
            for: subscription.renewalDate,
            cycle: subscription.billingCycle,
            daysBefore: subscription.reminderDaysBefore
        )

        var scheduledAny = false
        for (index, fireDate) in fireDates.enumerated() {
            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: fireDate
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(
                identifier: "\(base).\(index)", content: content, trigger: trigger
            )
            do {
                try await center.add(request)
                scheduledAny = true
            } catch {
                // Non-fatal: keep the saved subscription even if scheduling failed.
            }
        }
        if scheduledAny {
            subscription.notificationIdentifier = base
        }
    }

    /// Cancels a previously scheduled reminder.
    func cancelReminder(for subscription: Subscription) {
        guard let identifier = subscription.notificationIdentifier else { return }
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: Self.requestIdentifiers(base: identifier))
        subscription.notificationIdentifier = nil
    }
}
