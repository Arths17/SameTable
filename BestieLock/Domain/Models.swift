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

/// Partnership between me and one friend. Both sides must agree before either can block instantly.
nonisolated struct Partnership: Codable, Hashable, Sendable {
    var iAgreed: Bool
    var theyAgreed: Bool
    /// Whether each side has chosen at least one app. The apps themselves never leave the device.
    var iChoseApps: Bool
    var theyChoseApps: Bool

    var isActive: Bool { iAgreed && theyAgreed }
}

nonisolated struct Friend: Identifiable, Codable, Hashable, Sendable {
    var profile: UserProfile
    var state: FriendshipState
    var muted: Bool = false
    var partnership: Partnership? = nil

    var id: String { profile.id }
    var isPartner: Bool { partnership?.isActive == true }
}

// MARK: - Blocks

nonisolated enum BlockDuration: Codable, Hashable, Sendable {
    case minutes(Int)
    case untilUnlocked

    var label: String {
        switch self {
        case .minutes(let m): return m == 60 ? "1 hour" : "\(m) min"
        case .untilUnlocked: return "until I unlock it"
        }
    }
}

nonisolated enum BlockStatus: String, Codable, Sendable { case active, ended }

nonisolated enum EndReason: String, Codable, Sendable {
    case expired
    case unlockedBySender
    case emergency
    case turnedOff
    case requestApproved
    case unpaired

    var label: String {
        switch self {
        case .expired: return "ran out"
        case .unlockedBySender: return "unlocked by sender"
        case .emergency: return "emergency unblock"
        case .turnedOff: return "blocking turned off"
        case .requestApproved: return "unlock request approved"
        case .unpaired: return "unpaired"
        }
    }
}

nonisolated struct Block: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let fromId: String
    let toId: String
    let duration: BlockDuration
    /// True when the sender is the receiver's agreed partner at send time.
    let isPartnerBlock: Bool
    let startedAt: Date
    /// Always set. For `.untilUnlocked` this is the 12 hour safety expiry.
    var expiresAt: Date
    let message: String?
    var status: BlockStatus
    var endedAt: Date? = nil
    var endReason: EndReason? = nil
    /// Set when the partner approved "unblock me for N minutes". The block resumes afterwards.
    var pausedUntil: Date? = nil

    /// Still running its course (it may be paused right now).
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
        case .minutes(let m): return "\(m) min"
        case .indefinitely: return "for good"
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
    var status: RequestStatus
    let createdAt: Date
}

// MARK: - Notifications between partners (activity feed)

nonisolated enum ActivityKind: String, Codable, Sendable {
    case emergencyUnblock
    case blockingTurnedOff
    case blockingTurnedOn
    case screenTimeRevoked
    case unpaired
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
    var blocks: [Block] = []            // blocks involving me, newest first
    var requests: [UnblockRequest] = [] // unblock requests involving me
    var activity: [Activity] = []       // events from partners about me
    var emergencyUsedToday: Int = 0
    var blockingEnabled: Bool = true
    var inviteCode: String = ""
}
