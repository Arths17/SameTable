import Foundation

nonisolated enum NookDecoration: String, Codable, CaseIterable, Sendable { case rug, fern, bookshelf, window, pennant }
nonisolated enum NibAccessory: String, Codable, CaseIterable, Sendable { case none, scarf, glasses, flower }
nonisolated enum NookRoomTheme: String, Codable, CaseIterable, Sendable {
    case library, garden, afterHours
    var label: String { switch self { case .library: "Late-night library"; case .garden: "Botanical reading room"; case .afterHours: "After-hours stacks" } }
}

nonisolated enum NookReward: String, Codable, CaseIterable, Sendable {
    case rug, fern, bookshelf, window, pennant, scarf, glasses, flower, garden, afterHours
    var threshold: Int {
        switch self { case .rug: 1; case .fern, .scarf: 3; case .bookshelf, .glasses, .garden: 7; case .window, .flower, .afterHours: 14; case .pennant: 30 }
    }
    var label: String {
        switch self {
        case .rug: "A woven rug"; case .fern: "A patient little fern"; case .bookshelf: "A shelf of good books"
        case .window: "A window and warm lights"; case .pennant: "The well-kept promise pennant"
        case .scarf: "Nib's library scarf"; case .glasses: "Reading glasses"; case .flower: "A pressed-flower bookmark"
        case .garden: "Botanical reading room"; case .afterHours: "After-hours stacks"
        }
    }
    var story: String {
        switch self {
        case .rug: "Something soft under a table you keep returning to."
        case .fern: "Nobody has to water it. Nib is relieved."
        case .bookshelf: "For the chapters you've made room for."
        case .window: "A little more light for the long evenings."
        case .pennant: "A quiet reminder of what you've kept together."
        case .scarf: "The library is always a little chilly."
        case .glasses: "Nib insists they're for serious reading."
        case .flower: "A small souvenir from a good stretch of work."
        case .garden: "Green walls and a slower sort of afternoon."
        case .afterHours: "Deep green, warm wood and one last chapter."
        }
    }
}

nonisolated struct NookStyle: Codable, Equatable, Sendable {
    var theme: NookRoomTheme = .library
    var decorations: Set<NookDecoration> = []
    var accessory: NibAccessory = .none

    static func legacy(days: Int) -> Self {
        var items: Set<NookDecoration> = []
        if days >= 3 { items.insert(.rug) }
        if days >= 7 { items.insert(.fern) }
        if days >= 14 { items.insert(.bookshelf) }
        if days >= 30 { items.insert(.window) }
        return Self(decorations: items)
    }
    mutating func welcomeNewFurniture(from old: Set<NookReward>, to new: Set<NookReward>) {
        for decoration in NookDecoration.allCases {
            if let reward = NookReward(rawValue: decoration.rawValue), !old.contains(reward), new.contains(reward) {
                decorations.insert(decoration)
            }
        }
    }

    var rewards: Set<NookReward> {
        var result = Set(decorations.compactMap { NookReward(rawValue: $0.rawValue) })
        if let item = NookReward(rawValue: accessory.rawValue) { result.insert(item) }
        if let item = NookReward(rawValue: theme.rawValue) { result.insert(item) }
        return result
    }
    func allowed(by unlocked: Set<NookReward>) -> Bool { rewards.isSubset(of: unlocked) }
}

nonisolated struct NookProgress: Codable, Equatable, Sendable {
    var keptPromises: Int = 0
    var legacyDays: Int = 0
    var legacyUserID: String = ""
    var lastAwardID: String = ""
    var style = NookStyle()
    var updatedAt: Date = .distantPast
    var unlocked: Set<NookReward> { Set(NookReward.allCases.filter { $0.threshold <= max(keptPromises, legacyDays) }) }
}

/// A destination on a shelf, not a spendable currency or a streak.
nonisolated struct NookJourney: Equatable {
    let contributions: Int
    let unlocked: Set<NookReward>
    var next: [NookReward] {
        let waiting = NookReward.allCases.filter { !unlocked.contains($0) }
        guard let threshold = waiting.map(\.threshold).min() else { return [] }
        return waiting.filter { $0.threshold == threshold }
    }
    var remaining: Int { max(0, (next.first?.threshold ?? contributions) - contributions) }
}
