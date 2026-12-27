//
//  NotificationManager.swift
//  Tabs
//
//  PRIVACY: Uses only `UNUserNotificationCenter`. Local notifications are
//  scheduled and delivered entirely by the OS on-device. No push tokens, no
//  remote server, no APNs registration.
//

import Foundation
import Observation
import SwiftData
import UserNotifications

/// The parts of `UNUserNotificationCenter` that reminders use, so that tests
/// can stand in for it.
@MainActor
protocol ReminderCenter {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func pendingIdentifiers() async -> [String]
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: ReminderCenter {
    func authorizationStatus() async -> UNAuthorizationStatus {
        await notificationSettings().authorizationStatus
    }

    func pendingIdentifiers() async -> [String] {
        await pendingNotificationRequests().map(\.identifier)
    }
}

/// Schedules on-device reminders before a subscription renews.
///
/// `@MainActor`-isolated so the `Subscription` SwiftData model (which is not
/// `Sendable` and is bound to the main actor) is never passed across an actor
/// boundary — this keeps the type clean under strict concurrency checking.
/// `UNUserNotificationCenter`'s own `async` calls offload their work internally,
/// so main-actor isolation here costs nothing.
@MainActor
@Observable
final class NotificationManager {

    static let shared = NotificationManager()

    private let center: any ReminderCenter
    /// How long to wait before trying refused reminders again.
    private let retryDelay: Duration

    init(center: any ReminderCenter = UNUserNotificationCenter.current(), retryDelay: Duration = .seconds(1)) {
        self.center = center
        self.retryDelay = retryDelay
    }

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

    /// Nine in the morning, `daysBefore` days ahead of the renewal. The time of
    /// `renewalDate` is only when the user happened to enter it.
    nonisolated static func fireDate(
        for renewalDate: Date, daysBefore: Int, calendar: Calendar = .current
    ) -> Date {
        let day = calendar.date(byAdding: .day, value: -daysBefore, to: renewalDate) ?? renewalDate
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    nonisolated private static func message(for name: String, price: String, daysBefore: Int) -> String {
        let when = switch daysBefore {
        case 0: "today"
        case 1: "tomorrow"
        default: "in \(daysBefore) days"
        }
        return "\(name) renews \(when) (\(price)). Cancel it now if you don't need it."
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
            let body = message(
                for: subscription.name, price: subscription.formattedPrice,
                daysBefore: subscription.reminderDaysBefore
            )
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

    /// Whether saved subscriptions go without reminders: the user turned
    /// notifications down, or iOS refuses the requests. `false` before the
    /// first save has asked, so nothing nags until then.
    private(set) var areRemindersOff = false

    /// Requests notification permission. Safe to call repeatedly: iOS only
    /// asks the user the first time.
    @discardableResult
    func requestAuthorization(
        options: UNAuthorizationOptions = [.alert, .sound, .badge]
    ) async -> Bool {
        let isAllowed = await ask(for: options)
        areRemindersOff = !isAllowed
        return isAllowed
    }

    /// Failures are non-fatal: the subscription is still saved, the user just
    /// won't get a local reminder.
    private func ask(for options: UNAuthorizationOptions) async -> Bool {
        (try? await center.requestAuthorization(options: options)) ?? false
    }

    /// Bumped by every change, so a refresh suspended mid-way notices its plan
    /// is out of date and starts over.
    private var generation = 0
    private var isRefreshing = false

    /// Makes the pending requests match the plan for every active
    /// subscription in `context`, and notes whether iOS took them. Calls that
    /// overlap collapse into one pass.
    func refreshReminders(in context: ModelContext) async {
        generation += 1
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var retries = 0
        while true {
            let current = generation
            // A failed read must not look like an empty list and clear everything.
            guard let subscriptions = try? context.fetch(FetchDescriptor<Subscription>()) else { return }
            let isAccepted = await schedule(Self.plan(for: subscriptions), for: current)
            let status = await center.authorizationStatus()
            if current != generation { continue }
            let isAllowed = status == .authorized || status == .provisional
            if !isAccepted, isAllowed, retries < 3, !Task.isCancelled {
                // iOS 27 can refuse reminders although they are allowed, most
                // of all right after the user said so. Asking again can get it
                // back in step, and shows nothing once there is an answer. The
                // next launch or return to Tabs tries again after that.
                retries += 1
                _ = await ask(for: status == .provisional ? [.alert, .provisional] : [.alert, .sound, .badge])
                try? await Task.sleep(for: retryDelay)
                continue
            }
            // Before iOS 27, requests are accepted even when none will fire.
            areRemindersOff = status == .denied || (!isAccepted && status != .notDetermined)
            return
        }
    }

    /// Makes the pending requests match `planned`, unless `generation` moves on
    /// first. Returns `false` if the system refused any.
    private func schedule(_ planned: [PlannedReminder], for current: Int) async -> Bool {
        let wanted = Set(planned.map(\.identifier))
        let pending = await center.pendingIdentifiers()
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { !wanted.contains($0) })

        var isAccepted = true
        for reminder in planned {
            guard current == generation else { break }
            let content = UNMutableNotificationContent()
            content.title = "Upcoming renewal"
            content.body = reminder.body
            content.sound = .default
            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: reminder.fireDate
            )
            do {
                try await center.add(UNNotificationRequest(
                    identifier: reminder.identifier,
                    content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                ))
            } catch {
                isAccepted = false
            }
        }
        return isAccepted
    }

    /// Re-plans after `subscription` was added or changed.
    func scheduleRenewalReminder(for subscription: Subscription) async {
        guard let context = subscription.modelContext else { return }
        await refreshReminders(in: context)
    }

    /// Cancels every pending reminder for `subscription`.
    func cancelReminder(for subscription: Subscription) {
        generation += 1
        center.removePendingNotificationRequests(
            withIdentifiers: Self.requestIdentifiers(base: subscription.id.uuidString)
        )
    }
}
