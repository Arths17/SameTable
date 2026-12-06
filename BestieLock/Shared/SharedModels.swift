import Foundation

// Shared with the extensions (Monitor, Shield, ShieldAction). No SwiftUI, no app-only types in this folder.

/// Which apps to cover. One list: "my study apps", chosen on this phone and kept on this phone.
nonisolated enum SelectionScope: Hashable, Codable, Sendable {
    case mine
    var key: String { "mine" }
}

/// What the phone needs to put YOUR OWN lock up. No app tokens: those stay in the shared store, on this phone.
/// Only ever started, and ended, by the person who owns the phone.
nonisolated struct AppliedBlock: Equatable, Codable, Sendable {
    let blockId: String        // the session id
    let scope: SelectionScope
    let tableName: String
    /// When the session ends and the shield comes down by itself.
    let expiresAt: Date
    let goal: String?
    /// Only used for a short pause. Not used by SameTable's own lock.
    var pausedUntil: Date? = nil
}

/// Small settings the extensions need, kept in the App Group so every process sees the same values.
nonisolated enum SharedConfig {
    /// Must match the App Group in Xcode and on developer.apple.com (docs/setup.md, part 1).
    static let appGroup = "group.com.atharvranjan.offlimits"
}
