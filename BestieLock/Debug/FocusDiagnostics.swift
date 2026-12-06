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
        do {
            try restored.journal.update { try $0.addCommitment(title: "Read daily", activity: .reading, cadence: .daily, target: 1) }
            let commitment = restored.commitments[0]
            assert(restored.startSolo(minutes: 25, goal: commitment.title, activity: .reading, lockMyself: false, commitmentID: commitment.id))
            restored.finishEarly()
            let kept = await restored.checkOut(.done, note: "")
            assert(kept && commitment.progress(in: restored.history) == 1)
            restored.archiveCommitment(commitment.id, archived: true)
            assert(restored.commitments.isEmpty && restored.history.count == 2)
        } catch { fatalError("Commitment integration failed: \(error)") }
        // Actual table controller flow, including backend snapshots racing local start/check-out.
        do {
            try await backend.signIn(email: "focus@example.test", password: "testing")
            try await backend.claimUsername("focus_checks")
            try await backend.createTable(name: "Checks", inviteIds: [])
            guard let table = model.tables.first else { fatalError("Missing mock table") }
            let started = await model.startSession(table: table, minutes: 25, goal: "Finish exercise", lockMyself: true)
            assert(started)
            assert(model.participation != nil)
            let localSession = model.participation!.sessionId
            try await backend.closeTable(tableId: table.id)
            assert(model.phase == .studying && blocking.appliedBlock?.blockId == localSession,
                   "A table host cannot end another device's local focus restrictions")
            backend.simulateOfflineCheckOut = true
            let checkedOut = await model.checkOut(.partly, note: "A good start")
            assert(checkedOut)
            assert(model.participation == nil)
            // Publishing another snapshot must not re-adopt the just-completed seat.
            try await backend.setMuted("u-maya", muted: true)
            assert(model.participation == nil)
            // Give each controller-owned sync task a chance to run, simulating repeated foreground retries.
            for _ in 0..<4 {
                try await Task.sleep(for: .milliseconds(20))
                model.syncHistory()
            }
            try await Task.sleep(for: .milliseconds(20))
            assert(model.history[0].pendingUpload && model.history[0].uploadAttempts == 3)
            let retryJournal = FocusJournal(directory: directory)
            try retryJournal.load(owner: model.journal.owner)
            assert(retryJournal.state.history[0].uploadAttempts == 3, "Retry budget must survive relaunch")
            backend.simulateOfflineCheckOut = false
            model.syncHistory(manual: true)
            try await Task.sleep(for: .milliseconds(20))
            assert(!model.history[0].pendingUpload, "An explicit retry can share a durably saved answer")
        } catch { fatalError("Controller integration failed: \(error)") }
        let result = "PASS: controller overlap, early release, recovery, idempotent finish, table start/check-out snapshots, host closure isolation, account partitioning, personal commitments, offline queue and persistent retry cap\n"
        try! result.write(to: URL.applicationSupportDirectory.appending(path: "focus-checks.txt"), atomically: true, encoding: .utf8)
    }
}
#endif
