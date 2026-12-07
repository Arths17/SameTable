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
        var promises = FocusState()
        let utc = TimeZone(secondsFromGMT: 0)!
        let monday = ISO8601DateFormatter().date(from: "2026-12-07T12:00:00Z")!
        try promises.addCommitment(title: "Read a chapter", activity: .reading, cadence: .daily, target: 1, at: monday)
        let daily = promises.commitments![0]
        var linked = session(id: "linked")
        linked.startedAt = monday; linked.joinedAt = monday; linked.commitmentID = daily.id
        try promises.begin(linked)
        try promises.finish(.partly, note: "", at: monday.addingTimeInterval(1500))
        assert(daily.progress(in: promises.history, at: monday, timeZone: utc) == 0)
        linked.sessionId = "finished-promise"
        try promises.begin(linked)
        try promises.finish(.done, note: "", at: monday.addingTimeInterval(1500))
        assert(daily.progress(in: promises.history, at: monday, timeZone: utc) == 1)
        assert(daily.progress(in: promises.history, at: monday.addingTimeInterval(86400), timeZone: utc) == 0)
        assert(promises.history.count == 2, "A new period doesn't erase earlier progress")
        var weekly = daily; weekly.cadence = .weekly
        assert(weekly.progress(in: promises.history, at: monday.addingTimeInterval(6 * 86400), timeZone: utc) == 1)
        assert(weekly.progress(in: promises.history, at: monday.addingTimeInterval(7 * 86400), timeZone: utc) == 0)
        var once = daily; once.cadence = .once
        assert(once.progress(in: promises.history, at: monday.addingTimeInterval(30 * 86400), timeZone: utc) == 1)
        let summary = FocusWeekSummary.make(history: promises.history, at: monday, timeZone: utc)
        assert(summary.sessions == 2 && summary.finished == 1 && summary.partly == 1 && summary.minutes == 50)
        assert(FocusWeekSummary.make(history: promises.history, at: monday.addingTimeInterval(7 * 86400), timeZone: utc).sessions == 0)
        promises.commitments?[0].archived = true
        linked.sessionId = "archived"
        do { try promises.begin(linked); fatalError("Cannot start from an archived commitment") }
        catch FocusStateError.invalidCommitment { }
        assert(promises.history.count == 2)
        let encodedPromises = try JSONEncoder().encode(promises)
        let decodedPromises = try JSONDecoder().decode(FocusState.self, from: encodedPromises)
        assert(decodedPromises == promises)
        // A 23-hour local DST day uses calendar boundaries, never a fixed 86400-second window.
        let zone = TimeZone(identifier: "America/Chicago")!
        let dstStart = ISO8601DateFormatter().date(from: "2026-03-08T06:00:00Z")!
        var dstPromise = daily; dstPromise.createdAt = dstStart
        var dstRecord = promises.history[0]
        dstRecord.outcome = .done
        dstRecord.session.startedAt = dstStart; dstRecord.session.joinedAt = dstStart
        dstRecord.session.plannedMinutes = 240
        dstRecord.completedAt = dstStart.addingTimeInterval(60)
        assert(dstPromise.progress(in: [dstRecord], at: dstStart.addingTimeInterval(22 * 3600), timeZone: zone) == 1)
        assert(dstPromise.progress(in: [dstRecord], at: dstStart.addingTimeInterval(23 * 3600), timeZone: zone) == 0)
        let sharedPromise = FocusCommitment(id: "shared", title: "Read together", activity: .reading, cadence: .weekly, target: 2,
                                            createdAt: monday, archived: false, groupID: "friends", ownerID: "alice", audience: ["alice", "bob"])
        let sharedPeriod = SharedPeriod.number(for: .weekly, at: monday)
        assert(SharedPeriod.number(for: .weekly, at: monday.addingTimeInterval(6 * 86400)) == sharedPeriod)
        assert(SharedPeriod.number(for: .weekly, at: monday.addingTimeInterval(7 * 86400)) == sharedPeriod + 1)
        var cooperation = CooperationSnapshot(commitments: [sharedPromise],
            members: [CommitmentMember(commitmentID: "shared", userID: "bob", joinedAt: monday)],
            periods: [CommitmentPeriod(commitmentID: "shared", userID: "bob", period: sharedPeriod, done: 2, partly: 1, notToday: 1, lastEntryID: "bob_read")])
        assert(cooperation.progress(sharedPromise, userID: "bob", at: monday) == 2)
        assert(cooperation.progress(sharedPromise, userID: "bob", at: monday.addingTimeInterval(7 * 86400)) == 0)
        assert(cooperation.visible(to: "carol", blocked: []).commitments.isEmpty)
        assert(cooperation.visible(to: "bob", blocked: ["alice"]).commitments.isEmpty)
        assert(cooperation.visible(to: "alice", blocked: ["bob"]).members.isEmpty)
        var sharedState = FocusState(cooperationCache: ["friends": cooperation])
        var sharedSession = session(id: "shared-solo")
        sharedSession.commitmentID = "shared"; sharedSession.commitmentGroupID = "friends"
        try sharedState.begin(sharedSession)
        try sharedState.finish(.done, note: "Private note", at: start.addingTimeInterval(1500))
        assert(sharedState.history[0].pendingUpload, "Solo work linked to a shared promise needs a durable sharing intent")
        assert(sharedState.history[0].session.isSolo)
        sharedState.cooperationOutbox = [CooperationMutation(action: .join, groupID: "friends", commitmentID: "shared")]
        let sharedData = try JSONEncoder().encode(sharedState)
        let sharedRestored = try JSONDecoder().decode(FocusState.self, from: sharedData)
        assert(sharedRestored == sharedState)
        cooperation.commitments[0].audience = ["alice"]
        assert(cooperation.visible(to: "bob", blocked: []).periods.isEmpty)
        var emptyRoom = FocusState()
        do { try emptyRoom.decoratePersonally(NookStyle(decorations: [.window])); fatalError("Locked items must be refused") }
        catch FocusStateError.invalidDecoration { }
        var decorated = restored
        let earnedLook = NookStyle(theme: .afterHours, decorations: [.rug, .fern, .bookshelf, .window, .pennant], accessory: .flower)
        try decorated.decoratePersonally(earnedLook)
        let permanent = decorated.unlockedNookRewards
        decorated.personalUnlocked = permanent
        decorated.history.removeAll()
        assert(decorated.unlockedNookRewards == permanent && decorated.nookStyle == earnedLook, "Privacy history deletion must not remove earned furniture")
        let roomData = try JSONEncoder().encode(decorated)
        let roomRestored = try JSONDecoder().decode(FocusState.self, from: roomData)
        assert(roomRestored.nookStyle == earnedLook)
        assert(NookStyle.legacy(days: 30).decorations == [.rug, .fern, .bookshelf, .window])
        assert(NookProgress(keptPromises: 7).unlocked.contains(.garden))
        assert(!NookProgress(keptPromises: 7).unlocked.contains(.window))
        assert(NookProgress(legacyDays: 30).unlocked.contains(.pennant))
        var arriving = NookStyle()
        arriving.welcomeNewFurniture(from: [], to: NookProgress(keptPromises: 1).unlocked)
        assert(arriving.decorations == [.rug])
        arriving.decorations.remove(.rug)
        arriving.welcomeNewFurniture(from: NookProgress(keptPromises: 1).unlocked, to: NookProgress(keptPromises: 2).unlocked)
        assert(arriving.decorations.isEmpty, "Putting a piece away must not make it reappear after every reward")
        var journeyState = FocusState()
        try journeyState.begin(session(id: "arrival-one"))
        try journeyState.finish(.done, note: "private", at: start.addingTimeInterval(1500))
        assert(journeyState.reflection?.arrivals == [.rug] && journeyState.completedGoals == 1)
        let reflectionData = try JSONEncoder().encode(journeyState)
        let reflectionRecovered = try JSONDecoder().decode(FocusState.self, from: reflectionData)
        assert(reflectionRecovered.reflection == journeyState.reflection, "A missed arrival survives restart offline")
        journeyState.reflection = nil
        try journeyState.begin(session(id: "arrival-two"))
        try journeyState.finish(.done, note: "", at: start.addingTimeInterval(1500))
        assert(journeyState.reflection?.arrivals == [])
        let retainedTotal = journeyState.completedGoals
        journeyState.history.removeAll()
        assert(journeyState.completedGoals == retainedTotal, "Removing private history cannot restart permanent progression")
        try journeyState.begin(session(id: "arrival-three"))
        try journeyState.finish(.done, note: "", at: start.addingTimeInterval(1500))
        assert(journeyState.completedGoals == 3 && journeyState.reflection?.arrivals == [.fern, .scarf])
        try journeyState.begin(session(id: "pause"))
        try journeyState.finish(.no, note: "", at: start.addingTimeInterval(200))
        assert(journeyState.completedGoals == 3 && journeyState.reflection?.arrivals == [.fern, .scarf], "An honest pause keeps unseen rewards and earned progress")
        assert(journeyState.reflection?.outcome == .no)
        let next = NookJourney(contributions: 3, unlocked: journeyState.unlockedNookRewards)
        assert(next.remaining == 4 && Set(next.next) == [.bookshelf, .glasses, .garden])
        assert(NookJourney(contributions: 30, unlocked: Set(NookReward.allCases)).next.isEmpty)
        let oldCleared = FocusState(personalUnlocked: [.rug, .fern, .scarf, .bookshelf])
        assert(oldCleared.completedGoals == 7, "Migrate an older cleared journal from its highest proven milestone")
        print("PASS: durable arrival reflections, no-loss history clearing, legacy progress carry-forward, next keepsakes and honest pauses")
        print("PASS: permanent room rewards, locked-item refusal, wardrobe persistence, legacy nook migration")
        print("PASS: shared UTC periods, audience/block filtering, linked solo outbox and offline shared intent recovery")
        print("PASS: personal commitments, outcome linkage, daily/weekly recurrence, DST, archive retention, local recap")
        print("PASS: overlap, expiry, recovery, release, elapsed time, offline history/outbox, persistence failures, migration, progression, age screening")
    }
}
