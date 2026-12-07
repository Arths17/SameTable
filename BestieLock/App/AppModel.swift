import SwiftUI

@Observable
final class AppModel {
    let backend: BackendService
    let blocking: BlockingService

    private(set) var snapshot = Snapshot()
    private(set) var now = Date.now
    private(set) var authorization: BlockingAuthorization
    /// Shown as a banner. Cleared by the UI.
    var errorText: String?
    #if DEBUG
    let commerce = CosmeticStore()
    #endif
    let journal: FocusJournal
    let surfaces = FocusSurfaceService()
    let dailyReminder = DailyCommitmentReminder()
    var route: AppRoute?
    var pendingReviewedLink: AppRoute?
    let reminders: FocusReminderService
    var surfaceParticipation: Participation? { snapshot.signedIn && snapshot.me == nil ? nil : participation }
    var participation: Participation? { journal.state.active }
    var history: [FocusRecord] { journal.state.history }
    var personalCommitments: [FocusCommitment] { (journal.state.commitments ?? []).filter { !$0.archived } }
    var commitments: [FocusCommitment] { personalCommitments + sharedCommitments }
    var cooperationProblems: [String: String] = [:]
    var refreshingGroups: Set<String> = []
    var cooperationSyncing = false
    var lastCooperationSync = Date.distantPast

    func archiveCommitment(_ id: String, archived: Bool) {
        if let c = tables.flatMap({ cooperation($0.id).commitments }).first(where: { $0.id == id }) {
            Task { _ = await changeSharedCommitment(c, audience: c.audience ?? [], archived: archived) }
            return
        }
        do {
            try journal.update { state in
                guard let index = state.commitments?.firstIndex(where: { $0.id == id }) else { return }
                if !archived && (state.commitments ?? []).filter({ !$0.archived }).count >= 20 { throw FocusStateError.invalidCommitment }
                state.commitments?[index].archived = archived
            }
            dailyReminder.reconcile(owner: journal.owner, hasCommitments: !commitments.isEmpty)
        } catch { errorText = error.localizedDescription }
    }
    var guestAccess = UserDefaults.standard.bool(forKey: "focus.guestAccess")
    private var syncing = false
    private var lastSync = Date.distantPast
    private var startingSession = false
    private var focusNeedsReveal = false
    private var releasedSessions: Set<String> = []
    /// Why my own lock couldn't go up (e.g. no apps chosen).
    private(set) var lockProblem: String?
    /// The studying screen is tucked away (I went back to the table list). The session carries on.
    var studyHidden = false
    private var watchers: [String: String] = [:]
    private var lastBeatSent = Date.distantPast
    private var ticker: Task<Void, Never>?
    private var started = false

    init(backend: BackendService, blocking: BlockingService, journal: FocusJournal = FocusJournal(), reminders: FocusReminderService? = nil) {
        if let reminders { self.reminders = reminders } else { self.reminders = .live() }
        self.journal = journal
        self.backend = backend
        self.blocking = blocking
        self.authorization = blocking.authorization
        do { try journal.load(owner: "guest") }
        catch { errorText = "Couldn't read your focus history. It has been kept on disk. Try reopening SameTable." }
    }

    isolated deinit { ticker?.cancel() }

    func start() {
        guard !started else { return }
        started = true
        #if DEBUG
        if CosmeticStore.testingEnabled && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { Task { await commerce.start() } }
        #endif
        backend.start { [weak self] snap in
            guard let self else { return }
            let owner = snap.me?.id ?? (snap.signedIn ? self.journal.owner : "guest")
            if owner != self.journal.owner {
                if let previous = self.participation, previous.lockedMyself, previous.releasedAt == nil {
                    // Switching identities releases the previous choice permanently, rather than relocking on return.
                    if self.blocking.appliedBlock?.blockId == previous.sessionId { self.blocking.release(sessionId: previous.sessionId) }
                    self.releasedSessions.insert(previous.sessionId)
                    do { try self.journal.update { $0.active?.releasedAt = .now } }
                    catch { self.errorText = "Couldn't save the previous session's unlock." }
                }
                self.watchers.removeAll()
                self.backend.watchTable(nil)
                do { try self.journal.load(owner: owner) }
                catch { self.errorText = "Couldn't read your focus history. Try reopening SameTable." }
                if self.blocking.appliedBlock?.blockId != self.participation?.sessionId { self.blocking.clear() }
            }
            self.snapshot = snap
            self.adoptSeatIfNeeded()
            if snap.me != nil { UserDefaults.standard.removeObject(forKey: "participation") }
            self.reconcileLock()
            self.reminders.reconcile(session: self.participation, owner: self.journal.owner)
            self.surfaces.reconcile(session: self.surfaceParticipation, owner: self.journal.owner)
            self.dailyReminder.reconcile(owner: self.journal.owner, hasCommitments: !self.commitments.isEmpty)
        }
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.tick()
            }
        }
    }

    // MARK: Derived

    var isAuthed: Bool { snapshot.signedIn }
    var signedIn: Bool { snapshot.signedIn && snapshot.me != nil }
    var needsUsername: Bool { signedIn && (snapshot.me?.username.isEmpty ?? true) }
    var me: UserProfile? { snapshot.me }
    /// Tables as I see them: people I blocked are left out of the rooms, seats and notes.
    var tables: [StudyTable] {
        snapshot.tables.filter { !$0.iAmInvited }.map { hidingBlocked($0) }
    }
    func hidingBlocked(_ t: StudyTable) -> StudyTable {
        let b = blockedIds
        guard !b.isEmpty else { return t }
        var t = t
        t.members.removeAll { b.contains($0.id) }
        t.notes.removeAll { b.contains($0.fromId) }
        if var live = t.live { live.seats.removeAll { b.contains($0.id) }; t.live = live }
        return t
    }
    var tableInvites: [StudyTable] { snapshot.tables.filter { $0.iAmInvited } }

    func report(_ userId: String, reason: String, kind: ReportKind = .member, groupId: String? = nil, excerpt: String? = nil) {
        run { [self] in
            try await backend.report(userId: userId, reason: reason, kind: kind, groupId: groupId, excerpt: excerpt)
            errorText = "Thanks. We'll look. For anything urgent, email \(AppConfig.supportEmail)."
        }
    }
    func block(_ userId: String) { run { [self] in try await backend.block(userId) } }

    var blockedIds: Set<String> { Set(snapshot.blocked.map(\.id)) }
    func isBlocked(_ id: String) -> Bool { blockedIds.contains(id) }
    var friends: [Friend] { snapshot.friends.filter { $0.state == .accepted && !isBlocked($0.id) } }
    var incomingRequests: [Friend] { snapshot.friends.filter { $0.state == .incomingRequest } }
    var outgoingRequests: [Friend] { snapshot.friends.filter { $0.state == .outgoingRequest } }
    func friend(_ id: String) -> Friend? { snapshot.friends.first { $0.id == id } }
    func name(of id: String) -> String {
        if id == me?.id { return "You" }
        return friend(id)?.profile.displayName ?? snapshot.tables.lazy.flatMap(\.members).first { $0.id == id }?.displayName ?? "Someone"
    }
    func table(_ id: String) -> StudyTable? { snapshot.tables.first { $0.id == id }.map { hidingBlocked($0) } }

    /// Someone at this table is sitting down right now.
    func isOpen(_ t: StudyTable) -> Bool { t.live?.isOpen(at: now) == true }
    /// A friend counts as here if their phone said so recently (or they just sat down).
    func isHere(_ seat: Seat) -> Bool {
        guard seat.outcome == .pending else { return false }
        if seat.id == me?.id { return participation != nil }
        let last = seat.lastBeat ?? seat.joinedAt
        return now.timeIntervalSince(last) < TableRules.hereWindow
    }
    func streak(for id: String, in t: StudyTable) -> Int { t.streaks[id]?.current(today: TableRules.utcDay(now)) ?? 0 }

    enum Phase { case studying, needsCheckOut }
    var phase: Phase? {
        guard let p = participation else { return nil }
        if p.finishedAt != nil || now >= p.endsAt { return .needsCheckOut }
        // A host closing a table never changes another device's voluntary restrictions.
        return .studying
    }

    // MARK: Nibs and the nook

    func nookSeats(_ t: StudyTable) -> [NookSeatInfo] {
        let live = t.live.flatMap { $0.isOpen(at: now) ? $0 : nil }
        return t.members.map { m in
            let seat = live?.seat(of: m.id)
            var mood = NibMood.idle
            var pencil = false
            if let seat {
                switch seat.outcome {
                case .done: mood = .happy
                case .partly: mood = .shrug
                case .no: mood = .sigh
                case .pending:
                    let here = isHere(seat)
                    mood = here ? ((m.id == me?.id && phase != .needsCheckOut) || m.id != me?.id ? .focused : .idle) : .sleepy
                    pencil = here
                }
            }
            return NookSeatInfo(id: m.id, name: m.id == me?.id ? "You" : m.displayName, goal: seat?.goal, mood: mood,
                                cover: NibPalette.index(for: m.id), present: seat != nil, pencil: pencil)
        }
    }
    /// Placeholder until the table's own streak document exists: the best current streak among its members.
    func nookLevel(_ t: StudyTable) -> Int {
        NookScene.level(forDays: t.members.map { streak(for: $0.id, in: t) }.max() ?? 0)
    }
    func nookLabel(_ t: StudyTable) -> String {
        let seats = nookSeats(t).filter(\.present)
        return "\(t.name) nook. " + (seats.isEmpty ? "Nobody is here." : seats.map { "\($0.name): \($0.goal ?? "here")" }.joined(separator: ". "))
    }

    // MARK: Time and the heartbeat

    private func tick() {
        now = .now
        if let p = participation, !p.isSolo, phase == .studying, now.timeIntervalSince(lastBeatSent) >= TableRules.heartbeatSeconds {
            lastBeatSent = now
            Task { try? await backend.beat(tableId: p.tableId, sessionId: p.sessionId) }   // refused or offline: just try next time
        }
        // Home shows pending check-out; don't force a cover over another sheet when time expires.
        if now.timeIntervalSince(lastSync) >= 60 { syncHistory() }
        reconcileLock()
        surfaces.reconcile(session: surfaceParticipation, owner: journal.owner)
        dailyReminder.reconcile(owner: journal.owner, hasCommitments: !commitments.isEmpty)
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity)
        if AppConfig.useRealBlocking && blocking is ScreenTimeBlockingService { ShieldController.expireIfNeeded(now: now) }
        #endif
    }

    /// If I'm seated at a pending seat the phone doesn't know about (new install, cleared data), pick it back up.
    private func adoptSeatIfNeeded() {
        guard participation == nil, !startingSession, let me else { return }
        for t in snapshot.tables {
            if let live = t.live, live.isOpen(at: now), let seat = live.seat(of: me.id), seat.outcome == .pending,
               !history.contains(where: { $0.id == live.id }) {
                // A remote seat can recover accountability, never authorize this phone's shields.
                let recovered = Participation(tableId: t.id, tableName: t.name, sessionId: live.id, goal: seat.goal, joinedAt: seat.joinedAt,
                                              startedAt: live.startedAt, plannedMinutes: live.plannedMinutes, lockedMyself: false)
                do { try journal.update { try $0.begin(recovered) }; studyHidden = true }
                catch { errorText = error.localizedDescription }
                return
            }
        }
    }

    // MARK: Pull up a chair

    func startSession(table t: StudyTable, minutes: Int, goal: String, lockMyself: Bool, commitmentID: String? = nil) async -> Bool {
        guard participation == nil, !startingSession else { errorText = FocusStateError.alreadyFocusing.localizedDescription; return false }
        startingSession = true
        defer { startingSession = false }
        let lock = lockMyself && blocking.selectionCount(for: .mine) > 0
        let ok = await attempt { [self] in
            let sid = try await backend.startSession(tableId: t.id, minutes: minutes, goal: goal, lockedMyself: lock)
            try begin(t, sid, goal: goal, minutes: minutes, startedAt: .now, lock: lock, commitmentID: commitmentID)
        }
        return ok
    }

    func sitDown(table t: StudyTable, goal: String, lockMyself: Bool, commitmentID: String? = nil) async -> Bool {
        guard participation == nil, !startingSession else { errorText = FocusStateError.alreadyFocusing.localizedDescription; return false }
        guard let live = t.live else { return false }
        startingSession = true
        defer { startingSession = false }
        let lock = lockMyself && blocking.selectionCount(for: .mine) > 0
        return await attempt { [self] in
            let sid = try await backend.sitDown(tableId: t.id, goal: goal, lockedMyself: lock)
            try begin(t, sid, goal: goal, minutes: live.plannedMinutes, startedAt: live.startedAt, lock: lock, commitmentID: commitmentID)
        }
    }

    private func begin(_ t: StudyTable, _ sid: String, goal: String, minutes: Int, startedAt: Date, lock: Bool, commitmentID: String?) throws {
        let session = Participation(tableId: t.id, tableName: t.name, sessionId: sid,
                                      goal: goal.trimmingCharacters(in: .whitespacesAndNewlines), joinedAt: .now,
                                      startedAt: startedAt, plannedMinutes: minutes, lockedMyself: lock, commitmentID: commitmentID,
                                      commitmentGroupID: commitments.first(where: { $0.id == commitmentID })?.groupID)
        try journal.update { try $0.begin(session) }
        lastBeatSent = .now
        focusNeedsReveal = true
        studyHidden = true // The setup sheet's onDismiss reveals focus after its transition completes.
        lockProblem = nil
        reconcileLock()
        reminders.reconcile(session: participation, owner: journal.owner)
        surfaces.reconcile(session: surfaceParticipation, owner: journal.owner)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    func revealStudy() {
        guard focusNeedsReveal, participation != nil else { return }
        if pendingReviewedLink != nil {
            // Close the linked table's outer review before revealing the new focus cover.
            pendingReviewedLink = nil
            return
        }
        focusNeedsReveal = false
        studyHidden = false
    }

    func startSolo(minutes: Int, goal: String, activity: FocusActivity, lockMyself: Bool, commitmentID: String? = nil) -> Bool {
        guard !startingSession else { return false }
        do {
            let date = Date.now
            let p = Participation(tableId: "", tableName: "Your nook", sessionId: UUID().uuidString,
                                  goal: goal.trimmingCharacters(in: .whitespacesAndNewlines), joinedAt: date,
                                  startedAt: date, plannedMinutes: minutes, lockedMyself: lockMyself, activity: activity, commitmentID: commitmentID,
                                  commitmentGroupID: commitments.first(where: { $0.id == commitmentID })?.groupID)
            try journal.update { try $0.begin(p) }
            now = date
            focusNeedsReveal = true
            studyHidden = true
            lockProblem = nil
            reconcileLock()
            reminders.reconcile(session: participation, owner: journal.owner)
            surfaces.reconcile(session: surfaceParticipation, owner: journal.owner)
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            return true
        } catch { errorText = error.localizedDescription; return false }
    }

    /// Local success is durable even offline; shared results remain visibly pending until accepted.
    func checkOut(_ outcome: Outcome, note: String) async -> Bool {
        guard participation != nil else { return true }
        do {
            try journal.update { try $0.finish(outcome, note: note, at: .now) }
            focusNeedsReveal = false
            blocking.clear()
            reminders.reconcile(session: nil, owner: journal.owner)
            surfaces.reconcile(session: nil, owner: journal.owner)
            lockProblem = nil
            backend.watchTable(nil)
            watchers.removeAll()
            syncHistory()
            return true
        } catch { errorText = "Couldn't save your session: \(error.localizedDescription)"; return false }
    }

    func syncHistory(manual: Bool = false) {
        syncCooperation(manual: manual)
        guard signedIn, !syncing else { return }
        if manual {
            do {
                try journal.update { state in
                    for i in state.history.indices where state.history[i].pendingUpload { state.history[i].uploadAttempts = 0 }
                }
            } catch { errorText = error.localizedDescription; return }
        }
        let pending = history.filter { record in
            guard record.pendingUpload && (record.uploadAttempts ?? 0) < 3 else { return false }
            if let cid = record.session.commitmentID, record.session.commitmentGroupID != nil {
                return !(journal.state.cooperationOutbox ?? []).contains { $0.commitmentID == cid && $0.action != .entry }
            }
            return true
        }.prefix(5)
        guard !pending.isEmpty else { return }
        syncing = true
        lastSync = .now
        let owner = journal.owner
        Task { [weak self] in
            guard let self else { return }
            defer { self.syncing = false }
            for record in pending {
                guard self.journal.owner == owner, self.backend.userID == owner else { return }
                do {
                    try self.journal.update { state in
                        if let i = state.history.firstIndex(where: { $0.id == record.id }) {
                            state.history[i].uploadAttempts = (state.history[i].uploadAttempts ?? 0) + 1
                        }
                    }
                    if !record.session.isSolo {
                        try await self.backend.checkOut(tableId: record.session.tableId, sessionId: record.id,
                                                        outcome: record.outcome, note: record.note, studiedMinutes: record.minutes)
                    }
                    guard self.journal.owner == owner, self.backend.userID == owner else { return }
                    if let group = record.session.commitmentGroupID, let cid = record.session.commitmentID,
                       let promise = self.journal.state.cooperationCache?[group]?.commitments.first(where: { $0.id == cid }) {
                        try await self.backend.joinCommitment(tableID: group, commitmentID: cid)
                        guard self.journal.owner == owner, self.backend.userID == owner else { return }
                        let date = min(record.session.finishedAt ?? record.completedAt, record.session.endsAt)
                        try await self.backend.recordCommitment(CommitmentEntry(id: owner + "_" + record.id, groupID: group,
                            commitmentID: cid, userID: owner, outcome: record.outcome, occurredAt: date,
                            period: SharedPeriod.number(for: promise.cadence, at: date), minutes: record.minutes,
                            legacyUserID: self.bestLegacyContributor(group)))
                    } else if record.session.commitmentGroupID != nil {
                        throw BackendError.message("Refresh this table before sharing the saved answer.")
                    }
                    guard self.journal.owner == owner, self.backend.userID == owner else { return }
                    try self.journal.update { state in
                        if let i = state.history.firstIndex(where: { $0.id == record.id }) { state.history[i].pendingUpload = false }
                    }
                } catch { continue } // Keep the answer; never let one rejected answer hold up the rest.
                // At most three automatic attempts per answer, persisted across launches.
            }
            for group in Set(pending.compactMap { $0.session.commitmentGroupID }) {
                await self.refreshCooperation(group, force: true)
            }
        }
    }

    /// Friends' "still here" beats are only read while a screen that shows them is open.
    func watch(_ tableId: String, token: String, on: Bool) {
        if on { watchers[token] = tableId } else { watchers[token] = nil }
        backend.watchTable(watchers.values.first)
    }

    func closeTable(_ id: String) { run { [self] in try await backend.closeTable(tableId: id) } }

    // MARK: My own lock (Screen Time on THIS phone only)

    /// Makes the phone match what I chose: my shield is up only while I'm studying and chose "lock myself".
    func reconcileLock() {
        // Auth may be restored before the profile; don't interpret that loading gap as an unlock.
        guard !snapshot.signedIn || snapshot.me != nil else { return }
        if let p = participation, blocking.wasReleased(sessionId: p.sessionId), p.releasedAt == nil {
            do { try journal.update { $0.active?.releasedAt = .now } }
            catch { errorText = "Apps are unlocked. Finish this session to save the change." }
        }
        guard let p = participation, !releasedSessions.contains(p.sessionId), !blocking.wasReleased(sessionId: p.sessionId), p.shouldShield(at: now), phase == .studying else {
            if blocking.appliedBlock != nil { blocking.clear() }
            return
        }
        guard authorization == .approved || authorization == .unavailable else {
            blocking.clear()
            lockProblem = "Screen Time access is off. Your session can continue without blocking."
            return
        }
        guard blocking.appliedBlock?.blockId != p.sessionId else { return }
        do {
            try blocking.apply(AppliedBlock(blockId: p.sessionId, scope: .mine, tableName: p.tableName, expiresAt: p.endsAt, goal: p.goal))
            lockProblem = nil
        } catch {
            blocking.release(sessionId: p.sessionId)
            releasedSessions.insert(p.sessionId)
            lockProblem = error.localizedDescription
            // A failed schedule must not be retried every second or relock after a relaunch.
            do { try journal.update { $0.active?.releasedAt = .now } }
            catch { errorText = "Couldn't save the lock change. Stop this session before leaving the app." }
        }
    }

    /// Ending early while locked myself: the screen makes me wait, then this lets go.
    func endLockEarly() {
        if let p = participation {
            releasedSessions.insert(p.sessionId)
            blocking.release(sessionId: p.sessionId)
        } else { blocking.clear() }
        do { try journal.update { $0.active?.releasedAt = .now } }
        catch { errorText = "Apps unlocked, but the change couldn't be saved. Please finish this session." }
    }

    func finishEarly() {
        endLockEarly()
        do { try journal.update { $0.active?.finishedAt = .now } }
        catch { errorText = error.localizedDescription }
        reminders.reconcile(session: participation, owner: journal.owner)
        surfaces.reconcile(session: surfaceParticipation, owner: journal.owner)
    }

    func signOut() {
        pendingReviewedLink = nil
        route = nil
        focusNeedsReveal = false
        endLockEarly()
        // Keep this account's journal for its next sign-in; never expose it to the next account.
        do { try journal.load(owner: "guest") } catch { errorText = error.localizedDescription }
        reminders.reconcile(session: nil, owner: journal.owner, force: true)
        surfaces.reconcile(session: nil, owner: journal.owner, force: true)
        dailyReminder.reconcile(owner: journal.owner, hasCommitments: false, force: true)
        snapshot = Snapshot()
        backend.signOut()
    }

    func deleteAccount(password: String) async -> Bool {
        let owner = journal.owner
        let ok = await attempt { [backend] in try await backend.deleteAccount(password: password) }
        if ok {
            pendingReviewedLink = nil
            route = nil
            blocking.clear()
            reminders.reconcile(session: nil, owner: journal.owner, force: true)
            surfaces.reconcile(session: nil, owner: journal.owner, force: true)
            dailyReminder.reconcile(owner: journal.owner, hasCommitments: false, force: true)
            do { try journal.delete(owner: owner); try journal.load(owner: "guest") }
            catch { errorText = "Account deleted. Couldn't remove local history: \(error.localizedDescription)" }
        }
        return ok
    }

    func refreshAuthorizationOnForeground() {
        #if DEBUG
        if CosmeticStore.testingEnabled && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { Task { await commerce.reconcileOnForeground() } }
        #endif
        now = .now
        let revoked = blocking.refreshAuthorization()
        authorization = blocking.authorization
        if revoked { endLockEarly() }
        reconcileLock()
        reminders.reconcile(session: participation, owner: journal.owner, force: true)
        surfaces.reconcile(session: surfaceParticipation, owner: journal.owner, force: true)
        dailyReminder.reconcile(owner: journal.owner, hasCommitments: !commitments.isEmpty, force: true)
        syncHistory()
    }

    func setReminderPreference(_ on: Bool) async {
        await reminders.setEnabled(on, session: participation, owner: journal.owner)
        // Authorization can finish after the session/account changed. Reconcile the current context.
        reminders.reconcile(session: participation, owner: journal.owner, force: true)
        surfaces.reconcile(session: surfaceParticipation, owner: journal.owner, force: true)
    }

    func requestScreenTimeAccess() async { authorization = await blocking.requestAuthorization() }

    func retrySetup() { run { [self] in try await backend.finishProfile() } }

    // MARK: Actions

    func run(_ work: @escaping () async throws -> Void) {
        Task { do { try await work() } catch { errorText = error.localizedDescription } }
    }

    /// Same as `run` but lets the caller know if it worked (for dismissing sheets).
    /// Gives up after 30 seconds with a plain message, so a bad connection never leaves a spinner or a dead button.
    func attempt(_ work: @escaping () async throws -> Void) async -> Bool {
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await work() }
                group.addTask {
                    try await Task.sleep(for: .seconds(30))
                    throw BackendError.message("That's taking too long. Check your connection and try again.")
                }
                try await group.next()
                group.cancelAll()
            }
            return true
        } catch { errorText = error.localizedDescription; return false }
    }

    func handle(url: URL) {
        // Links only navigate or prefill a review. They never start locks, join tables or send requests.
        if let parsed = AppRoute.parse(url) {
            switch parsed {
            case .friend, .table: pendingReviewedLink = parsed
            default: pendingReviewedLink = nil
            }
            route = parsed
            studyHidden = true
        }
    }
}
