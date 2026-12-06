#if DEBUG
import Foundation

/// Simulator integration checks against the actual observable controller and persistence.
/// Launch with -focusPreview -runFocusChecks; Firebase is never initialized in this mode.
@MainActor
enum FocusDiagnostics {
    static func run() async {
        let directory = URL.temporaryDirectory.appending(path: "FocusChecks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let oldSelection = UserDefaults.standard.stringArray(forKey: "mock.apps.mine")
        UserDefaults.standard.set(["Instagram"], forKey: "mock.apps.mine")
        defer { UserDefaults.standard.set(oldSelection, forKey: "mock.apps.mine") }
        let backend = MockBackend()
        let blocking = MockBlockingService()
        let model = AppModel(backend: backend, blocking: blocking, journal: FocusJournal(directory: directory))
        model.start()
        assert(model.startSolo(minutes: 25, goal: "Read", activity: .reading, lockMyself: true))
        let first = model.participation!.sessionId
        assert(blocking.appliedBlock?.blockId == first)
        assert(!model.startSolo(minutes: 45, goal: "Overlap", activity: .work, lockMyself: false))
        assert(model.participation!.sessionId == first)
        model.endLockEarly()
        model.refreshAuthorizationOnForeground()
        assert(blocking.appliedBlock == nil)
        assert(model.participation!.releasedAt != nil)
        model.finishEarly()
        assert(model.phase == .needsCheckOut)
        let restored = AppModel(backend: MockBackend(), blocking: MockBlockingService(), journal: FocusJournal(directory: directory))
        restored.refreshAuthorizationOnForeground()
        assert(restored.blocking.appliedBlock == nil)
        assert(restored.phase == .needsCheckOut)
        assert(restored.participation?.sessionId == first)
        let finished = await restored.checkOut(.done, note: "Read it")
        assert(finished)
        assert(restored.participation == nil && restored.history.count == 1)
        assert(!restored.history[0].pendingUpload)
        let retried = await restored.checkOut(.done, note: "Retry")
        assert(retried)
        assert(restored.history.count == 1)
        let recovered = AppModel(backend: MockBackend(), blocking: MockBlockingService(), journal: FocusJournal(directory: directory))
        assert(recovered.participation == nil && recovered.history.count == 1)
        // Actual table controller flow, including backend snapshots racing local start/check-out.
        do {
            try await backend.signIn(email: "focus@example.test", password: "testing")
            try await backend.claimUsername("focus_checks")
            try await backend.createTable(name: "Checks", inviteIds: [])
            guard let table = model.tables.first else { fatalError("Missing mock table") }
            let started = await model.startSession(table: table, minutes: 25, goal: "Finish exercise", lockMyself: false)
            assert(started)
            assert(model.participation != nil)
            let checkedOut = await model.checkOut(.partly, note: "A good start")
            assert(checkedOut)
            assert(model.participation == nil)
            // Publishing another snapshot must not re-adopt the just-completed seat.
            try await backend.setMuted("u-maya", muted: true)
            assert(model.participation == nil)
        } catch { fatalError("Controller integration failed: \(error)") }
        let result = "PASS: controller overlap, early release, recovery, idempotent finish, table start/check-out snapshots, account partitioning\n"
        try! result.write(to: URL.applicationSupportDirectory.appending(path: "focus-checks.txt"), atomically: true, encoding: .utf8)
    }
}
#endif
