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
    var commitmentID: String? = nil
    var commitmentGroupID: String? = nil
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
    var uploadAttempts: Int? = nil
    var id: String { session.sessionId }
    var minutes: Int { session.elapsedMinutes(at: completedAt) }
}

/// One atomic journal per identity. No Screen Time tokens or birth years here.
nonisolated struct FocusState: Codable, Equatable, Sendable {
    var active: Participation?
    var history: [FocusRecord] = []
    var commitments: [FocusCommitment]? = nil
    var cooperationCache: [String: CooperationSnapshot]? = nil
    var cooperationOutbox: [CooperationMutation]? = nil
    var personalStyle: NookStyle? = nil
    var personalUnlocked: Set<NookReward>? = nil
    var personalFinishedTotal: Int? = nil
    var reflection: FocusReflection? = nil

    var unlockedNookRewards: Set<NookReward> {
        Set(NookReward.allCases.filter { $0.threshold <= completedGoals }).union(personalUnlocked ?? [])
    }
    var nookStyle: NookStyle { personalStyle ?? .legacy(days: completedGoals) }

    mutating func decoratePersonally(_ style: NookStyle) throws {
        guard style.allowed(by: unlockedNookRewards) else { throw FocusStateError.invalidDecoration }
        personalUnlocked = unlockedNookRewards
        personalStyle = style
    }

    mutating func addCommitment(title: String, activity: FocusActivity, cadence: CommitmentCadence, target: Int, at date: Date = .now) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= TableRules.goalMax, (1...7).contains(target),
              (commitments ?? []).filter({ !$0.archived }).count < 20 else { throw FocusStateError.invalidCommitment }
        var items = commitments ?? []
        items.append(FocusCommitment(id: UUID().uuidString, title: title, activity: activity, cadence: cadence,
                                     target: target, createdAt: date, archived: false))
        commitments = items
    }

    mutating func begin(_ session: Participation) throws {
        guard active == nil else { throw FocusStateError.alreadyFocusing }
        guard (TableRules.minMinutes...TableRules.maxMinutes).contains(session.plannedMinutes),
              !session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              session.goal.count <= TableRules.goalMax else { throw FocusStateError.invalidSession }
        if let id = session.commitmentID {
            let available = session.commitmentGroupID.flatMap { cooperationCache?[$0]?.commitments } ?? commitments ?? []
            guard available.contains(where: { $0.id == id && !$0.archived }) else { throw FocusStateError.invalidCommitment }
        }
        active = session
    }

    mutating func finish(_ outcome: Outcome, note: String, at date: Date) throws {
        guard let p = active, outcome != .pending else { throw FocusStateError.invalidSession }
        let previousRewards = unlockedNookRewards
        let previousTotal = completedGoals
        var look = nookStyle
        let isNew = !history.contains(where: { $0.id == p.sessionId })
        if isNew {
            history.insert(FocusRecord(session: p, outcome: outcome, note: String(note.prefix(TableRules.noteMax)),
                                       completedAt: date, pendingUpload: !p.isSolo || p.commitmentGroupID != nil), at: 0)
        }
        personalFinishedTotal = previousTotal + (isNew && outcome == .done ? 1 : 0)
        personalUnlocked = unlockedNookRewards
        if isNew {
            reflection = FocusReflection(id: p.sessionId, outcome: outcome, minutes: p.elapsedMinutes(at: date),
                arrivals: (reflection?.arrivals ?? []).union(unlockedNookRewards.subtracting(previousRewards)))
        }
        look.welcomeNewFurniture(from: previousRewards, to: unlockedNookRewards)
        personalStyle = look
        active = nil
    }

    /// Permanent personal nook progress; missing a day never takes a decoration away.
    var completedGoals: Int {
        // Older versions retained the wardrobe when history was cleared, but not its total.
        // Carry forward at least the highest proven milestone rather than restarting the journey.
        max(history.filter { $0.outcome == .done }.count, personalFinishedTotal ?? 0,
            (personalUnlocked ?? []).map(\.threshold).max() ?? 0)
    }
    var nookLevel: Int {
        let n = completedGoals
        return n >= 30 ? 4 : n >= 14 ? 3 : n >= 7 ? 2 : n >= 3 ? 1 : 0
    }
}

nonisolated struct FocusReflection: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var outcome: Outcome
    var minutes: Int
    var arrivals: Set<NookReward>
    var title: String {
        switch outcome {
        case .done: "One thing, finished."
        case .partly: "A little further along."
        default: "Your place is still here."
        }
    }
    var message: String {
        switch outcome {
        case .done: "Nib saved a page for this one. What you finish leaves a little trace in your nook."
        case .partly: "You made room to try. Come back to the next small piece when you're ready."
        default: "A pause never takes anything away. Your room and everything you've earned stay yours."
        }
    }
}

nonisolated enum FocusStateError: LocalizedError {
    case alreadyFocusing, invalidSession, invalidCommitment, invalidDecoration
    var errorDescription: String? {
        switch self {
        case .alreadyFocusing: return "Finish your current session first. Your chair is still here."
        case .invalidSession: return "Choose a goal and 15 minutes to 4 hours."
        case .invalidDecoration: return "That decoration hasn't arrived on your shelf yet."
        case .invalidCommitment: return "Choose a short commitment and 1 to 7 goals. You can keep up to 20 active commitments."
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

nonisolated enum CommitmentCadence: String, Codable, CaseIterable, Sendable {
    case once = "One commitment", daily = "Every day", weekly = "Every week"
}

nonisolated struct FocusCommitment: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var activity: FocusActivity
    var cadence: CommitmentCadence
    var target: Int
    var createdAt: Date
    var archived: Bool
    var groupID: String? = nil
    var ownerID: String? = nil
    var audience: [String]? = nil

    var isShared: Bool { groupID != nil }

    func progress(in history: [FocusRecord], at date: Date = .now, timeZone: TimeZone = .current) -> Int {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        let interval: DateInterval?
        switch cadence {
        case .once: interval = nil
        case .daily: interval = calendar.dateInterval(of: .day, for: date)
        case .weekly: interval = calendar.dateInterval(of: .weekOfYear, for: date)
        }
        return min(target, history.filter { record in
            guard record.session.commitmentID == id, record.outcome == .done else { return false }
            let finished = min(record.session.finishedAt ?? record.completedAt, record.session.endsAt)
            guard finished >= createdAt else { return false }
            return interval.map { finished >= $0.start && finished < $0.end } ?? true
        }.count)
    }

    var periodLabel: String {
        switch cadence {
        case .once: return "toward your commitment"
        case .daily: return "today"
        case .weekly: return "this week"
        }
    }
}

nonisolated struct FocusWeekSummary: Equatable {
    var sessions: Int
    var finished: Int
    var partly: Int
    var minutes: Int

    static func make(history: [FocusRecord], at date: Date = .now, timeZone: TimeZone = .current) -> Self {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else {
            return Self(sessions: 0, finished: 0, partly: 0, minutes: 0)
        }
        let records = history.filter {
            let end = min($0.session.finishedAt ?? $0.completedAt, $0.session.endsAt)
            return end >= week.start && end < week.end
        }
        return Self(sessions: records.count, finished: records.filter { $0.outcome == .done }.count,
                    partly: records.filter { $0.outcome == .partly }.count, minutes: records.reduce(0) { $0 + $1.minutes })
    }
}
