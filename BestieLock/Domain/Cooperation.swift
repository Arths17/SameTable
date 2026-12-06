import Foundation

/// Shared promises use UTC periods so every device agrees, including offline replay.
nonisolated enum SharedPeriod {
    static func number(for cadence: CommitmentCadence, at date: Date) -> Int {
        switch cadence {
        case .once: return 0
        case .daily: return TableRules.utcDay(date)
        case .weekly: return TableRules.weekNo(day: TableRules.utcDay(date))
        }
    }
    static func label(_ cadence: CommitmentCadence) -> String {
        switch cadence {
        case .once: return "for this promise"
        case .daily: return "today (UTC)"
        case .weekly: return "this week (Monday, UTC)"
        }
    }
}

nonisolated struct CommitmentMember: Codable, Equatable, Identifiable, Sendable {
    var commitmentID: String
    var userID: String
    var joinedAt: Date
    var id: String { commitmentID + "_" + userID }
}

nonisolated struct CommitmentPeriod: Codable, Equatable, Identifiable, Sendable {
    var commitmentID: String
    var userID: String
    var period: Int
    var done: Int
    var partly: Int
    var notToday: Int
    var lastEntryID: String
    var id: String { commitmentID + "_" + userID + "_" + String(period) }
}

nonisolated struct CommitmentEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var groupID: String
    var commitmentID: String
    var userID: String
    var outcome: Outcome
    var occurredAt: Date
    var period: Int
    /// Self-reported; never used to authorize access, purchases or device restrictions.
    var minutes: Int
    /// Migration proof candidate only; not copied into public check-in data.
    var legacyUserID: String? = nil
}

nonisolated struct CooperationSnapshot: Codable, Equatable, Sendable {
    var commitments: [FocusCommitment] = []
    var members: [CommitmentMember] = []
    var periods: [CommitmentPeriod] = []
    var entries: [CommitmentEntry] = []
    var fetchedAt: Date = .distantPast
    var hasMore = false
    var nextCursor: String? = nil
    var historyLimited: Bool? = nil
    var nook: NookProgress? = nil

    func progress(_ commitment: FocusCommitment, userID: String, at date: Date) -> Int {
        let period = SharedPeriod.number(for: commitment.cadence, at: date)
        return min(commitment.target, periods.first { $0.commitmentID == commitment.id && $0.userID == userID && $0.period == period }?.done ?? 0)
    }
    func joined(_ commitmentID: String, userID: String) -> Bool {
        members.contains { $0.commitmentID == commitmentID && $0.userID == userID }
    }
    func weeklyEntries(at date: Date) -> [CommitmentEntry] {
        let start = TableRules.weekStart(date)
        return entries.filter { $0.occurredAt >= start && $0.occurredAt < start.addingTimeInterval(7 * 86400) }
    }
    func visible(to userID: String, blocked: Set<String>) -> Self {
        var copy = self
        copy.commitments.removeAll { !($0.audience ?? []).contains(userID) || blocked.contains($0.ownerID ?? "") }
        let ids = Set(copy.commitments.map(\.id))
        copy.members.removeAll { !ids.contains($0.commitmentID) || blocked.contains($0.userID) }
        copy.periods.removeAll { !ids.contains($0.commitmentID) || blocked.contains($0.userID) }
        copy.entries.removeAll { !ids.contains($0.commitmentID) || blocked.contains($0.userID) }
        return copy
    }
}

nonisolated enum CooperationAction: String, Codable, Sendable { case create, join, entry, decorate }

/// Durable, account-scoped intent. Client-generated IDs make retries idempotent.
nonisolated struct CooperationMutation: Codable, Equatable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    var action: CooperationAction
    var groupID: String
    var commitmentID: String
    var commitment: FocusCommitment? = nil
    var entry: CommitmentEntry? = nil
    var style: NookStyle? = nil
    var legacyUserID: String? = nil
    var attempts: Int = 0
    var problem: String? = nil
}
