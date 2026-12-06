import Foundation

/// The numbers the app and firestore.rules agree on.
nonisolated enum TableRules {
    static let minMinutes = 15
    static let maxMinutes = 240
    static let quickMinutes = [25, 45, 60, 90]
    static let goalMax = 80
    static let noteMax = 80
    static let tableNameMax = 30
    /// A table seats 6, so 5 can be invited when it's made.
    static let tableMax = 6
    /// How often a phone says "still here". The rules refuse anything faster than about 2 minutes.
    static let heartbeatSeconds: TimeInterval = 150
    /// A beat this recent (or a seat just taken) counts as "here now".
    static let hereWindow: TimeInterval = 420
    static let endEarlyWait = 30
    static let usernameRange = 3...20

    /// Whole UTC days since 1970, the same day boundary the rules use.
    static func utcDay(_ d: Date = .now) -> Int { Int(d.timeIntervalSince1970 / 86400) }
    /// Monday-based week number, matching the rules (1 Jan 1970 was a Thursday).
    static func weekNo(day: Int) -> Int { (day + 3) / 7 }
    static func weekStart(_ d: Date = .now) -> Date { Date(timeIntervalSince1970: TimeInterval((weekNo(day: utcDay(d)) * 7 - 3) * 86400)) }

    static func cleanUsername(_ raw: String) -> String? {
        let u = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard usernameRange.contains(u.count),
              u.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == ".") })
        else { return nil }
        return u
    }
}
