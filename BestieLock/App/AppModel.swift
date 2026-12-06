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
    /// Set when a block arrives, so the locked screen can come up once.
    var presentedBlockId: String?
    var showLocked = false
    /// Why shields couldn't go up (e.g. no apps chosen), shown on the locked screen.
    private(set) var applyProblem: String?
    private var appliedKey = ""
    /// Locks the user tapped "accept" on. Only used when SharedConfig.tapToAccept is on.
    private(set) var acceptedBlockIds: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "acceptedBlocks") ?? [])
    private var ticker: Task<Void, Never>?

    init(backend: BackendService, blocking: BlockingService) {
        self.backend = backend
        self.blocking = blocking
        self.authorization = blocking.authorization
    }

    func start() {
        backend.start { [weak self] snap in
            guard let self else { return }
            self.snapshot = snap
            #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity)
            SharedStore.blockingEnabled = snap.blockingEnabled
            #endif
            self.reconcile()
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

    func retrySetup() {
        run { [self] in try await backend.finishProfile() }
    }
    var me: UserProfile? { snapshot.me }

    var friends: [Friend] { snapshot.friends.filter { $0.state == .accepted } }
    var incomingRequests: [Friend] { snapshot.friends.filter { $0.state == .incomingRequest } }
    var outgoingRequests: [Friend] { snapshot.friends.filter { $0.state == .outgoingRequest } }

    func friend(_ id: String) -> Friend? { snapshot.friends.first { $0.id == id } }
    func name(of id: String) -> String { friend(id)?.profile.displayName ?? "Someone" }

    /// The block that is on my phone right now (running, even if paused).
    var blockOnMe: Block? {
        guard let me else { return nil }
        return snapshot.blocks.first { $0.toId == me.id && $0.isRunning(at: now) }
    }
    func blockFromMe(to id: String) -> Block? {
        guard let me else { return nil }
        return snapshot.blocks.first { $0.fromId == me.id && $0.toId == id && $0.isRunning(at: now) }
    }
    func pendingRequest(for blockId: String) -> UnblockRequest? {
        snapshot.requests.first { $0.blockId == blockId && $0.status == .pending }
    }
    /// Requests where I'm the partner who has to answer.
    var requestsForMe: [UnblockRequest] {
        guard let me else { return [] }
        return snapshot.requests.filter { req in
            req.toId == me.id && req.status == .pending
                && snapshot.blocks.contains { $0.id == req.blockId && $0.isRunning(at: now) }
        }
    }
    var emergencyLeft: Int { max(0, BlockRules.emergencyUnblocksPerDay - snapshot.emergencyUsedToday) }

    // MARK: Time and device state

    private func tick() {
        now = .now
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity)
        if AppConfig.useRealBlocking && blocking is ScreenTimeBlockingService { ShieldController.expireIfNeeded(now: now) }
        #endif
        reconcile()
    }

    /// Makes the phone match the data: shields up for a live block, down otherwise.
    func reconcile() {
        // Never drop a shield on an empty or half-loaded snapshot (app just launched, offline, signed out).
        guard let me, snapshot.blocksLoaded else { return }
        let live = snapshot.blocks.first { $0.toId == me.id && $0.isRunning(at: now) }
        guard let b = live, snapshot.blockingEnabled else {
            if blocking.appliedBlock != nil { blocking.clear() }
            appliedKey = ""
            applyProblem = nil
            return
        }
        if SharedConfig.tapToAccept && !acceptedBlockIds.contains(b.id) {
            if presentedBlockId != b.id { presentedBlockId = b.id; showLocked = true }
            return   // waiting for the tap
        }
        let key = "\(b.id)|\(b.pausedUntil?.timeIntervalSince1970 ?? 0)|\(b.isPaused(at: now))"
        if key != appliedKey {
            let applied = AppliedBlock(blockId: b.id, scope: b.groupId.map { .group($0) } ?? .blocker(b.fromId),
                                       senderName: name(of: b.fromId), expiresAt: b.expiresAt, message: b.message,
                                       pausedUntil: b.pausedUntil)
            do {
                if b.isPaused(at: now), let until = b.pausedUntil {
                    try blocking.pause(applied, until: until)
                } else {
                    try blocking.apply(applied)
                }
                applyProblem = nil
            } catch {
                applyProblem = error.localizedDescription
            }
            appliedKey = key
        }
        if presentedBlockId != b.id && !b.isPaused(at: now) {
            presentedBlockId = b.id
            showLocked = true
        }
    }

    var waitingForAccept: Block? {
        guard SharedConfig.tapToAccept, let b = blockOnMe, !acceptedBlockIds.contains(b.id) else { return nil }
        return b
    }

    func accept(_ block: Block) {
        acceptedBlockIds.insert(block.id)
        UserDefaults.standard.set(Array(acceptedBlockIds), forKey: "acceptedBlocks")
        appliedKey = ""
        reconcile()
    }

    func signOut() {
        blocking.clear()
        appliedKey = ""
        backend.signOut()
    }

    func deleteAccount(password: String) async -> Bool {
        let ok = await attempt { [backend] in try await backend.deleteAccount(password: password) }
        if ok { blocking.clear(); appliedKey = "" }
        return ok
    }

    func refreshAuthorizationOnForeground() {
        let worse = blocking.refreshAuthorization()
        authorization = blocking.authorization
        if worse { Task { try? await backend.reportScreenTimeRevoked() } }
        reconcile()
    }

    func requestScreenTimeAccess() async {
        authorization = await blocking.requestAuthorization()
    }

    // MARK: Actions

    func run(_ work: @escaping () async throws -> Void) {
        Task {
            do { try await work() } catch { errorText = error.localizedDescription }
        }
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
