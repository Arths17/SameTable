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

/// Who may lock whom between two friends. Each side decides only about themselves.
/// The apps themselves never leave the device; only "I picked some" is shared.
nonisolated struct Permission: Codable, Hashable, Sendable {
    /// I said they may lock me.
    var iAllowThem: Bool
    /// They said I may lock them.
    var theyAllowMe: Bool
    var iChoseApps: Bool
    var theyChoseApps: Bool
}

nonisolated struct Friend: Identifiable, Codable, Hashable, Sendable {
    var profile: UserProfile
    var state: FriendshipState
    var muted: Bool = false
    var permission: Permission? = nil

    var id: String { profile.id }
    /// I can lock them (they said yes).
    var canLock: Bool { permission?.theyAllowMe == true }
    /// They can lock me (I said yes).
    var canLockMe: Bool { permission?.iAllowThem == true }
}

/// A group of friends. In a group, each member picks who in it may lock them.
nonisolated struct FriendGroup: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
    var members: [UserProfile]           // everyone who joined, me included
    var invited: [UserProfile]           // asked, not joined yet
    var iAmInvited: Bool = false         // I'm the one being asked
    var iAllow: Set<String> = []         // members who may lock me
    var allowMe: Set<String> = []        // members who said I may lock them
    var iChoseApps: Bool = false
}

nonisolated enum BlockDuration: Codable, Hashable, Sendable {
    case minutes(Int)
    case untilUnlocked

    var label: String {
        switch self {
        case .minutes(let m): return TimeLabel.minutes(m)
        case .untilUnlocked: return "until unlocked"
        }
    }
}

nonisolated enum TimeLabel {
    /// 5 -> "5 min", 60 -> "1 h", 90 -> "1 h 30 min", 2880 -> "2 days".
    static func minutes(_ m: Int) -> String {
        if m >= 1440 && m % 1440 == 0 { return m == 1440 ? "1 day" : "\(m / 1440) days" }
        if m >= 60 { return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min" }
        return "\(m) min"
    }
}

nonisolated enum BlockStatus: String, Codable, Sendable { case active, ended }

nonisolated enum EndReason: String, Codable, Sendable {
    case expired
    case unlockedBySender
    case emergency
    case turnedOff
    case requestApproved
    case withdrawn

    var label: String {
        switch self {
        case .expired: return "ran out"
        case .unlockedBySender: return "unlocked by sender"
        case .emergency: return "emergency unblock"
        case .turnedOff: return "blocking turned off"
        case .requestApproved: return "unlock request approved"
        case .withdrawn: return "permission taken back"
        }
    }
}

nonisolated struct Block: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let fromId: String
    let toId: String
    let duration: BlockDuration
    /// Set when the lock came through a group, so the right apps are used on the phone.
    let groupId: String?
    let startedAt: Date
    /// Always set. For `.untilUnlocked` this is the 12 hour safety expiry.
    var expiresAt: Date
    let message: String?
    var status: BlockStatus
    var endedAt: Date? = nil
    var endReason: EndReason? = nil
    /// Set when the locker approved "unlock me for N minutes". The lock resumes afterwards.
    var pausedUntil: Date? = nil   // = pausedAt (server time) + pauseMinutes

    /// Still running its course (it may be paused right now).
    var isIndefinite: Bool { duration == .untilUnlocked }
    func isRunning(at now: Date) -> Bool { status == .active && now < expiresAt }
    func isPaused(at now: Date) -> Bool { isRunning(at: now) && (pausedUntil ?? .distantPast) > now }
    /// Shields should be up right now.
    func isLive(at now: Date) -> Bool { isRunning(at: now) && !isPaused(at: now) }
    func remaining(at now: Date) -> TimeInterval { max(0, expiresAt.timeIntervalSince(now)) }
}

nonisolated enum UnblockAsk: Codable, Hashable, Sendable {
    case minutes(Int)
    case indefinitely

    var label: String {
        switch self {
        case .minutes(let m): return "a \(TimeLabel.minutes(m)) break"
        case .indefinitely: return "a full unlock"
        }
    }
}

nonisolated enum RequestStatus: String, Codable, Sendable { case pending, approved, declined }

nonisolated struct UnblockRequest: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let blockId: String
    let fromId: String   // the blocked person
    let toId: String     // the partner who blocked
    let ask: UnblockAsk
    /// A short note from the locked person ("exam is over at 3").
    let message: String?
    var status: RequestStatus
    let createdAt: Date
}

// MARK: - Notifications between partners (activity feed)

nonisolated enum ActivityKind: String, Codable, Sendable {
    case emergencyUnblock
    case blockingTurnedOff
    case blockingTurnedOn
    case screenTimeRevoked
    case withdrew
}

nonisolated struct Activity: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let actorId: String
    let toId: String
    let kind: ActivityKind
    let at: Date
}

// MARK: - Everything the UI needs, as one value

nonisolated struct Snapshot: Sendable {
    var me: UserProfile?
    var friends: [Friend] = []
    var groups: [FriendGroup] = []
    var blocks: [Block] = []            // blocks involving me, newest first
    var requests: [UnblockRequest] = [] // unblock requests involving me
    var activity: [Activity] = []       // events from partners about me
    var emergencyUsedToday: Int = 0
    var blockingEnabled: Bool = true
    var inviteCode: String = ""
    /// False until the first answer about blocks has arrived. Until then the phone must not drop a shield it can't judge.
    var blocksLoaded: Bool = false
    /// Signed in with Firebase Auth (may still be missing a profile).
    var signedIn: Bool = false
    /// Signed in, but the profile documents haven't been written yet (an account made halfway).
    var profileMissing: Bool = false
    /// Something went wrong finishing the account or loading data. Shown with a Retry button.
    var setupError: String?
}
