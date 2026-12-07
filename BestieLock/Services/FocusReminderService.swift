import Foundation
import Observation
#if canImport(UserNotifications)
import UserNotifications
#endif

nonisolated enum ReminderPermission { case notAsked, allowed, denied }

@MainActor
protocol ReminderDelivery: AnyObject {
    func permission() async -> ReminderPermission
    func requestPermission() async throws -> Bool
    func schedule(identifier: String, at date: Date) async throws
    func cancel(identifier: String)
}

/// One device-owned reminder. Never contains a goal, table name, friend or app selection.
@MainActor @Observable
final class FocusReminderService {
    private(set) var enabled: Bool
    private(set) var requesting = false
    private(set) var message: String?
    private let delivery: ReminderDelivery
    private let defaults: UserDefaults
    private let preferenceKey: String
    private var generation = 0
    private var preferenceGeneration = 0
    private var requestID: String?
    private var plan: Plan?
    private var contextOwner: String?
    private struct Plan: Equatable { var owner: String; var session: String; var end: Date }

    init(delivery: ReminderDelivery, defaults: UserDefaults = .standard, preferenceKey: String = "focus.reminders") {
        self.preferenceKey = preferenceKey
        self.delivery = delivery
        self.defaults = defaults
        enabled = defaults.bool(forKey: preferenceKey + ".enabled")
        requestID = defaults.string(forKey: preferenceKey + ".request")
    }

    static func live() -> FocusReminderService {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-focusPreview") {
            return FocusReminderService(delivery: PreviewReminderDelivery())
        }
        #endif
        #if canImport(UserNotifications)
        return FocusReminderService(delivery: AppleReminderDelivery())
        #else
        return FocusReminderService(delivery: PreviewReminderDelivery())
        #endif
    }

    static func daily() -> FocusReminderService {
        #if canImport(UserNotifications)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-focusPreview") {
            return FocusReminderService(delivery: PreviewReminderDelivery(), preferenceKey: "focus.daily")
        }
        #endif
        return FocusReminderService(delivery: AppleReminderDelivery(daily: true), preferenceKey: "focus.daily")
        #else
        return FocusReminderService(delivery: PreviewReminderDelivery(), preferenceKey: "focus.daily")
        #endif
    }

    func setEnabled(_ on: Bool, session: Participation?, owner: String) async {
        preferenceGeneration += 1
        let token = preferenceGeneration
        let contextGeneration = generation
        if !on {
            enabled = false
            defaults.set(false, forKey: preferenceKey + ".enabled")
            reconcile(session: nil, owner: owner, force: true)
            message = nil
            return
        }
        requesting = true
        defer { requesting = false }
        do {
            let allowed = try await delivery.requestPermission()
            guard token == preferenceGeneration else { return }
            enabled = allowed
            defaults.set(allowed, forKey: preferenceKey + ".enabled")
            message = allowed ? nil : "Reminders are off in iPhone Settings. Your focus timer still works."
            if !allowed { reconcile(session: nil, owner: contextOwner ?? owner, force: true) }
            else if contextGeneration == generation { reconcile(session: session, owner: owner, force: true) }
        } catch {
            guard token == preferenceGeneration else { return }
            message = "Couldn't turn on reminders. Your focus timer still works."
        }
    }

    func reconcile(session: Participation?, owner: String, force: Bool = false) {
        let desired: Plan?
        if enabled, let session, session.finishedAt == nil, session.endsAt > .now {
            desired = Plan(owner: owner, session: session.sessionId, end: session.endsAt)
        } else { desired = nil }
        guard force || contextOwner != owner || plan != desired || (desired == nil && requestID != nil) else { return }
        contextOwner = owner
        generation += 1
        let token = generation
        if let old = requestID { delivery.cancel(identifier: old) }
        requestID = nil
        defaults.removeObject(forKey: preferenceKey + ".request")
        plan = desired
        guard let desired else { return }
        let id = "sametable.focus." + UUID().uuidString
        requestID = id
        defaults.set(id, forKey: preferenceKey + ".request")
        Task { [weak self] in
            guard let self else { return }
            let permission = await self.delivery.permission()
            guard token == self.generation else { return }
            guard permission == .allowed else {
                self.enabled = false
                self.defaults.set(false, forKey: preferenceKey + ".enabled")
                self.message = "Reminders are off in iPhone Settings. Your focus timer still works."
                self.reconcile(session: nil, owner: owner, force: true)
                return
            }
            do {
                try await self.delivery.schedule(identifier: id, at: desired.end)
                // A stale asynchronous add must never restore a reminder after cancellation/account switch.
                if token != self.generation { self.delivery.cancel(identifier: id) }
            } catch {
                guard token == self.generation else { return }
                self.message = "Couldn't schedule the reminder. Your focus timer still works."
                self.reconcile(session: nil, owner: owner, force: true)
            }
        }
    }
}

@MainActor
final class PreviewReminderDelivery: ReminderDelivery {
    func permission() async -> ReminderPermission { .allowed }
    func requestPermission() async throws -> Bool { true }
    func schedule(identifier: String, at date: Date) async throws { }
    func cancel(identifier: String) { }
}

#if canImport(UserNotifications)
@MainActor
private final class AppleReminderDelivery: ReminderDelivery {
    private let center = UNUserNotificationCenter.current()
    private let daily: Bool
    init(daily: Bool = false) { self.daily = daily }
    func permission() async -> ReminderPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }
    func requestPermission() async throws -> Bool { try await center.requestAuthorization(options: [.alert, .sound]) }
    func schedule(identifier: String, at date: Date) async throws {
        guard date > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = daily ? "A little room for what matters" : "A little room to reflect"
        content.body = daily ? "Your nook is here when you need it. Choose one thing, at your own pace." : "Your focus timer has ended. Tell Nib how it went when you're ready."
        content.sound = .default
        var calendar = Calendar(identifier: .gregorian)
        if !daily { calendar.timeZone = TimeZone(secondsFromGMT: 0)! }
        var components = calendar.dateComponents(daily ? [.hour, .minute] : [.year, .month, .day, .hour, .minute, .second], from: date)
        if !daily { components.timeZone = calendar.timeZone }
        let request = UNNotificationRequest(identifier: identifier, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: daily))
        try await center.add(request)
    }
    func cancel(identifier: String) {
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}
#endif
