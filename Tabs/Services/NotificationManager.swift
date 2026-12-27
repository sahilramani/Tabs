//
//  NotificationManager.swift
//  Tabs
//
//  PRIVACY: Uses only `UNUserNotificationCenter`. Local notifications are
//  scheduled and delivered entirely by the OS on-device. No push tokens, no
//  remote server, no APNs registration.
//

import Foundation
import SwiftData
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

    /// One reminder to schedule, copied out of the model so nothing reads
    /// SwiftData across an `await`.
    struct PlannedReminder: Equatable {
        let identifier: String
        let fireDate: Date
        let body: String
    }

    /// iOS holds at most 64 pending requests per app. Stay under it so what
    /// gets dropped is this file's choice, not the system's.
    nonisolated static let pendingLimit = 60

    /// The furthest ahead any one subscription is scheduled: a year of monthly
    /// renewals without the app being opened.
    nonisolated static let occurrencesPerSubscription = 12

    /// `daysBefore` days ahead of the renewal.
    nonisolated static func fireDate(
        for renewalDate: Date, daysBefore: Int, calendar: Calendar = .current
    ) -> Date {
        calendar.date(byAdding: .day, value: -daysBefore, to: renewalDate) ?? renewalDate
    }

    /// The reminders to have pending. Every subscription's next reminder comes
    /// first, then the soonest of the rest until `limit`. A reminder whose
    /// moment has passed is skipped, so opening the app never fires one.
    static func plan(
        for subscriptions: [Subscription],
        limit: Int = pendingLimit,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [PlannedReminder] {
        var candidates: [(occurrence: Int, reminder: PlannedReminder)] = []
        for subscription in subscriptions where subscription.isActive {
            let base = subscription.id.uuidString
            let body = "\(subscription.name) renews soon (\(subscription.formattedPrice)). Cancel it now if you don't need it."
            // Two spare: a weekly renewal with a 7-day lead can have its first
            // reminders already behind it.
            let fireDates = subscription
                .upcomingRenewals(count: occurrencesPerSubscription + 2, calendar: calendar)
                .map { fireDate(for: $0, daysBefore: subscription.reminderDaysBefore, calendar: calendar) }
                .filter { now < $0 }
                .prefix(occurrencesPerSubscription)
            for (index, date) in fireDates.enumerated() {
                candidates.append((index, PlannedReminder(
                    identifier: "\(base).\(index)", fireDate: date, body: body
                )))
            }
        }
        let ordered = candidates.sorted { a, b in
            let aFirst = a.occurrence == 0, bFirst = b.occurrence == 0
            if aFirst != bFirst { return aFirst }
            return a.reminder.fireDate < b.reminder.fireDate
        }
        return ordered.prefix(limit).map(\.reminder)
    }

    /// Every identifier one subscription can have pending, including the bare
    /// id that builds up to 0.3.0 used.
    nonisolated static func requestIdentifiers(base: String) -> [String] {
        [base] + (0..<occurrencesPerSubscription).map { "\(base).\($0)" }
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

    /// Bumped by every change, so a refresh suspended mid-way notices its plan
    /// is out of date and starts over.
    private var generation = 0
    private var isRefreshing = false

    /// Makes the pending requests match the plan for every active
    /// subscription in `context`. Calls that overlap collapse into one pass.
    func refreshReminders(in context: ModelContext) async {
        generation += 1
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let center = UNUserNotificationCenter.current()
        var completed: Int
        repeat {
            completed = generation
            // A failed read must not look like an empty list and clear everything.
            guard let subscriptions = try? context.fetch(FetchDescriptor<Subscription>()) else { return }
            let planned = Self.plan(for: subscriptions)

            let wanted = Set(planned.map(\.identifier))
            let pending = await center.pendingNotificationRequests().map(\.identifier)
            center.removePendingNotificationRequests(withIdentifiers: pending.filter { !wanted.contains($0) })

            for reminder in planned {
                guard completed == generation else { break }
                let content = UNMutableNotificationContent()
                content.title = "Upcoming renewal"
                content.body = reminder.body
                content.sound = .default
                let components = Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute], from: reminder.fireDate
                )
                // Non-fatal: adding fails while permission is denied, and the
                // next refresh tries again.
                try? await center.add(UNNotificationRequest(
                    identifier: reminder.identifier,
                    content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                ))
            }
        } while completed != generation
    }

    /// Re-plans after `subscription` was added or changed.
    func scheduleRenewalReminder(for subscription: Subscription) async {
        guard let context = subscription.modelContext else { return }
        await refreshReminders(in: context)
    }

    /// Cancels every pending reminder for `subscription`.
    func cancelReminder(for subscription: Subscription) {
        generation += 1
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: Self.requestIdentifiers(base: subscription.id.uuidString))
    }
}
