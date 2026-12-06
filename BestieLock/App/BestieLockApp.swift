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
        _model = State(initialValue: AppModel(backend: backend, blocking: blocking))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.latch)
                .onAppear { model.start() }
                .onOpenURL { model.handle(url: $0) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.refreshAuthorizationOnForeground() }
                }
        }
    }

    private static func makeBackend() -> BackendService {
        #if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseFirestore)
        // FirebaseApp.configure() runs in AppDelegate, which is created before this scene, but be safe:
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        FirebaseBackend.useEmulatorIfAsked()
        let backend = FirebaseBackend()
        AppDelegate.onPushToken = { [weak backend] in backend?.registerDevice(token: $0) }
        return backend
        #else
        return MockBackend()
        #endif
    }

    private static func makeBlocking() -> BlockingService {
        // The Simulator can't do Screen Time, so it always uses the pretend service. Real devices use the real one.
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
        if AppConfig.useRealBlocking { return ScreenTimeBlockingService() }
        #endif
        return MockBlockingService()
    }
}
