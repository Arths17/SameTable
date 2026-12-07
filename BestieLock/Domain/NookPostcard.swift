import Foundation

/// The export schema is intentionally unable to accept names, identifiers, goals, notes or other members' activity.
nonisolated struct PostcardWeek: Codable, Equatable, Sendable {
    var finished: Int
    var minutes: Int
    init(finished: Int, minutes: Int) { self.finished = max(0, finished); self.minutes = max(0, minutes) }
}
nonisolated struct NookPostcard: Codable, Equatable, Sendable {
    var style: NookStyle
    var week: PostcardWeek?
    static func make(style: NookStyle, personalWeek: PostcardWeek?, includePersonalProgress: Bool = false) -> Self {
        Self(style: style, week: includePersonalProgress ? personalWeek : nil)
    }
}
