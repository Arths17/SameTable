import Foundation

// MARK: - People

nonisolated struct UserProfile: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var username: String
    var displayName: String
}

nonisolated enum FriendshipState: String, Codable, Sendable {
    case incomingRequest, outgoingRequest, accepted
}

nonisolated struct Friend: Identifiable, Codable, Hashable, Sendable {
    var profile: UserProfile
    var state: FriendshipState
    var muted: Bool = false
    var id: String { profile.id }
}

// MARK: - Tables and sessions

nonisolated enum Outcome: String, Codable, Sendable, CaseIterable {
    case pending, done, partly, no
    /// What a friend reads on your seat.
    var label: String {
        switch self {
        case .pending: return "still at it"
        case .done: return "finished it"
        case .partly: return "got part of the way"
        case .no: return "not today"
        }
    }
}

/// One person's chair at a session. Self-reported: nobody checks it, and that's the point.
nonisolated struct Seat: Identifiable, Hashable, Sendable {
    let id: String               // user id
    var goal: String
    var joinedAt: Date
    var outcome: Outcome
    var note: String
    var lockedMyself: Bool
    var lastBeat: Date?
}

nonisolated struct LiveSession: Hashable, Sendable {
    let id: String
    let hostId: String
    let startedAt: Date
    let plannedMinutes: Int
    var seats: [Seat]
    var endsAt: Date { startedAt.addingTimeInterval(TimeInterval(plannedMinutes * 60)) }
    func isOpen(at now: Date) -> Bool { now < endsAt }
    func seat(of id: String) -> Seat? { seats.first { $0.id == id } }
}

nonisolated struct Streak: Hashable, Sendable {
    var days: Int
    var lastDay: Int            // whole UTC days since 1970
    var weekNo: Int
    var weekMinutes: Int
    var lastSessionId: String
    /// A streak that missed a whole day is over, even if the number is still stored.
    func current(today: Int) -> Int { lastDay >= today - 1 ? days : 0 }
}

nonisolated enum NoteKind: String, Codable, Sendable { case cheer, nudge }

/// A cheer or nudge. Messages only: they never change anything on your phone.
nonisolated struct Note: Identifiable, Hashable, Sendable {
    let id: String
    let kind: NoteKind
    let fromId: String
    let text: String
    let at: Date
}

nonisolated struct StudyTable: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var members: [UserProfile]       // everyone who joined, me included
    var invited: [UserProfile]
    var iAmInvited: Bool = false
    var live: LiveSession?
    var streaks: [String: Streak] = [:]
    var notes: [Note] = []           // sent to me, newest first
}

nonisolated struct RecapRow: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var sessions: Int
    var finished: Int
    var partly: Int
    var minutes: Int
}

nonisolated struct Recap: Hashable, Sendable {
    var weekStart: Date
    var sessions: Int
    var minutes: Int
    var rows: [RecapRow]
}

nonisolated enum ReportKind: String, Sendable { case member, message, goal }

nonisolated enum TimeLabel {
    /// 5 -> "5 min", 60 -> "1 h", 90 -> "1 h 30 min".
    static func minutes(_ m: Int) -> String {
        if m >= 60 { return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min" }
        return "\(m) min"
    }
}

// MARK: - Everything the UI needs, as one value

nonisolated struct Snapshot: Sendable {
    var me: UserProfile?
    var friends: [Friend] = []
    /// People I blocked. Their cheers, goals and seats are hidden from me, and they can't message me or ask to be friends.
    var blocked: [UserProfile] = []
    var tables: [StudyTable] = []
    var inviteCode: String = ""
    /// Signed in with Firebase Auth (may still be missing a profile).
    var signedIn: Bool = false
    /// Signed in, but the profile documents haven't been written yet (an account made halfway).
    var profileMissing: Bool = false
    /// Something went wrong finishing the account or loading data. Shown with a Retry button.
    var setupError: String?
}
