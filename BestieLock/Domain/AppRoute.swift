import Foundation

nonisolated enum AppRoute: Equatable, Identifiable {
    var id: String { url.absoluteString }
    case home, focus(Int), resume, friend(String), table(String)
    static func parse(_ url: URL) -> Self? {
        guard url.absoluteString.count <= 512, url.scheme?.lowercased() == "sametable", url.user == nil, url.password == nil,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false), components.fragment == nil, components.port == nil else { return nil }
        let query = components.queryItems ?? []
        guard Set(query.map(\.name)).count == query.count else { return nil }
        switch url.host?.lowercased() {
        case "home": return query.isEmpty && url.path.isEmpty ? .home : nil
        case "focus":
            guard url.path.isEmpty, query.allSatisfy({ $0.name == "minutes" }), let minutes = Int(query.first?.value ?? "25"), (15...240).contains(minutes) else { return nil }
            return .focus(minutes)
        case "resume": return query.isEmpty && url.path.isEmpty ? .resume : nil
        case "invite":
            guard url.path.isEmpty, query.count == 1, query[0].name == "code", let code = query[0].value?.uppercased(), code.range(of: "^TBL-[A-HJ-NP-Z2-9]{4}$", options: .regularExpression) != nil else { return nil }
            return .friend(code)
        case "table":
            let id = String(url.path.dropFirst())
            guard query.isEmpty, id.range(of: "^[A-Za-z0-9_-]{1,128}$", options: .regularExpression) != nil else { return nil }
            return .table(id)
        default: return nil
        }
    }
    var url: URL {
        var value = URLComponents(); value.scheme = "sametable"
        switch self {
        case .home: value.host = "home"
        case .resume: value.host = "resume"
        case .focus(let minutes): value.host = "focus"; value.queryItems = [URLQueryItem(name: "minutes", value: String(minutes))]
        case .friend(let code): value.host = "invite"; value.queryItems = [URLQueryItem(name: "code", value: code)]
        case .table(let id): value.host = "table"; value.path = "/" + id
        }
        return value.url!
    }
}
