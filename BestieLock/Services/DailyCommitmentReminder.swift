import Foundation
import Observation

/// Shares cancellation/race handling with session reminders, with a separate preference and request.
@MainActor @Observable
final class DailyCommitmentReminder {
    let service: FocusReminderService
    private(set) var minutes: Int
    var time: Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
    }
    init(service: FocusReminderService? = nil) {
        self.service = service ?? .daily()
        minutes = min(1439, max(0, UserDefaults.standard.object(forKey: "focus.daily.minutes") as? Int ?? 18 * 60))
    }
    func setTime(_ date: Date, owner: String, hasCommitments: Bool) {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        minutes = (parts.hour ?? 18) * 60 + (parts.minute ?? 0)
        UserDefaults.standard.set(minutes, forKey: "focus.daily.minutes")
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
