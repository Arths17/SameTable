import SwiftUI

/// What I'm doing at a table right now. Kept on this phone so a check-out is never lost, even if the table closes.
struct Participation: Codable, Equatable {
    var tableId: String
    var tableName: String
    var sessionId: String
    var goal: String
    var joinedAt: Date
    var startedAt: Date
    var plannedMinutes: Int
    var lockedMyself: Bool
    var endsAt: Date { startedAt.addingTimeInterval(TimeInterval(plannedMinutes * 60)) }
}

@Observable
final class AppModel {
    let backend: BackendService
    let blocking: BlockingService

    private(set) var snapshot = Snapshot()
    private(set) var now = Date.now
    private(set) var authorization: BlockingAuthorization
    /// Shown as a banner. Cleared by the UI.
    var errorText: String?
    /// Set while I'm sitting at a table (until I check out).
    private(set) var participation: Participation? {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(participation), forKey: "participation") }
    }
    /// Why my own lock couldn't go up (e.g. no apps chosen).
    private(set) var lockProblem: String?
    /// The studying screen is tucked away (I went back to the table list). The session carries on.
    var studyHidden = false
    private var promptedCheckOut: String?
    /// Sessions this phone has seen open. A missing table means "closed" only for one of these, not while the first snapshot is still loading.
    private var seenSessions: Set<String> = []
    private var watchers: [String: String] = [:]
    private var lastBeatSent = Date.distantPast
    private var ticker: Task<Void, Never>?

    init(backend: BackendService, blocking: BlockingService) {
        self.backend = backend
        self.blocking = blocking
        self.authorization = blocking.authorization
        if let d = UserDefaults.standard.data(forKey: "participation") { participation = try? JSONDecoder().decode(Participation.self, from: d) }
    }

    func start() {
        backend.start { [weak self] snap in
            guard let self else { return }
            self.snapshot = snap
            for t in snap.tables { if let id = t.live?.id { self.seenSessions.insert(id) } }
            self.adoptSeatIfNeeded()
        }
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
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
        if now >= p.endsAt { return .needsCheckOut }
        guard let t = table(p.tableId) else { return .studying }
        if t.live?.id == p.sessionId { return .studying }
        // The table moved on (closed, or another session started). Before the first answer arrives, assume it's still open.
        return (seenSessions.contains(p.sessionId) || t.live != nil) ? .needsCheckOut : .studying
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
        if let p = participation, phase == .studying, now.timeIntervalSince(lastBeatSent) >= TableRules.heartbeatSeconds {
            lastBeatSent = now
            Task { try? await backend.beat(tableId: p.tableId, sessionId: p.sessionId) }   // refused or offline: just try next time
        }
        // When the time is up, bring the check-out question back once.
        if let p = participation, phase == .needsCheckOut, promptedCheckOut != p.sessionId { promptedCheckOut = p.sessionId; studyHidden = false }
        reconcileLock()
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity)
        if AppConfig.useRealBlocking && blocking is ScreenTimeBlockingService { ShieldController.expireIfNeeded(now: now) }
        #endif
    }

    /// If I'm seated at a pending seat the phone doesn't know about (new install, cleared data), pick it back up.
    private func adoptSeatIfNeeded() {
        guard participation == nil, let me else { return }
        for t in snapshot.tables {
            if let live = t.live, live.isOpen(at: now), let seat = live.seat(of: me.id), seat.outcome == .pending {
                participation = Participation(tableId: t.id, tableName: t.name, sessionId: live.id, goal: seat.goal, joinedAt: seat.joinedAt,
                                              startedAt: live.startedAt, plannedMinutes: live.plannedMinutes, lockedMyself: seat.lockedMyself)
                return
            }
        }
    }

    // MARK: Pull up a chair

    func startSession(table t: StudyTable, minutes: Int, goal: String, lockMyself: Bool) async -> Bool {
        let lock = lockMyself && blocking.selectionCount(for: .mine) > 0
        let ok = await attempt { [self] in
            let sid = try await backend.startSession(tableId: t.id, minutes: minutes, goal: goal, lockedMyself: lock)
            begin(t, sid, goal: goal, minutes: minutes, startedAt: .now, lock: lock)
        }
        return ok
    }

    func sitDown(table t: StudyTable, goal: String, lockMyself: Bool) async -> Bool {
        guard let live = t.live else { return false }
        let lock = lockMyself && blocking.selectionCount(for: .mine) > 0
        return await attempt { [self] in
            let sid = try await backend.sitDown(tableId: t.id, goal: goal, lockedMyself: lock)
            begin(t, sid, goal: goal, minutes: live.plannedMinutes, startedAt: live.startedAt, lock: lock)
        }
    }

    private func begin(_ t: StudyTable, _ sid: String, goal: String, minutes: Int, startedAt: Date, lock: Bool) {
        participation = Participation(tableId: t.id, tableName: t.name, sessionId: sid,
                                      goal: goal.trimmingCharacters(in: .whitespacesAndNewlines), joinedAt: .now,
                                      startedAt: startedAt, plannedMinutes: minutes, lockedMyself: lock)
        lastBeatSent = .now
        studyHidden = false
        reconcileLock()
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    func checkOut(_ outcome: Outcome, note: String) async -> Bool {
        guard let p = participation else { return true }
        let studied = Int(min(now, p.endsAt).timeIntervalSince(p.joinedAt) / 60)
        let ok = await attempt { [backend] in
            try await backend.checkOut(tableId: p.tableId, sessionId: p.sessionId, outcome: outcome, note: note, studiedMinutes: studied)
        }
        if ok { participation = nil; reconcileLock() }
        return ok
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
        guard let p = participation, p.lockedMyself, phase == .studying else {
            if blocking.appliedBlock != nil { blocking.clear() }
            lockProblem = nil
            return
        }
        guard blocking.appliedBlock?.blockId != p.sessionId else { return }
        do {
            try blocking.apply(AppliedBlock(blockId: p.sessionId, scope: .mine, tableName: p.tableName, expiresAt: p.endsAt, goal: p.goal))
            lockProblem = nil
        } catch { lockProblem = error.localizedDescription }
    }

    /// Ending early while locked myself: the screen makes me wait, then this lets go.
    func endLockEarly() { blocking.clear() }

    func signOut() {
        blocking.clear()
        participation = nil
        backend.signOut()
    }

    func deleteAccount(password: String) async -> Bool {
        let ok = await attempt { [backend] in try await backend.deleteAccount(password: password) }
        if ok { blocking.clear(); participation = nil }
        return ok
    }

    func refreshAuthorizationOnForeground() {
        _ = blocking.refreshAuthorization()
        authorization = blocking.authorization
        reconcileLock()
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
        guard url.scheme == AppConfig.inviteScheme,
              let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value
        else { return }
        run { [self] in try await backend.addFriend(usernameOrCode: code) }
    }
}
