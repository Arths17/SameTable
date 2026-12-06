import Foundation

@main
struct FocusStateTests {
    static func main() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func session(id: String = "solo", table: String = "", locked: Bool = false) -> Participation {
            Participation(tableId: table, tableName: table.isEmpty ? "Your nook" : "Friends", sessionId: id,
                          goal: "Finish chapter three", joinedAt: start, startedAt: start, plannedMinutes: 25,
                          lockedMyself: locked, activity: .reading)
        }
        var state = FocusState()
        try state.begin(session(locked: true))
        do { try state.begin(session(id: "second")); fatalError("Must refuse overlapping focus") }
        catch FocusStateError.alreadyFocusing { }
        assert(state.active!.shouldShield(at: start.addingTimeInterval(1499)))
        assert(!state.active!.shouldShield(at: start.addingTimeInterval(1500)))
        assert(state.active!.elapsedMinutes(at: start.addingTimeInterval(9000)) == 25)
        assert(state.active!.elapsedMinutes(at: start.addingTimeInterval(-60)) == 0)
        state.active?.releasedAt = start.addingTimeInterval(60)
        assert(!state.active!.shouldShield(at: start.addingTimeInterval(61)))
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "journal.json")
        try FocusPersistence.write(state, to: file)
        var restored = try FocusPersistence.read(from: file)
        assert(restored == state, "Recover goal, clock and release across termination")
        assert(!restored.active!.shouldShield(at: start.addingTimeInterval(120)))
        restored.active?.finishedAt = start.addingTimeInterval(300)
        try restored.finish(.partly, note: String(repeating: "x", count: 100), at: start.addingTimeInterval(1200))
        assert(restored.history[0].minutes == 5, "Check-out deliberation must not earn focus time")
        assert(restored.history[0].note.count == 80)
        assert(!restored.history[0].pendingUpload)
        assert(restored.active == nil)
        try FocusPersistence.write(restored, to: file)
        let saved = try FocusPersistence.read(from: file)
        assert(saved == restored)
        try restored.begin(session(id: "table", table: "friends"))
        try restored.finish(.done, note: "", at: start.addingTimeInterval(1500))
        assert(restored.history[0].pendingUpload)
        assert(restored.history[0].minutes == 25)
        assert(restored.completedGoals == 1)
        let journal = FocusJournal(directory: dir.appending(path: "accounts"))
        try journal.load(owner: "guest")
        try journal.update { try $0.begin(session(id: "guest-work")) }
        try journal.load(owner: "account-a")
        assert(journal.state.active == nil)
        try journal.update { try $0.begin(session(id: "account-a-work")) }
        try journal.load(owner: "account-b")
        assert(journal.state.active == nil && journal.state.history.isEmpty)
        try journal.load(owner: "guest")
        assert(journal.state.active?.sessionId == "guest-work")
        try journal.delete(owner: "account-a")
        assert(journal.state.active?.sessionId == "guest-work", "Auth deletion callbacks must not delete guest history")
        try journal.load(owner: "account-a")
        assert(journal.state.active == nil)
        // A save error must remain observable rather than reporting a successful finish.
        do { try FocusPersistence.write(restored, to: file.appending(path: "impossible.json")); fatalError("Expected write error") }
        catch { }
        try Data("broken".utf8).write(to: file)
        do { _ = try FocusPersistence.read(from: file); fatalError("Never overwrite corrupt history silently") }
        catch { }
        // Old participation records decode with the new lifecycle fields absent.
        let legacy = """
        {"tableId":"g","tableName":"Old table","sessionId":"old","goal":"Read","joinedAt":0,"startedAt":0,"plannedMinutes":45,"lockedMyself":false}
        """
        let old = try JSONDecoder().decode(Participation.self, from: Data(legacy.utf8))
        assert(!old.isSolo && old.activity == nil && old.releasedAt == nil)
        for i in 0..<30 {
            try restored.begin(session(id: "goal-\(i)"))
            try restored.finish(.done, note: "", at: start.addingTimeInterval(1500))
        }
        assert(restored.nookLevel == 4)
        // Passage of time doesn't remove earned progress.
        assert(restored.completedGoals == 31)
        assert(AgeGate.check("2020", now: start) == .tooYoung)
        print("PASS: overlap, expiry, recovery, release, elapsed time, offline history/outbox, persistence failures, migration, progression, age screening")
    }
}
