import Foundation

/// The entire widget-visible schema. Never add goals, people, tables, outcomes or account identifiers.
nonisolated struct FocusSurfaceState: Codable, Equatable, Sendable {
    var start: Date?
    var end: Date?
    static let privateDefault = Self()
    static func project(start: Date?, end: Date?, enabled: Bool, now: Date = .now) -> Self {
        guard enabled, let start, let end, end > now, start < end else { return .privateDefault }
        return Self(start: start, end: end)
    }
    var isActive: Bool { end.map { $0 > .now } ?? false }
}

nonisolated enum FocusSurfaceStore {
    static let group = "group.com.atharvranjan.offlimits"
    static let widgetKind = "SameTableFocus"
    private static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: "FocusSurface.json")
    }
    static func read() -> FocusSurfaceState {
        guard let url, let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(FocusSurfaceState.self, from: data) else { return .privateDefault }
        return value.isActive ? value : .privateDefault
    }
    static func write(_ value: FocusSurfaceState) throws {
        guard let url else { return } // Missing signing/App Group leaves the extension in its private default.
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
