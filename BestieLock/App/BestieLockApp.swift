import SwiftUI
#if canImport(FirebaseCore)
import FirebaseCore
#endif

@main
struct BestieLockApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let backend: BackendService = Self.makeBackend()
        let blocking: BlockingService = Self.makeBlocking()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-focusPreview") {
            let previewFolder = ProcessInfo.processInfo.arguments.contains("-previewArrival") ? "ArrivalPreview" : "FocusPreview"
            let journal = FocusJournal(directory: URL.applicationSupportDirectory.appending(path: previewFolder))
            let preview = AppModel(backend: backend, blocking: blocking, journal: journal)
            preview.guestAccess = true
            if ProcessInfo.processInfo.arguments.contains("-previewArrival"), preview.history.isEmpty {
                try? journal.update { state in
                    for index in 0..<3 {
                        let start = Date.now.addingTimeInterval(Double(-3 + index) * 1800)
                        try state.begin(Participation(tableId: "", tableName: "Your nook", sessionId: "arrival-\(index)", goal: "Make a little room to read",
                            joinedAt: start, startedAt: start, plannedMinutes: 25, lockedMyself: false, activity: .reading))
                        try state.finish(.done, note: "", at: start.addingTimeInterval(1500))
                    }
                }
            }
            if ProcessInfo.processInfo.arguments.contains("-previewSession"), preview.participation == nil {
                _ = preview.startSolo(minutes: 25, goal: "Finish chapter three", activity: .reading, lockMyself: false)
                preview.revealStudy()
            }
            _model = State(initialValue: preview)
            return
        }
        #endif
        _model = State(initialValue: AppModel(backend: backend, blocking: blocking))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.green)
                .onAppear { model.start() }
                #if DEBUG
                .task {
                    if ProcessInfo.processInfo.arguments.contains("-runFocusChecks") { await FocusDiagnostics.run() }
                }
                #endif
                .onOpenURL { model.handle(url: $0) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.refreshAuthorizationOnForeground() }
                }
        }
    }

    private static func makeBackend() -> BackendService {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-focusPreview") || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            let backend = MockBackend()
            if ProcessInfo.processInfo.arguments.contains("-previewCooperation") { backend.seedCooperationPreview() }
            return backend
        }
        #endif
        #if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseFirestore)
        // FirebaseApp.configure() runs in AppDelegate, which is created before this scene, but be safe:
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        FirebaseBackend.useEmulatorIfAsked()
        return FirebaseBackend()
        #else
        return MockBackend()
        #endif
    }

    private static func makeBlocking() -> BlockingService {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-focusPreview") { return MockBlockingService() }
        #endif
        // The Simulator can't do Screen Time, so it always uses the pretend service. Real devices use the real one.
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
        if AppConfig.useRealBlocking { return ScreenTimeBlockingService() }
        #endif
        return MockBlockingService()
    }
}
