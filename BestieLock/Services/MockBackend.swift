import Foundation

/// In-memory backend with fake friends, for building the app before Firebase exists.
/// Enforces the same rules as the real server (BlockRules), so the UI sees realistic errors.
final class MockBackend: BackendService {
    private var s = Snapshot()
    private var onUpdate: ((Snapshot) -> Void)?
    private var isSignedIn = false
    private var takenUsernames: Set<String> = ["maya", "dev", "juno", "sam", "priya"]
    private let people: [String: UserProfile] = [
        "maya": .init(id: "u-maya", username: "maya", displayName: "Maya"),
        "dev": .init(id: "u-dev", username: "dev", displayName: "Dev"),
        "juno": .init(id: "u-juno", username: "juno", displayName: "Juno"),
        "sam": .init(id: "u-sam", username: "sam", displayName: "Sam"),
        "priya": .init(id: "u-priya", username: "priya", displayName: "Priya"),
    ]
    private var emergencyDay = Calendar.current.startOfDay(for: .now)

    var signedIn: Bool { isSignedIn }

    func start(onUpdate: @escaping (Snapshot) -> Void) {
        self.onUpdate = onUpdate
        push()
    }

    private func push() { onUpdate?(s) }

    // MARK: Accounts

    func signInForDevelopment(name: String) async throws {
        isSignedIn = true
        s.me = UserProfile(id: "u-me", username: "", displayName: name)
        s.inviteCode = "BEST-4821"
        s.friends = [
            Friend(profile: people["maya"]!, state: .accepted,
                   partnership: Partnership(iAgreed: true, theyAgreed: true, iChoseApps: true, theyChoseApps: true)),
            Friend(profile: people["dev"]!, state: .accepted),
            Friend(profile: people["juno"]!, state: .accepted),
            Friend(profile: people["sam"]!, state: .incomingRequest),
        ]
        push()
    }

    func signInWithApple(idToken: String, rawNonce: String) async throws {
        throw BackendError.notImplemented("Sign in with Apple")
    }

    func claimUsername(_ raw: String) async throws {
        guard let u = BlockRules.cleanUsername(raw) else { throw BackendError.invalidUsername }
        guard !takenUsernames.contains(u) else { throw BackendError.usernameTaken }
        takenUsernames.insert(u)
        s.me?.username = u
        push()
    }

    func signOut() { isSignedIn = false; s = Snapshot(); push() }
    func deleteAccount() async throws { signOut() }

    // MARK: Friends

    func addFriend(usernameOrCode: String) async throws {
        let q = usernameOrCode.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "@", with: "")
        guard let p = people[q] else { throw BackendError.userNotFound }
        guard !s.friends.contains(where: { $0.id == p.id }) else { throw BackendError.alreadyFriends }
        s.friends.append(Friend(profile: p, state: .outgoingRequest))
        push()
    }

    func respondToFriendRequest(from id: String, accept: Bool) async throws {
        guard let i = s.friends.firstIndex(where: { $0.id == id && $0.state == .incomingRequest }) else { return }
        if accept { s.friends[i].state = .accepted } else { s.friends.remove(at: i) }
        push()
    }

    func removeFriend(_ id: String) async throws {
        endLiveBlocks(between: id, reason: .unpaired)
        s.friends.removeAll { $0.id == id }
        push()
    }

    func setMuted(_ id: String, muted: Bool) async throws {
        if let i = s.friends.firstIndex(where: { $0.id == id }) { s.friends[i].muted = muted }
        push()
    }

    func report(userId: String, reason: String) async throws { /* stored server-side in the real thing */ }

    // MARK: Blocks

    private func hasLiveBlock(_ userId: String) -> Bool {
        s.blocks.contains { $0.toId == userId && $0.isRunning(at: .now) }
    }

    func sendBlock(to id: String, duration: BlockDuration, message: String?) async throws {
        guard let me = s.me else { throw BackendError.notSignedIn }
        let friend = s.friends.first { $0.id == id }
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        try BlockRules.validateSend(
            senderId: me.id, targetId: id,
            areFriends: friend?.state == .accepted, isPartner: friend?.isPartner == true,
            duration: duration, message: trimmed, targetHasLiveBlock: hasLiveBlock(id))
        let now = Date.now
        s.blocks.insert(Block(
            id: UUID().uuidString, fromId: me.id, toId: id, duration: duration,
            isPartnerBlock: friend?.isPartner == true, startedAt: now,
            expiresAt: BlockRules.expiry(start: now, duration: duration),
            message: (trimmed?.isEmpty ?? true) ? nil : trimmed, status: .active), at: 0)
        push()
    }

    private func end(_ i: Int, reason: EndReason) {
        s.blocks[i].status = .ended
        s.blocks[i].endedAt = .now
        s.blocks[i].endReason = reason
        for r in s.requests.indices where s.requests[r].blockId == s.blocks[i].id && s.requests[r].status == .pending {
            s.requests[r].status = .declined
        }
    }

    private func endLiveBlocks(between id: String, reason: EndReason) {
        for i in s.blocks.indices where s.blocks[i].status == .active && (s.blocks[i].fromId == id || s.blocks[i].toId == id) {
            end(i, reason: reason)
        }
    }

    func endBlock(_ blockId: String) async throws {
        guard let me = s.me, let i = s.blocks.firstIndex(where: { $0.id == blockId }),
              s.blocks[i].fromId == me.id, s.blocks[i].status == .active else { return }
        end(i, reason: .unlockedBySender)
        push()
    }

    func emergencyUnblock(blockId: String) async throws {
        guard let me = s.me, let i = s.blocks.firstIndex(where: { $0.id == blockId }),
              s.blocks[i].toId == me.id, s.blocks[i].status == .active else { return }
        if emergencyDay != Calendar.current.startOfDay(for: .now) {
            emergencyDay = Calendar.current.startOfDay(for: .now)
            s.emergencyUsedToday = 0
        }
        try BlockRules.validateEmergency(usedToday: s.emergencyUsedToday)
        s.emergencyUsedToday += 1
        end(i, reason: .emergency)
        if s.blocks[i].isPartnerBlock { addActivity(.emergencyUnblock, actor: me.id, to: s.blocks[i].fromId) }
        push()
    }

    func setBlockingEnabled(_ on: Bool) async throws {
        guard let me = s.me else { return }
        s.blockingEnabled = on
        if !on {
            for i in s.blocks.indices where s.blocks[i].toId == me.id && s.blocks[i].status == .active {
                end(i, reason: .turnedOff)
                if s.blocks[i].isPartnerBlock { addActivity(.blockingTurnedOff, actor: me.id, to: s.blocks[i].fromId) }
            }
        }
        push()
    }

    func reportScreenTimeRevoked() async throws {
        guard let me = s.me else { return }
        for f in s.friends where f.isPartner { addActivity(.screenTimeRevoked, actor: me.id, to: f.id) }
        push()
    }

    private func addActivity(_ k: ActivityKind, actor: String, to: String) {
        // In the mock nobody else is a real phone, so activity aimed at "me" is only produced by simulate*.
        s.activity.insert(Activity(id: UUID().uuidString, actorId: actor, toId: to, kind: k, at: .now), at: 0)
    }

    // MARK: Partners

    func setPartnership(with id: String, agree: Bool, choseApps: Bool) async throws {
        guard let i = s.friends.firstIndex(where: { $0.id == id && $0.state == .accepted }) else { throw BlockRules.Failure.notFriends }
        if agree {
            var p = s.friends[i].partnership ?? Partnership(iAgreed: false, theyAgreed: false, iChoseApps: false, theyChoseApps: false)
            p.iAgreed = true
            p.iChoseApps = choseApps
            s.friends[i].partnership = p
        } else {
            let wasActive = s.friends[i].isPartner
            s.friends[i].partnership = nil
            endLiveBlocks(between: id, reason: .unpaired)
            if wasActive, let me = s.me { addActivity(.unpaired, actor: me.id, to: id) }
        }
        push()
    }

    func requestUnblock(blockId: String, ask: UnblockAsk) async throws {
        guard let me = s.me, let b = s.blocks.first(where: { $0.id == blockId }),
              b.toId == me.id, b.isPartnerBlock, b.isRunning(at: .now) else { throw BlockRules.Failure.notPartner }
        guard !s.requests.contains(where: { $0.blockId == blockId && $0.status == .pending }) else { return }
        s.requests.insert(UnblockRequest(id: UUID().uuidString, blockId: blockId, fromId: me.id, toId: b.fromId,
                                         ask: ask, status: .pending, createdAt: .now), at: 0)
        push()
    }

    func respondToUnblockRequest(_ id: String, approve: Bool) async throws {
        guard let r = s.requests.firstIndex(where: { $0.id == id && $0.status == .pending }),
              let b = s.blocks.firstIndex(where: { $0.id == s.requests[r].blockId }) else { return }
        s.requests[r].status = approve ? .approved : .declined
        if approve {
            switch s.requests[r].ask {
            case .indefinitely: end(b, reason: .requestApproved)
            case .minutes(let m): s.blocks[b].pausedUntil = Date.now.addingTimeInterval(TimeInterval(m * 60))
            }
        }
        push()
    }

    // MARK: Debug helpers (mock only; the Debug menu in Settings calls these)

    func simulateBlock(from username: String, duration: BlockDuration, message: String?) {
        guard let me = s.me, let p = people[username], hasLiveBlock(me.id) == false, s.blockingEnabled else { return }
        let isPartner = s.friends.first { $0.id == p.id }?.isPartner == true
        let now = Date.now
        s.blocks.insert(Block(id: UUID().uuidString, fromId: p.id, toId: me.id, duration: duration,
                              isPartnerBlock: isPartner, startedAt: now,
                              expiresAt: BlockRules.expiry(start: now, duration: duration),
                              message: message, status: .active), at: 0)
        push()
    }

    /// Pretends the other side answered my unblock request.
    func simulateAnswer(approve: Bool) {
        guard let r = s.requests.first(where: { $0.status == .pending }) else { return }
        Task { try? await respondToUnblockRequest(r.id, approve: approve) }
    }

    func simulatePartnerLifts() {
        guard let me = s.me, let i = s.blocks.firstIndex(where: { $0.toId == me.id && $0.status == .active }) else { return }
        end(i, reason: .unlockedBySender)
        push()
    }
}
