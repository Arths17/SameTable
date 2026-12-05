import Foundation

// Shared with the extensions (Monitor, Shield, ShieldAction, Notification). No SwiftUI, no app-only types in this folder.

nonisolated enum SelectionScope: Hashable, Codable, Sendable {
    /// Apps one person may lock (a friend, or a partner).
    case blocker(String)
    /// Apps any allowed member of one group may lock.
    case group(String)

    var key: String {
        switch self {
        case .blocker(let id): return "blocker-\(id)"
        case .group(let id): return "group-\(id)"
        }
    }
}

/// What a device needs to put a block up. No app tokens: those stay in the shared store, on this phone.
nonisolated struct AppliedBlock: Equatable, Codable, Sendable {
    let blockId: String
    let scope: SelectionScope
    let senderName: String
    let expiresAt: Date
    let message: String?
}

/// Small settings the extensions need, kept in the App Group so every process sees the same values.
nonisolated enum SharedConfig {
    /// Must match the App Group you create in Xcode and on developer.apple.com (docs/setup.md, part 1).
    static let appGroup = "group.com.atharvranjan.offlimits"
    /// Fallback if instant locking while the app is closed proves unreliable (docs/real-device-tests.md, test 1).
    /// true: a lock only goes up after the blocked person taps once to accept; after that only the blocker can lift it.
    static let tapToAccept = false
    /// The longest any block may run, whatever a push says. Same as BlockRules.untilUnlockedSafetyHours.
    static let hardCapSeconds: TimeInterval = 12 * 3600
}
