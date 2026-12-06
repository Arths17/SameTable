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

/// A neutral age screen at sign-up. Asks for a birth year only, never says what the right answer is, never sends or stores the answer.
nonisolated enum AgeGate {
    enum Result: Equatable { case ok, tooYoung, invalid }
    static let minimumAge = 13
    /// Only a year is asked, so someone born in (this year - 13) may or may not be 13 yet. That year is treated as too young:
    /// it can never let a child in, at the cost of turning away some 13-year-olds. (Asking for the month too would fix that.)
    static func check(_ text: String, now: Date = .now, calendar: Calendar = .init(identifier: .gregorian)) -> Result {
        let year = calendar.component(.year, from: now)
        guard let born = Int(text.trimmingCharacters(in: .whitespaces)), (1900...year).contains(born) else { return .invalid }
        return born <= year - (minimumAge + 1) ? .ok : .tooYoung
    }
    /// Remembered only while the app is running, so trying again with another year right away doesn't work.
    /// Never written to disk or sent anywhere: we keep nothing about someone who is too young.
    nonisolated(unsafe) static var blockedThisRun = false
}
