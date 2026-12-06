import Foundation

nonisolated enum FocusActivity: String, Codable, CaseIterable, Sendable {
    case study = "Studying", reading = "Reading", homework = "Homework", work = "Work", project = "Personal project"
}

/// Missing optional fields decode older table sessions without changing server data.
nonisolated struct Participation: Codable, Equatable, Sendable {
    var tableId: String
    var tableName: String
    var sessionId: String
    var goal: String
    var joinedAt: Date
    var startedAt: Date
    var plannedMinutes: Int
    var lockedMyself: Bool
    var activity: FocusActivity? = nil
    var releasedAt: Date? = nil
    var finishedAt: Date? = nil
    var isSolo: Bool { tableId.isEmpty }
    var endsAt: Date { startedAt.addingTimeInterval(TimeInterval(plannedMinutes * 60)) }
    func elapsedMinutes(at date: Date) -> Int {
        max(0, Int(min(finishedAt ?? date, endsAt).timeIntervalSince(joinedAt) / 60))
    }
    func shouldShield(at date: Date) -> Bool {
        lockedMyself && releasedAt == nil && finishedAt == nil && date < endsAt
    }
}

nonisolated struct FocusRecord: Codable, Equatable, Identifiable, Sendable {
    var session: Participation
    var outcome: Outcome
    var note: String
    var completedAt: Date
    var pendingUpload: Bool
    var id: String { session.sessionId }
    var minutes: Int { session.elapsedMinutes(at: completedAt) }
}

/// One atomic journal per identity. No Screen Time tokens or birth years here.
nonisolated struct FocusState: Codable, Equatable, Sendable {
    var active: Participation?
    var history: [FocusRecord] = []

    mutating func begin(_ session: Participation) throws {
        guard active == nil else { throw FocusStateError.alreadyFocusing }
        guard (TableRules.minMinutes...TableRules.maxMinutes).contains(session.plannedMinutes),
              !session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              session.goal.count <= TableRules.goalMax else { throw FocusStateError.invalidSession }
        active = session
    }

    mutating func finish(_ outcome: Outcome, note: String, at date: Date) throws {
        guard let p = active, outcome != .pending else { throw FocusStateError.invalidSession }
        if !history.contains(where: { $0.id == p.sessionId }) {
            history.insert(FocusRecord(session: p, outcome: outcome, note: String(note.prefix(TableRules.noteMax)),
                                       completedAt: date, pendingUpload: !p.isSolo), at: 0)
        }
        active = nil
    }

    /// Permanent personal nook progress; missing a day never takes a decoration away.
    var completedGoals: Int { history.filter { $0.outcome == .done }.count }
    var nookLevel: Int {
        let n = completedGoals
        return n >= 30 ? 4 : n >= 14 ? 3 : n >= 7 ? 2 : n >= 3 ? 1 : 0
    }
}

nonisolated enum FocusStateError: LocalizedError {
    case alreadyFocusing, invalidSession
    var errorDescription: String? {
        switch self {
        case .alreadyFocusing: return "Finish your current session first. Your chair is still here."
        case .invalidSession: return "Choose a goal and 15 minutes to 4 hours."
        }
    }
}

/// Writes a complete replacement before updating memory. Failed writes leave the previous state intact.
nonisolated enum FocusPersistence {
    static func read(from url: URL) throws -> FocusState {
        guard FileManager.default.fileExists(atPath: url.path) else { return FocusState() }
        return try JSONDecoder().decode(FocusState.self, from: Data(contentsOf: url))
    }
    static func write(_ state: FocusState, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(state)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}
