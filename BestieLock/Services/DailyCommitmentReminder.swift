import Foundation
import Observation

/// Shares cancellation/race handling with session reminders, with a separate preference and request.
@MainActor @Observable
final class DailyCommitmentReminder {
    let service: FocusReminderService
    private(set) var time: Date
    init(service: FocusReminderService? = nil) {
        self.service = service ?? .daily()
        let minutes = UserDefaults.standard.object(forKey: "focus.daily.minutes") as? Int ?? 18 * 60
        time = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
    }
    func setTime(_ date: Date, owner: String, hasCommitments: Bool) {
        time = date
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        UserDefaults.standard.set((parts.hour ?? 18) * 60 + (parts.minute ?? 0), forKey: "focus.daily.minutes")
        reconcile(owner: owner, hasCommitments: hasCommitments, force: true)
    }
    func session(hasCommitments: Bool, now: Date = .now) -> Participation? {
        guard hasCommitments else { return nil }
        let match = Calendar.current.dateComponents([.hour, .minute], from: time)
        guard let next = Calendar.current.nextDate(after: now, matching: match, matchingPolicy: .nextTime) else { return nil }
        return Participation(tableId: "", tableName: "", sessionId: "daily", goal: "", joinedAt: next.addingTimeInterval(-900),
                             startedAt: next.addingTimeInterval(-900), plannedMinutes: 15, lockedMyself: false)
    }
    func reconcile(owner: String, hasCommitments: Bool, force: Bool = false) {
        service.reconcile(session: session(hasCommitments: hasCommitments), owner: owner, force: force)
    }
}
