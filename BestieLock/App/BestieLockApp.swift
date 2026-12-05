import SwiftUI

@main
struct BestieLockApp: App {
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
        MockBackend()
    }

    private static func makeBlocking() -> BlockingService {
        MockBlockingService()
    }
}
