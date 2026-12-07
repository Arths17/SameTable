import AppIntents

@available(iOS 18.0, *)
struct ChooseFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Choose a focus session"
    static let description = IntentDescription("Open SameTable to choose one thing and review a session. Blocking always stays your choice.")
    static let openAppWhenRun = true
    @Parameter(title: "Minutes", default: 25) var minutes: Int
    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(AppRoute.focus(min(240, max(15, minutes))).url))
    }
}
@available(iOS 18.0, *)
struct OpenNookIntent: AppIntent {
    static let title: LocalizedStringResource = "Open my SameTable nook"
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult & OpensIntent { .result(opensIntent: OpenURLIntent(AppRoute.resume.url)) }
}
@available(iOS 18.0, *)
struct FocusShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ChooseFocusIntent(), phrases: ["Choose a focus session in \(.applicationName)"], shortTitle: "Choose focus", systemImageName: "book.closed")
        AppShortcut(intent: OpenNookIntent(), phrases: ["Open my nook in \(.applicationName)"], shortTitle: "Open my nook", systemImageName: "chair.lounge")
    }
}
