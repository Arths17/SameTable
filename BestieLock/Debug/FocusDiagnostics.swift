#if DEBUG
import Foundation
import SwiftUI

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
        let reminderSuite = "focus-reminder-checks-\(UUID().uuidString)"
        let reminderDefaults = UserDefaults(suiteName: reminderSuite)!
        defer { reminderDefaults.removePersistentDomain(forName: reminderSuite) }
        let reminderDelivery = DiagnosticsReminderDelivery()
        let reminders = FocusReminderService(delivery: reminderDelivery, defaults: reminderDefaults)
        await reminders.setEnabled(true, session: nil, owner: "guest")
        let backend = MockBackend()
        let blocking = MockBlockingService()
        let model = AppModel(backend: backend, blocking: blocking, journal: FocusJournal(directory: directory), reminders: reminders)
        model.start()
        model.handle(url: AppRoute.friend("TBL-ABCD").url)
        assert(model.route == .friend("TBL-ABCD") && model.participation == nil, "An invitation only prefills review")
        model.route = nil // The guest tab consumed navigation, then account setup replaces that tab.
        assert(model.pendingReviewedLink == .friend("TBL-ABCD"), "Keep the review through account/profile setup")
        model.handle(url: AppRoute.focus(45).url)
        assert(model.pendingReviewedLink == nil)
        assert(model.route == .focus(45) && model.participation == nil, "A shortcut cannot silently start focus or blocking")
        model.route = nil
        assert(model.startSolo(minutes: 25, goal: "Read", activity: .reading, lockMyself: true))
        assert(model.studyHidden, "Wait for setup dismissal before presenting the study cover")
        model.pendingReviewedLink = .table("reviewed-table")
        model.revealStudy()
        assert(model.studyHidden && model.pendingReviewedLink == nil, "Close the outer linked-table review first")
        model.revealStudy()
        assert(!model.studyHidden)
        model.studyHidden = true
        model.revealStudy()
        assert(model.studyHidden, "Closing an unrelated sheet must not reopen an existing study cover")
        model.studyHidden = false
        try! await Task.sleep(for: .milliseconds(20))
        assert(reminderDelivery.scheduled.count == 1)
        let first = model.participation!.sessionId
        assert(blocking.appliedBlock?.blockId == first)
        assert(!model.startSolo(minutes: 45, goal: "Overlap", activity: .work, lockMyself: false))
        assert(model.participation!.sessionId == first)
        model.endLockEarly()
        model.refreshAuthorizationOnForeground()
        assert(blocking.appliedBlock == nil)
        assert(model.participation!.releasedAt != nil)
        model.finishEarly()
        assert(reminderDelivery.scheduled.isEmpty)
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
        do {
            guard let table = model.tables.first, let uid = model.me?.id else { fatalError("Missing table") }
            backend.simulateOfflineCooperation = true
            assert(model.createSharedCommitment(title: "Read together, whenever", activity: .reading, cadence: .daily,
                                                target: 1, group: table.id, audience: [uid]))
            try await Task.sleep(for: .milliseconds(30))
            guard let promise = model.sharedCommitments.first else { fatalError("Missing pending shared promise") }
            assert(model.journal.state.cooperationOutbox?.count == 2)
            let disk = FocusJournal(directory: directory)
            try disk.load(owner: uid)
            assert(disk.state.cooperationOutbox?.count == 2, "Offline creation and participation must survive termination")
            assert(model.startSolo(minutes: 25, goal: "A private chapter goal", activity: .reading, lockMyself: false, commitmentID: promise.id))
            model.finishEarly()
            let saved = await model.checkOut(.done, note: "A private note")
            assert(saved && model.history[0].pendingUpload)
            backend.simulateOfflineCooperation = false
            model.syncHistory(manual: true)
            for _ in 0..<10 where model.history[0].pendingUpload { try await Task.sleep(for: .milliseconds(30)) }
            assert(!model.history[0].pendingUpload && (model.journal.state.cooperationOutbox ?? []).isEmpty)
            let shared = try await backend.cooperation(tableID: table.id, afterID: nil)
            assert(shared.progress(promise, userID: uid, at: .now) == 1)
            assert(shared.entries.count == 1, "Linked solo work must count once in its table")
            let entry = shared.entries[0]
            try await backend.recordCommitment(entry)
            let replayed = try await backend.cooperation(tableID: table.id, afterID: nil)
            assert(replayed.entries.count == 1)
            // Direct asynchronous participation also recovers offline without starting a timer.
            backend.simulateOfflineCooperation = true
            model.checkInShared(promise, outcome: .partly)
            try await Task.sleep(for: .milliseconds(30))
            assert(model.journal.state.cooperationOutbox?.last?.action == .entry)
            backend.simulateOfflineCooperation = false
            model.syncHistory(manual: true)
            for _ in 0..<10 where !(model.journal.state.cooperationOutbox ?? []).isEmpty { try await Task.sleep(for: .milliseconds(30)) }
            assert((model.journal.state.cooperationOutbox ?? []).isEmpty)
            let progress = try await backend.cooperation(tableID: table.id, afterID: nil)
            assert(progress.nook?.keptPromises == 1, "A kept promise earns one permanent room contribution")
            backend.simulateOfflineCooperation = true
            assert(model.saveNookStyle(NookStyle(decorations: [.rug]), group: table.id))
            try await Task.sleep(for: .milliseconds(30))
            assert(model.journal.state.cooperationOutbox?.last?.action == .decorate)
            let diskRoom = FocusJournal(directory: directory)
            try diskRoom.load(owner: uid)
            assert(diskRoom.state.cooperationOutbox?.last?.style?.decorations == [.rug])
            backend.simulateOfflineCooperation = false
            let yesterday = Date.now.addingTimeInterval(-86400)
            try await backend.recordCommitment(CommitmentEntry(id: uid + "_another-day", groupID: table.id, commitmentID: promise.id,
                userID: uid, outcome: .done, occurredAt: yesterday, period: SharedPeriod.number(for: .daily, at: yesterday), minutes: 25))
            model.syncHistory(manual: true)
            for _ in 0..<10 where !(model.journal.state.cooperationOutbox ?? []).isEmpty { try await Task.sleep(for: .milliseconds(30)) }
            let arranged = try await backend.cooperation(tableID: table.id, afterID: nil)
            assert(arranged.nook?.style.decorations == [.rug] && arranged.nook?.keptPromises == 2,
                   "Replaying an offline layout must not overwrite newer earned progress")
        } catch { fatalError("Shared accountability integration failed: \(error)") }
        model.signOut()
        assert(reminderDelivery.scheduled.isEmpty)
        let postcard = NookPostcard.make(style: NookStyle(theme: .garden, decorations: [.rug, .fern, .bookshelf], accessory: .scarf), personalWeek: nil)
        let renderer = ImageRenderer(content: NookPostcardArt(postcard: postcard))
        renderer.scale = 3
        let exported = renderer.uiImage!
        assert(exported.size.width * exported.scale == 1080 && exported.size.height > 400, "Render a readable export from sanitized art, never a screen capture")
        try! exported.pngData()!.write(to: URL.applicationSupportDirectory.appending(path: "postcard-check.png"))
        for dark in [false, true] {
            let brand = ImageRenderer(content: BrandArtwork(dark: dark))
            brand.scale = 1; brand.isOpaque = true
            let icon = brand.uiImage!
            assert(icon.size.width == 1024 && icon.size.height == 1024)
            try! icon.pngData()!.write(to: URL.applicationSupportDirectory.appending(path: dark ? "app-icon-dark.png" : "app-icon-light.png"))
        }
        let result = "PASS: controller overlap, early release, recovery, idempotent finish, table start/check-out snapshots, host closure isolation, account partitioning, personal commitments, offline queue and persistent retry cap, shared creation/enrollment/solo linkage/asynchronous check-ins/replay, permanent shared awards and offline room arrangement, opt-in reminder lifecycle and sheet handoff\n"
        try! result.write(to: URL.applicationSupportDirectory.appending(path: "focus-checks.txt"), atomically: true, encoding: .utf8)
    }
}

@MainActor
private final class DiagnosticsReminderDelivery: ReminderDelivery {
    var scheduled: [String: Date] = [:]
    func permission() async -> ReminderPermission { .allowed }
    func requestPermission() async throws -> Bool { true }
    func schedule(identifier: String, at date: Date) async throws { scheduled[identifier] = date }
    func cancel(identifier: String) { scheduled[identifier] = nil }
}
#endif
