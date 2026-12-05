import Foundation

/// In-memory backend with fake friends and a fake group, for building the app before Firebase exists.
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

    func finishProfile() async throws {}

    private func push() { s.blocksLoaded = isSignedIn; s.signedIn = isSignedIn; onUpdate?(s) }

    // MARK: Accounts

    func signUp(email: String, password: String, displayName: String) async throws {
        guard email.contains("@"), password.count >= 6 else { throw BackendError.message("Use a real email and 6+ characters.") }
        try await seed(name: displayName)
    }

    func signIn(email: String, password: String) async throws {
        guard email.contains("@"), password.count >= 6 else { throw BackendError.message("Wrong email or password.") }
        try await seed(name: email.split(separator: "@").first.map(String.init)?.capitalized ?? "Me")
    }

    func sendPasswordReset(email: String) async throws {}

    private func seed(name: String) async throws {
        isSignedIn = true
        let me = UserProfile(id: "u-me", username: "", displayName: name)
        s.me = me
        s.inviteCode = "OFF-4821"
        s.friends = [
            // Maya and I both said yes to each other: study partners.
            Friend(profile: people["maya"]!, state: .accepted,
                   permission: Permission(iAllowThem: true, theyAllowMe: true, iChoseApps: true, theyChoseApps: true)),
            Friend(profile: people["dev"]!, state: .accepted),
            Friend(profile: people["juno"]!, state: .accepted),
            Friend(profile: people["sam"]!, state: .incomingRequest),
        ]
        s.groups = [
            FriendGroup(id: "g-crew", name: "Finals crew", members: [me, people["maya"]!, people["dev"]!, people["juno"]!], invited: [],
                        iAllow: ["u-maya"], allowMe: ["u-maya", "u-dev"], iChoseApps: true)
        ]
        push()
    }

    func claimUsername(_ raw: String) async throws {
        guard let u = BlockRules.cleanUsername(raw) else { throw BackendError.invalidUsername }
        guard !takenUsernames.contains(u) else { throw BackendError.usernameTaken }
        takenUsernames.insert(u)
        s.me?.username = u
        push()
    }

    func signOut() { isSignedIn = false; s = Snapshot(); push() }
    func deleteAccount(password: String) async throws { signOut() }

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
        endLiveBlocks(between: id, reason: .withdrawn)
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

    func sendBlock(to id: String, duration: BlockDuration, message: String?, groupId: String?) async throws {
        guard let me = s.me else { throw BackendError.notSignedIn }
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        let related: Bool
        let allowed: Bool
        if let groupId, let g = s.groups.first(where: { $0.id == groupId }) {
            related = g.members.contains { $0.id == id }
            allowed = g.allowMe.contains(id)
        } else {
            let f = s.friends.first { $0.id == id }
            related = f?.state == .accepted
            allowed = f?.canLock == true
        }
        try BlockRules.validateSend(
            senderId: me.id, targetId: id, areFriendsOrGroupmates: related, isAllowed: allowed,
            duration: duration, message: trimmed, targetHasLiveBlock: hasLiveBlock(id))
        let now = Date.now
        s.blocks.insert(Block(
            id: UUID().uuidString, fromId: me.id, toId: id, duration: duration, groupId: groupId,
            startedAt: now, expiresAt: BlockRules.expiry(start: now, duration: duration),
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
        addActivity(.emergencyUnblock, actor: me.id, to: s.blocks[i].fromId)
        push()
    }

    func setBlockingEnabled(_ on: Bool) async throws {
        guard let me = s.me else { return }
        s.blockingEnabled = on
        if !on {
            for i in s.blocks.indices where s.blocks[i].toId == me.id && s.blocks[i].status == .active {
                end(i, reason: .turnedOff)
                addActivity(.blockingTurnedOff, actor: me.id, to: s.blocks[i].fromId)
            }
        }
        push()
    }

    func reportScreenTimeRevoked() async throws { /* the real server tells everyone allowed to lock me */ }

    private func addActivity(_ k: ActivityKind, actor: String, to: String) {
        // Nobody else is a real phone in the mock, so this only fills the feed when simulate* aims at "me".
        s.activity.insert(Activity(id: UUID().uuidString, actorId: actor, toId: to, kind: k, at: .now), at: 0)
    }

    // MARK: Permission

    func setPermission(for id: String, allow: Bool, choseApps: Bool) async throws {
        guard let i = s.friends.firstIndex(where: { $0.id == id && $0.state == .accepted }) else { throw BlockRules.Failure.notFriends }
        var p = s.friends[i].permission ?? Permission(iAllowThem: false, theyAllowMe: false, iChoseApps: false, theyChoseApps: false)
        p.iAllowThem = allow
        p.iChoseApps = allow && choseApps
        s.friends[i].permission = p
        if !allow {
            // Taking permission back ends their lock on me right now, and they're told.
            for b in s.blocks.indices where s.blocks[b].fromId == id && s.blocks[b].toId == s.me?.id && s.blocks[b].status == .active {
                end(b, reason: .withdrawn)
            }
            if let me = s.me { addActivity(.withdrew, actor: me.id, to: id) }
        }
        push()
    }

    func requestUnblock(blockId: String, ask: UnblockAsk, message: String?) async throws {
        guard let me = s.me, let b = s.blocks.first(where: { $0.id == blockId }),
              b.toId == me.id, b.isRunning(at: .now) else { throw BlockRules.Failure.notAllowed }
        if case .minutes(let m) = ask { try BlockRules.validateBreak(minutes: m) }
        let note = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let note, note.count > BlockRules.messageMaxLength { throw BlockRules.Failure.messageTooLong }
        // One open ask at a time. A new one is fine after "not now", or once an approved break has run out.
        if let old = s.requests.first(where: { $0.blockId == blockId }) {
            let breakOver = old.status == .approved && !(b.isPaused(at: .now))
            guard old.status == .declined || breakOver else { return }
            s.requests.removeAll { $0.id == old.id }
        }
        s.requests.insert(UnblockRequest(id: UUID().uuidString, blockId: blockId, fromId: me.id, toId: b.fromId,
                                         ask: ask, message: (note?.isEmpty ?? true) ? nil : note, status: .pending, createdAt: .now), at: 0)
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

    // MARK: Groups

    func createGroup(name: String, inviteIds: [String]) async throws {
        guard let me = s.me else { throw BackendError.notSignedIn }
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n.count <= BlockRules.groupNameMaxLength else { throw BackendError.message("Give it a short name.") }
        guard inviteIds.count < BlockRules.groupMaxMembers else { throw BackendError.message("That's too many people.") }
        let invited = inviteIds.compactMap { id in s.friends.first { $0.id == id && $0.state == .accepted }?.profile }
        s.groups.append(FriendGroup(id: UUID().uuidString, name: n, members: [me], invited: invited))
        push()
    }

    func respondToGroupInvite(_ groupId: String, accept: Bool) async throws {
        guard let i = s.groups.firstIndex(where: { $0.id == groupId && $0.iAmInvited }), let me = s.me else { return }
        if accept { s.groups[i].members.append(me); s.groups[i].iAmInvited = false } else { s.groups.remove(at: i) }
        push()
    }

    func leaveGroup(_ groupId: String) async throws {
        guard let i = s.groups.firstIndex(where: { $0.id == groupId }), let me = s.me else { return }
        for b in s.blocks.indices where s.blocks[b].groupId == groupId && s.blocks[b].status == .active
            && (s.blocks[b].toId == me.id || s.blocks[b].fromId == me.id) { end(b, reason: .withdrawn) }
        s.groups.remove(at: i)
        push()
    }

    func setGroupPermission(groupId: String, memberId: String, allow: Bool, choseApps: Bool) async throws {
        guard let i = s.groups.firstIndex(where: { $0.id == groupId }), let me = s.me else { return }
        if allow {
            s.groups[i].iAllow.insert(memberId)
            s.groups[i].iChoseApps = choseApps
        } else {
            s.groups[i].iAllow.remove(memberId)
            for b in s.blocks.indices where s.blocks[b].groupId == groupId && s.blocks[b].fromId == memberId
                && s.blocks[b].toId == me.id && s.blocks[b].status == .active { end(b, reason: .withdrawn) }
            addActivity(.withdrew, actor: me.id, to: memberId)
        }
        push()
    }

    // MARK: Debug helpers (mock only; the Debug section in Settings calls these)

    func simulateBlock(from username: String, duration: BlockDuration, message: String?, groupId: String? = nil) {
        guard let me = s.me, let p = people[username], !hasLiveBlock(me.id), s.blockingEnabled else { return }
        let allowed = groupId == nil
            ? s.friends.first { $0.id == p.id }?.canLockMe == true
            : s.groups.first { $0.id == groupId }?.iAllow.contains(p.id) == true
        guard allowed else { return }
        let now = Date.now
        s.blocks.insert(Block(id: UUID().uuidString, fromId: p.id, toId: me.id, duration: duration, groupId: groupId,
                              startedAt: now, expiresAt: BlockRules.expiry(start: now, duration: duration),
                              message: message, status: .active), at: 0)
        push()
    }

    func simulateAnswer(approve: Bool) {
        guard let r = s.requests.first(where: { $0.status == .pending }) else { return }
        Task { try? await respondToUnblockRequest(r.id, approve: approve) }
    }

    func simulateBlockerLifts() {
        guard let me = s.me, let i = s.blocks.firstIndex(where: { $0.toId == me.id && $0.status == .active }) else { return }
        end(i, reason: .unlockedBySender)
        push()
    }
}
