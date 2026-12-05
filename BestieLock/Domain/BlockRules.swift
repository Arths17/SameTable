import Foundation

/// The safety rules, as pure functions. The Mock backend, the Cloud Functions (re-implemented in TypeScript,
/// see functions/src/rules.ts) and the device-side expiry all follow these numbers.
nonisolated enum BlockRules {
    /// Handy picks. A timed lock can be any whole number of minutes from 1 up to a year.
    static let quickLockMinutes = [15, 30, 60, 120]
    static let maxLockMinutes = 525_600
    /// Handy picks for a break. A custom break can be 1 minute up to a day.
    static let breakChoices = [5, 15, 30]
    static let maxBreakMinutes = 1_440
    static let emergencyUnblocksPerDay = 2
    static let messageMaxLength = 80
    static let groupNameMaxLength = 30
    static let groupMaxMembers = 12
    static let usernameRange = 3...20

    enum Failure: Error, Equatable, LocalizedError {
        case notFriends
        case notAllowed
        case targetAlreadyBlocked
        case badDuration
        case messageTooLong
        case noEmergencyLeft
        case selfTarget
        case badBreak

        var errorDescription: String? {
            switch self {
            case .notFriends: return "You two aren't friends yet."
            case .notAllowed: return "They haven't said you can lock them."
            case .targetAlreadyBlocked: return "They're already locked."
            case .badDuration: return "Pick a time from 1 minute up to a year."
            case .messageTooLong: return "Keep it under \(BlockRules.messageMaxLength) characters."
            case .noEmergencyLeft: return "That's your \(BlockRules.emergencyUnblocksPerDay) for today."
            case .selfTarget: return "You can't lock yourself here."
            case .badBreak: return "A break can be 1 minute up to a day."
            }
        }
    }

    /// `.distantFuture` means "until the locker unlocks it": there is no expiry.
    static func expiry(start: Date, duration: BlockDuration) -> Date {
        switch duration {
        case .minutes(let m): return start.addingTimeInterval(TimeInterval(m * 60))
        case .untilUnlocked: return .distantFuture
        }
    }

    /// Validates a new block. `isAllowed` is "the target said I may lock them" (directly, or inside the group used).
    /// `targetHasLiveBlock` is "one active block per person".
    static func validateSend(
        senderId: String, targetId: String,
        areFriendsOrGroupmates: Bool, isAllowed: Bool,
        duration: BlockDuration, message: String?,
        targetHasLiveBlock: Bool
    ) throws {
        guard senderId != targetId else { throw Failure.selfTarget }
        guard areFriendsOrGroupmates else { throw Failure.notFriends }
        guard isAllowed else { throw Failure.notAllowed }
        if case .minutes(let m) = duration {
            guard (1...maxLockMinutes).contains(m) else { throw Failure.badDuration }
        }
        if let message, message.count > messageMaxLength { throw Failure.messageTooLong }
        guard !targetHasLiveBlock else { throw Failure.targetAlreadyBlocked }
    }

    static func validateBreak(minutes: Int) throws {
        guard (1...maxBreakMinutes).contains(minutes) else { throw Failure.badBreak }
    }

    static func validateEmergency(usedToday: Int) throws {
        guard usedToday < emergencyUnblocksPerDay else { throw Failure.noEmergencyLeft }
    }

    static func cleanUsername(_ raw: String) -> String? {
        let u = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard usernameRange.contains(u.count),
              u.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == ".") })
        else { return nil }
        return u
    }
}
