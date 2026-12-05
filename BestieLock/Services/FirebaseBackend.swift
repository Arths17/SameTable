#if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseFirestore)
import Foundation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

/// Real backend on the free Spark plan: no Cloud Functions. The app reads with Firestore listeners and writes
/// straight to Firestore. firestore.rules is the whole security model, and firebase-tests/ proves it in the emulator.
/// Anything that must happen "together" (a lock and its one-lock marker, ending a lock and telling the locker) is one batch.
/// Debug-only log line, visible with `log show --predicate 'eventMessage CONTAINS "[OL]"'`.
func dlog(_ s: @autoclosure () -> String) {
    #if DEBUG
    NSLog("[OL] %@", s())
    #endif
}

final class FirebaseBackend: BackendService {
    private let db = Firestore.firestore()
    private var onUpdate: ((Snapshot) -> Void)?
    private var authHandle: AuthStateDidChangeListenerHandle?
    private var listeners: [ListenerRegistration] = []

    // Raw pieces, merged into one Snapshot.
    private var snap = Snapshot()
    private var profiles: [String: UserProfile] = [:]
    private var friendshipDocs: [QueryDocumentSnapshot] = []
    private var permissionDocs: [QueryDocumentSnapshot] = []
    private var memberGroupDocs: [QueryDocumentSnapshot] = []
    private var invitedGroupDocs: [QueryDocumentSnapshot] = []
    private var groupDocs: [QueryDocumentSnapshot] { memberGroupDocs + invitedGroupDocs }
    private var groupPermissionDocs: [QueryDocumentSnapshot] = []
    private var requestDocs: [QueryDocumentSnapshot] = []
    private var finishing = false
    private var deleting = false

    /// Test builds only: launch with `-useEmulator` to talk to the Firebase emulators on this Mac instead of the real project.
    /// Must run after FirebaseApp.configure() and before anything else touches Auth or Firestore. Does nothing in Release.
    static func useEmulatorIfAsked() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-useEmulator") else { return }
        Auth.auth().useEmulator(withHost: "127.0.0.1", port: 9099)
        let s = Firestore.firestore().settings
        s.host = "127.0.0.1:8080"
        s.isSSLEnabled = false
        s.cacheSettings = MemoryCacheSettings()
        Firestore.firestore().settings = s
        #endif
    }

    var signedIn: Bool { Auth.auth().currentUser != nil }
    private var me: String? { Auth.auth().currentUser?.uid }

    // MARK: - Lifecycle

    func start(onUpdate: @escaping (Snapshot) -> Void) {
        self.onUpdate = onUpdate
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            guard let self else { return }
            self.detach()
            self.profiles = [:]; self.friendshipDocs = []; self.permissionDocs = []; self.memberGroupDocs = []; self.invitedGroupDocs = []
            self.groupPermissionDocs = []; self.requestDocs = []
            self.snap = Snapshot()
            if let user {
                self.snap.signedIn = true
                self.attach(uid: user.uid)
            }
            self.push()
        }
    }

    private func push() { onUpdate?(snap) }
    private func detach() { listeners.forEach { $0.remove() }; listeners = [] }

    private func fail(_ what: String, _ error: Error) {
        dlog("fail \(what): \(error)")
        snap.setupError = "\(what): \(Self.describe(error))"
        push()
    }

    /// Plain words for Firestore errors, including the one that means "the rules on the server are out of date".
    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == FirestoreErrorDomain, let code = FirestoreErrorCode.Code(rawValue: ns.code) {
            switch code {
            case .permissionDenied: return "the server said no (permission denied). If this keeps happening, the app's Firestore rules need updating."
            case .unavailable, .deadlineExceeded: return "no connection. Check your internet and try again."
            case .unauthenticated: return "you're signed out. Sign in again."
            default: break
            }
        }
        return error.localizedDescription
    }

    /// A write the rules refused. For actions the rules can refuse for a *reason* the person should hear, say it in friendly words.
    private func refused(_ error: Error, _ message: String) -> Error {
        let ns = error as NSError
        if ns.domain == FirestoreErrorDomain, ns.code == FirestoreErrorCode.permissionDenied.rawValue { return BackendError.message(message) }
        return BackendError.message(Self.describe(error))
    }

    // MARK: - Listeners

    private func attach(uid: String) {
        dlog("attach \(uid)")
        func listen(_ q: Query, _ what: String, _ handle: @escaping ([QueryDocumentSnapshot]) -> Void) {
            listeners.append(q.addSnapshotListener { [weak self] qs, error in
                if let error { self?.fail("Can't load \(what)", error); return }
                if let qs { handle(qs.documents) }
            })
        }

        listeners.append(db.collection("users").document(uid).addSnapshotListener { [weak self] doc, error in
            if let error { self?.fail("Can't read your account", error); return }
            guard let self, let d = doc?.data() else { return }
            self.snap.inviteCode = d["inviteCode"] as? String ?? ""
            self.snap.blockingEnabled = d["blockingEnabled"] as? Bool ?? true
            let e = d["emergency"] as? [String: Any]
            self.snap.emergencyUsedToday = (e?["day"] as? Int) == Self.utcDay() ? (e?["count"] as? Int ?? 0) : 0
            self.push()
        })
        listeners.append(db.collection("profiles").document(uid).addSnapshotListener { [weak self] doc, error in
            guard let self else { return }
            if let error { self.fail("Can't read your profile", error); return }
            guard let doc else { return }
            dlog("profile doc exists=\(doc.exists) pending=\(doc.metadata.hasPendingWrites) cache=\(doc.metadata.isFromCache)")
            if let d = doc.data() {
                self.snap.me = UserProfile(id: uid, username: d["username"] as? String ?? "", displayName: d["displayName"] as? String ?? "")
                self.snap.profileMissing = false
                self.snap.setupError = nil
                self.rebuildGroups(me: uid)
                self.push()
            } else if !doc.metadata.hasPendingWrites && !self.deleting {
                // Signed in but no profile: an account made halfway. Finish it ourselves.
                self.snap.me = nil
                self.snap.profileMissing = true
                self.push()
                self.autoFinish()
            }
        })
        listen(db.collection("friendships").whereField("members", arrayContains: uid), "friends") { [weak self] docs in
            self?.friendshipDocs = docs; self?.loadProfiles(me: uid)
        }
        listen(db.collection("permissions").whereField("members", arrayContains: uid), "permissions") { [weak self] docs in
            self?.permissionDocs = docs; self?.rebuildFriends(me: uid)
        }
        listen(db.collection("groups").whereField("members", arrayContains: uid), "groups") { [weak self] docs in
            self?.memberGroupDocs = docs; self?.loadProfiles(me: uid)
        }
        listen(db.collection("groups").whereField("invited", arrayContains: uid), "group invites") { [weak self] docs in
            self?.invitedGroupDocs = docs; self?.loadProfiles(me: uid)
        }
        listen(db.collection("groupPermissions").whereField("members", arrayContains: uid), "group permissions") { [weak self] docs in
            self?.groupPermissionDocs = docs; self?.rebuildGroups(me: uid)
        }
        listen(db.collection("blocks").whereField("members", arrayContains: uid).order(by: "startedAt", descending: true).limit(to: 50), "locks") { [weak self] docs in
            guard let self else { return }
            self.snap.blocks = docs.compactMap { Self.block(from: $0) }
            self.snap.blocksLoaded = true
            self.push()
        }
        listen(db.collection("unblockRequests").whereField("members", arrayContains: uid), "unlock asks") { [weak self] docs in
            guard let self else { return }
            self.requestDocs = docs
            self.snap.requests = docs.compactMap { Self.request(from: $0) }
            self.push()
        }
        listen(db.collection("activity").whereField("toId", isEqualTo: uid), "activity") { [weak self] docs in
            guard let self else { return }
            self.snap.activity = docs.compactMap { d in
                let x = d.data(with: .estimate)
                guard let kind = (x["kind"] as? String).flatMap(ActivityKind.init(rawValue:)),
                      let actor = x["actorId"] as? String, let at = (x["at"] as? Timestamp)?.dateValue() else { return nil }
                return Activity(id: d.documentID, actorId: actor, toId: uid, kind: kind, at: at)
            }.sorted { $0.at > $1.at }
            self.push()
        }
    }

    private func loadProfiles(me: String) {
        var ids = Set<String>()
        for d in friendshipDocs { (d.data()["members"] as? [String])?.forEach { ids.insert($0) } }
        for d in groupDocs { for k in ["members", "invited"] { (d.data()[k] as? [String])?.forEach { ids.insert($0) } } }
        ids.remove(me)
        let missing = ids.filter { profiles[$0] == nil }
        func rebuild() { rebuildFriends(me: me); rebuildGroups(me: me) }
        if missing.isEmpty { rebuild(); return }
        Task {
            for id in missing {
                if let d = try? await db.collection("profiles").document(id).getDocument().data() {
                    profiles[id] = UserProfile(id: id, username: d["username"] as? String ?? "", displayName: d["displayName"] as? String ?? "Someone")
                }
            }
            rebuild()
        }
    }

    private func rebuildFriends(me: String) {
        let allowedByMe = Set(permissionDocs.compactMap { d -> String? in
            let x = d.data(); return (x["blockee"] as? String) == me ? x["blocker"] as? String : nil })     // people I let lock me
        let allowedMe = Set(permissionDocs.compactMap { d -> String? in
            let x = d.data(); return (x["blocker"] as? String) == me ? x["blockee"] as? String : nil })     // people who let me lock them
        let muted = Set(UserDefaults.standard.stringArray(forKey: "mutedFriends") ?? [])
        snap.friends = friendshipDocs.compactMap { d in
            let x = d.data()
            guard let members = x["members"] as? [String], let other = members.first(where: { $0 != me }),
                  let profile = profiles[other], let status = x["status"] as? String else { return nil }
            let state: FriendshipState = status == "accepted" ? .accepted : ((x["requestedBy"] as? String) == me ? .outgoingRequest : .incomingRequest)
            var permission: Permission?
            if allowedByMe.contains(other) || allowedMe.contains(other) {
                permission = Permission(iAllowThem: allowedByMe.contains(other), theyAllowMe: allowedMe.contains(other),
                                        iChoseApps: allowedByMe.contains(other), theyChoseApps: allowedMe.contains(other))
            }
            return Friend(profile: profile, state: state, muted: muted.contains(other), permission: permission)
        }
        push()
    }

    private func rebuildGroups(me: String) {
        guard let mine = snap.me else { return }
        func profile(_ id: String) -> UserProfile? { id == me ? mine : profiles[id] }
        snap.groups = groupDocs.map { d in
            let x = d.data()
            let memberIds = x["members"] as? [String] ?? []
            let invitedIds = x["invited"] as? [String] ?? []
            let perms = groupPermissionDocs.map { $0.data() }.filter { ($0["groupId"] as? String) == d.documentID }
            return FriendGroup(
                id: d.documentID, name: x["name"] as? String ?? "Group",
                members: memberIds.compactMap(profile), invited: invitedIds.filter { $0 != me }.compactMap(profile),
                iAmInvited: invitedIds.contains(me),
                iAllow: Set(perms.filter { ($0["blockee"] as? String) == me }.compactMap { $0["blocker"] as? String }),
                allowMe: Set(perms.filter { ($0["blocker"] as? String) == me }.compactMap { $0["blockee"] as? String }),
                iChoseApps: false)
        }
        push()
    }

    private static func utcDay() -> Int { Int(Date().timeIntervalSince1970 / 86400) }

    private static func block(from d: QueryDocumentSnapshot) -> Block? {
        let x = d.data(with: .estimate)
        guard let from = x["fromId"] as? String, let to = x["toId"] as? String,
              let started = (x["startedAt"] as? Timestamp)?.dateValue(),
              let minutes = x["lockMinutes"] as? Int,
              let status = (x["status"] as? String).flatMap(BlockStatus.init(rawValue:)) else { return nil }
        let until = x["untilUnlocked"] as? Bool ?? false
        var b = Block(id: d.documentID, fromId: from, toId: to, duration: until ? .untilUnlocked : .minutes(minutes),
                      groupId: x["groupId"] as? String, startedAt: started,
                      expiresAt: until ? .distantFuture : started.addingTimeInterval(TimeInterval(minutes * 60)),
                      message: x["message"] as? String, status: status)
        b.endedAt = (x["endedAt"] as? Timestamp)?.dateValue()
        b.endReason = (x["endReason"] as? String).flatMap(EndReason.init(rawValue:))
        if let at = (x["pausedAt"] as? Timestamp)?.dateValue(), let m = x["pauseMinutes"] as? Int {
            b.pausedUntil = at.addingTimeInterval(TimeInterval(m * 60))
        }
        return b
    }

    private static func request(from d: QueryDocumentSnapshot) -> UnblockRequest? {
        let x = d.data(with: .estimate)
        guard let blockId = x["blockId"] as? String, let from = x["fromId"] as? String, let to = x["toId"] as? String,
              let status = (x["status"] as? String).flatMap(RequestStatus.init(rawValue:)),
              let at = (x["createdAt"] as? Timestamp)?.dateValue(), let ask = x["ask"] as? [String: Any] else { return nil }
        let a: UnblockAsk = (ask["kind"] as? String) == "indefinitely" ? .indefinitely : .minutes(ask["minutes"] as? Int ?? 15)
        return UnblockRequest(id: d.documentID, blockId: blockId, fromId: from, toId: to, ask: a,
                              message: x["message"] as? String, status: status, createdAt: at)
    }

    // MARK: - Accounts

    func signUp(email: String, password: String, displayName: String) async throws {
        let user: User
        dlog("signUp start")
        do {
            user = try await Auth.auth().createUser(withEmail: email, password: password).user
        } catch { dlog("createUser failed \(error)"); throw Self.friendly(error) }
        dlog("createUser ok \(user.uid)")
        // Remember the name on the Auth user, so if the profile step fails we can still finish it on the next sign-in.
        let change = user.createProfileChangeRequest()
        change.displayName = displayName
        try? await change.commitChanges()
        do {
            try await finishProfile()
        } catch {
            throw BackendError.message("Your account is made, but the profile step failed: \(Self.describe(error)) You can sign in again to finish it.")
        }
    }

    func signIn(email: String, password: String) async throws {
        do {
            try await Auth.auth().signIn(withEmail: email, password: password)
        } catch { throw Self.friendly(error) }
    }

    func sendPasswordReset(email: String) async throws {
        do { try await Auth.auth().sendPasswordReset(withEmail: email) } catch { throw Self.friendly(error) }
    }

    /// Plain words for the common sign-in mistakes.
    private static func friendly(_ error: Error) -> Error {
        let ns = error as NSError
        guard ns.domain == AuthErrorDomain, let code = AuthErrorCode(rawValue: ns.code) else { return error }
        switch code {
        case .invalidEmail: return BackendError.message("That email doesn't look right.")
        case .emailAlreadyInUse: return BackendError.message("That email already has an account. Try signing in.")
        case .weakPassword: return BackendError.message("Use at least 6 characters.")
        case .wrongPassword, .invalidCredential, .userNotFound: return BackendError.message("Wrong email or password.")
        case .networkError: return BackendError.message("No connection.")
        case .tooManyRequests: return BackendError.message("Too many tries. Wait a minute.")
        case .requiresRecentLogin: return BackendError.message("Sign in again first, then try that.")
        default: return error
        }
    }

    private func autoFinish() {
        guard !finishing else { return }
        Task { do { try await finishProfile() } catch { fail("Couldn't finish your account", error) } }
    }

    func finishProfile() async throws {
        guard let user = Auth.auth().currentUser else { throw BackendError.notSignedIn }
        guard !finishing else { return }
        finishing = true
        defer { finishing = false }
        let uid = user.uid
        if try await db.collection("profiles").document(uid).getDocument().exists { return }   // already done
        let name = (user.displayName?.isEmpty == false ? user.displayName : nil)
            ?? user.email?.split(separator: "@").first.map(String.init) ?? "Friend"
        // The invite code must be unique. A clash fails the whole batch, so just try another code.
        var lastError: Error = BackendError.message("Couldn't pick an invite code.")
        for _ in 0..<5 {
            let code = Self.makeInviteCode()
            let batch = db.batch()
            batch.setData(["uid": uid], forDocument: db.collection("inviteCodes").document(code))
            batch.setData(["username": "", "displayName": String(name.prefix(40))], forDocument: db.collection("profiles").document(uid))
            batch.setData(["inviteCode": code, "timeZone": TimeZone.current.identifier, "blockingEnabled": true,
                           "emergency": ["day": 0, "count": 0], "createdAt": FieldValue.serverTimestamp()],
                          forDocument: db.collection("users").document(uid))
            do { try await batch.commit(); dlog("profile written"); return } catch {
                dlog("profile batch failed \(error)")
                lastError = error
                let ns = error as NSError
                // Only a permission error can mean "code taken". Anything else (offline, signed out) won't be fixed by retrying.
                guard ns.domain == FirestoreErrorDomain, ns.code == FirestoreErrorCode.permissionDenied.rawValue else { throw error }
            }
        }
        throw lastError
    }

    private static func makeInviteCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")   // no I, O, 0, 1
        return "OFF-" + String((0..<4).map { _ in alphabet.randomElement()! })
    }

    func claimUsername(_ raw: String) async throws {
        guard let name = BlockRules.cleanUsername(raw) else { throw BackendError.invalidUsername }
        guard let uid = me else { throw BackendError.notSignedIn }
        let existing = try? await db.collection("usernames").document(name).getDocument()
        if let existing, existing.exists, existing.data()?["uid"] as? String != uid { throw BackendError.usernameTaken }
        let batch = db.batch()
        batch.setData(["uid": uid], forDocument: db.collection("usernames").document(name))
        batch.updateData(["username": name], forDocument: db.collection("profiles").document(uid))
        if let old = snap.me?.username, !old.isEmpty, old != name { batch.deleteDocument(db.collection("usernames").document(old)) }
        do { try await batch.commit() } catch {
            let ns = error as NSError
            // Lost a race for the name: the rules refuse the second claim.
            if ns.domain == FirestoreErrorDomain, ns.code == FirestoreErrorCode.permissionDenied.rawValue { throw BackendError.usernameTaken }
            throw error
        }
    }

    func signOut() { try? Auth.auth().signOut() }

    func deleteAccount(password: String) async throws {
        guard let user = Auth.auth().currentUser, let email = user.email else { throw BackendError.notSignedIn }
        let uid = user.uid
        do { try await user.reauthenticate(with: EmailAuthProvider.credential(withEmail: email, password: password)) }
        catch { throw Self.friendly(error) }
        deleting = true          // stops "finish the half-made account" from rebuilding what we're deleting
        defer { deleting = false }
        // 1. Stop any lock involving me, so nobody is left locked by a ghost.
        try await setBlockingEnabled(false)
        for b in snap.blocks where b.fromId == uid && b.isRunning(at: .now) { try await endBlock(b.id) }
        // 2. Leave groups, take back every permission, then remove everything of mine.
        for g in snap.groups { if g.iAmInvited { try await respondToGroupInvite(g.id, accept: false) } else { try await leaveGroup(g.id) } }
        let batch = db.batch()
        for d in permissionDocs where (d.data()["blockee"] as? String) == uid { batch.deleteDocument(d.reference) }
        for d in friendshipDocs { batch.deleteDocument(d.reference) }
        for d in try await db.collection("activity").whereField("toId", isEqualTo: uid).getDocuments().documents { batch.deleteDocument(d.reference) }
        for d in snap.blocks where d.status == .ended { batch.deleteDocument(db.collection("blocks").document(d.id)) }
        for r in requestDocs { batch.deleteDocument(r.reference) }
        batch.deleteDocument(db.collection("pushTokens").document(uid))
        if let name = snap.me?.username, !name.isEmpty { batch.deleteDocument(db.collection("usernames").document(name)) }
        if !snap.inviteCode.isEmpty { batch.deleteDocument(db.collection("inviteCodes").document(snap.inviteCode)) }
        batch.deleteDocument(db.collection("profiles").document(uid))
        batch.deleteDocument(db.collection("users").document(uid))
        do { try await batch.commit() } catch { throw refused(error, "Couldn't remove your data.") }
        try await user.delete()
    }

    // MARK: - Friends

    func addFriend(usernameOrCode: String) async throws {
        guard let me else { throw BackendError.notSignedIn }
        let q = usernameOrCode.trimmingCharacters(in: .whitespaces)
        var otherId: String?
        if q.uppercased().hasPrefix("OFF-") {
            otherId = try await db.collection("inviteCodes").document(q.uppercased()).getDocument().data()?["uid"] as? String
        } else if let name = BlockRules.cleanUsername(q.replacingOccurrences(of: "@", with: "")) {
            otherId = try await db.collection("usernames").document(name).getDocument().data()?["uid"] as? String
        }
        guard let other = otherId else { throw BackendError.userNotFound }
        guard other != me else { throw BackendError.message("That's you.") }
        let ref = db.collection("friendships").document(Self.pairId(me, other))
        let existing = try await ref.getDocument()
        if existing.exists {
            let x = existing.data() ?? [:]
            if x["status"] as? String == "accepted" { throw BackendError.alreadyFriends }
            if x["requestedBy"] as? String != me {            // they had asked me already: just say yes
                try await ref.updateData(["status": "accepted"]); return
            }
            throw BackendError.message("Already asked.")
        }
        do {
            try await ref.setData(["members": [me, other].sorted(), "status": "pending", "requestedBy": me,
                                   "createdAt": FieldValue.serverTimestamp()])
        } catch { throw refused(error, "Couldn't send that request.") }
    }

    func respondToFriendRequest(from id: String, accept: Bool) async throws {
        guard let me else { throw BackendError.notSignedIn }
        let ref = db.collection("friendships").document(Self.pairId(me, id))
        do { if accept { try await ref.updateData(["status": "accepted"]) } else { try await ref.delete() } }
        catch { throw refused(error, "Couldn't answer that request.") }
    }

    func removeFriend(_ id: String) async throws {
        guard let me else { throw BackendError.notSignedIn }
        try await endLocks(with: id)
        let batch = db.batch()
        batch.deleteDocument(db.collection("permissions").document("\(me)_\(id)"))
        batch.deleteDocument(db.collection("friendships").document(Self.pairId(me, id)))
        do { try await batch.commit() } catch { throw refused(error, "Couldn't remove them.") }
    }

    /// Mute is just on this phone. (Without a server there's nothing to mute at the source.)
    func setMuted(_ id: String, muted: Bool) async throws {
        var set = Set(UserDefaults.standard.stringArray(forKey: "mutedFriends") ?? [])
        if muted { set.insert(id) } else { set.remove(id) }
        UserDefaults.standard.set(Array(set), forKey: "mutedFriends")
        if let me { rebuildFriends(me: me) }
    }

    func report(userId: String, reason: String) async throws {
        guard let me else { throw BackendError.notSignedIn }
        try await db.collection("reports").addDocument(data: ["reporter": me, "reported": userId, "reason": String(reason.prefix(100)), "at": FieldValue.serverTimestamp()])
    }

    private static func pairId(_ a: String, _ b: String) -> String { a < b ? "\(a)_\(b)" : "\(b)_\(a)" }

    // MARK: - Locks

    func sendBlock(to id: String, duration: BlockDuration, message: String?, groupId: String?) async throws {
        guard let me else { throw BackendError.notSignedIn }
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let t = trimmed, t.count > BlockRules.messageMaxLength { throw BlockRules.Failure.messageTooLong }
        let until: Bool
        let minutes: Int          // 0 means "until the locker unlocks it" (no expiry)
        switch duration {
        case .minutes(let m):
            guard (1...BlockRules.maxLockMinutes).contains(m) else { throw BlockRules.Failure.badDuration }
            until = false; minutes = m
        case .untilUnlocked: until = true; minutes = 0
        }
        let ref = db.collection("blocks").document()
        var data: [String: Any] = ["members": [me, id], "fromId": me, "toId": id, "untilUnlocked": until, "lockMinutes": minutes,
                                   "startedAt": FieldValue.serverTimestamp(), "status": "active"]
        if let groupId { data["groupId"] = groupId }
        if let trimmed, !trimmed.isEmpty { data["message"] = trimmed }
        let batch = db.batch()
        batch.setData(data, forDocument: ref)
        batch.setData(["blockId": ref.documentID, "fromId": me, "startedAt": FieldValue.serverTimestamp(), "lockMinutes": minutes],
                      forDocument: db.collection("activeBlocks").document(id))
        do { try await batch.commit() } catch {
            throw refused(error, "Couldn't lock them. They may not have said yes, may already be locked, or have blocking off.")
        }
        notifyPush(kind: "block", blockId: ref.documentID, toId: id)
    }

    func endBlock(_ blockId: String) async throws {
        guard let b = snap.blocks.first(where: { $0.id == blockId }) else { return }
        let batch = db.batch()
        batch.updateData(["status": "ended", "endedAt": FieldValue.serverTimestamp(), "endReason": "unlockedBySender"],
                         forDocument: db.collection("blocks").document(blockId))
        batch.deleteDocument(db.collection("activeBlocks").document(b.toId))
        do { try await batch.commit() } catch { throw refused(error, "Couldn't unlock.") }
        notifyPush(kind: "unblock", blockId: blockId, toId: b.toId)
    }

    func emergencyUnblock(blockId: String) async throws {
        guard let me, let b = snap.blocks.first(where: { $0.id == blockId }) else { return }
        try BlockRules.validateEmergency(usedToday: snap.emergencyUsedToday)
        let batch = db.batch()
        batch.updateData(["status": "ended", "endedAt": FieldValue.serverTimestamp(), "endReason": "emergency"], forDocument: db.collection("blocks").document(blockId))
        batch.deleteDocument(db.collection("activeBlocks").document(me))
        batch.updateData(["emergency": ["day": Self.utcDay(), "count": snap.emergencyUsedToday + 1]], forDocument: db.collection("users").document(me))
        batch.setData(activity("emergencyUnblock", to: b.fromId, group: b.groupId),
                      forDocument: db.collection("activity").document("\(blockId)_emergencyUnblock"))
        do { try await batch.commit() } catch { throw refused(error, "Couldn't do the emergency unblock.") }
        notifyPush(kind: "activity", blockId: blockId, toId: b.fromId)
    }

    func setBlockingEnabled(_ on: Bool) async throws {
        guard let me else { throw BackendError.notSignedIn }
        let batch = db.batch()
        let userRef = db.collection("users").document(me)
        batch.updateData(["blockingEnabled": on], forDocument: userRef)
        var told = Set<String>()
        var ended: Block?
        if !on, let b = snap.blocks.first(where: { $0.toId == me && $0.status == .active && $0.isRunning(at: .now) }) {
            ended = b
            batch.updateData(["status": "ended", "endedAt": FieldValue.serverTimestamp(), "endReason": "turnedOff"], forDocument: db.collection("blocks").document(b.id))
            batch.deleteDocument(db.collection("activeBlocks").document(me))
            batch.setData(activity("blockingTurnedOff", to: b.fromId, group: b.groupId), forDocument: db.collection("activity").document("\(b.id)_blockingTurnedOff"))
            told.insert(b.fromId)
        }
        // Tell everyone I've let lock me, either way, so nobody is surprised.
        for blocker in blockersWhoMayLockMe() where !told.contains(blocker) {
            batch.setData(activity(on ? "blockingTurnedOn" : "blockingTurnedOff", to: blocker, group: nil), forDocument: db.collection("activity").document())
        }
        do { try await batch.commit() } catch { throw refused(error, "Couldn't change that.") }
        if !on, let b = ended { notifyPush(kind: "activity", blockId: b.id, toId: b.fromId) }
    }

    func reportScreenTimeRevoked() async throws {
        guard me != nil else { return }
        let batch = db.batch()
        for blocker in blockersWhoMayLockMe() {
            batch.setData(activity("screenTimeRevoked", to: blocker, group: nil), forDocument: db.collection("activity").document())
        }
        try await batch.commit()
    }

    private func blockersWhoMayLockMe() -> [String] {
        guard let me else { return [] }
        return permissionDocs.compactMap { d -> String? in
            let x = d.data(); return (x["blockee"] as? String) == me ? x["blocker"] as? String : nil }
    }

    private func activity(_ kind: String, to: String, group: String?) -> [String: Any] {
        var d: [String: Any] = ["kind": kind, "actorId": me ?? "", "toId": to, "at": FieldValue.serverTimestamp()]
        if let group { d["groupId"] = group }
        return d
    }

    /// Ends every lock between me and `other` (I unlock mine; I withdraw from theirs), so removing a friend leaves nothing running.
    private func endLocks(with other: String) async throws {
        guard let me else { return }
        for b in snap.blocks where b.status == .active && b.isRunning(at: .now) {
            if b.fromId == me && b.toId == other { try await endBlock(b.id) }
            if b.fromId == other && b.toId == me { try await withdraw(from: b) }
        }
    }

    /// I take back permission for the person who locked me: the lock ends at once and they're told (one batch).
    private func withdraw(from b: Block) async throws {
        guard let me else { return }
        let batch = db.batch()
        batch.updateData(["status": "ended", "endedAt": FieldValue.serverTimestamp(), "endReason": "withdrawn"], forDocument: db.collection("blocks").document(b.id))
        batch.deleteDocument(db.collection("activeBlocks").document(me))
        batch.setData(activity("withdrew", to: b.fromId, group: b.groupId), forDocument: db.collection("activity").document("\(b.id)_withdrew"))
        if let g = b.groupId { batch.deleteDocument(db.collection("groupPermissions").document("\(g)__\(me)__\(b.fromId)")) }
        else { batch.deleteDocument(db.collection("permissions").document("\(me)_\(b.fromId)")) }
        try await batch.commit()
        notifyPush(kind: "activity", blockId: b.id, toId: b.fromId)
    }

    // MARK: - Permission

    func setPermission(for id: String, allow: Bool, choseApps: Bool) async throws {
        guard let me else { throw BackendError.notSignedIn }
        let ref = db.collection("permissions").document("\(me)_\(id)")
        if allow {
            guard choseApps else { throw BackendError.message("Pick at least one app first.") }
            do {
                try await ref.setData(["blockee": me, "blocker": id, "members": [me, id], "createdAt": FieldValue.serverTimestamp()])
            } catch { throw refused(error, "Couldn't save that. You two need to be friends.") }
            return
        }
        if let b = snap.blocks.first(where: { $0.fromId == id && $0.toId == me && $0.groupId == nil && $0.isRunning(at: .now) }) {
            try await withdraw(from: b)     // ends the lock, deletes the permission, tells them
        } else {
            let batch = db.batch()
            batch.deleteDocument(ref)
            batch.setData(activity("withdrew", to: id, group: nil), forDocument: db.collection("activity").document())
            do { try await batch.commit() } catch { throw refused(error, "Couldn't take it back.") }
        }
    }

    func requestUnblock(blockId: String, ask: UnblockAsk, message: String?) async throws {
        guard let me, let b = snap.blocks.first(where: { $0.id == blockId }) else { return }
        let askData: [String: Any]
        switch ask {
        case .minutes(let m):
            try BlockRules.validateBreak(minutes: m)
            askData = ["kind": "minutes", "minutes": m]
        case .indefinitely: askData = ["kind": "indefinitely"]
        }
        let note = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let note, note.count > BlockRules.messageMaxLength { throw BlockRules.Failure.messageTooLong }
        var fields: [String: Any] = ["ask": askData, "status": "pending", "createdAt": FieldValue.serverTimestamp()]
        if let note, !note.isEmpty { fields["message"] = note }
        let ref = db.collection("unblockRequests").document(blockId)
        do {
            if let old = snap.requests.first(where: { $0.blockId == blockId }) {
                // One open ask at a time. A new one is fine after "not now", or once an approved break has run out.
                let breakOver = old.status == .approved && !b.isPaused(at: .now)
                guard old.status == .declined || breakOver else { return }
                if (note?.isEmpty ?? true) { fields["message"] = FieldValue.delete() }
                try await ref.updateData(fields)
            } else {
                fields.merge(["blockId": blockId, "fromId": me, "toId": b.fromId, "members": [me, b.fromId]]) { a, _ in a }
                try await ref.setData(fields)
            }
        } catch { throw refused(error, "Couldn't send that ask.") }
        notifyPush(kind: "ask", blockId: blockId, toId: b.fromId)
    }

    func respondToUnblockRequest(_ id: String, approve: Bool) async throws {
        guard let r = snap.requests.first(where: { $0.id == id && $0.status == .pending }) else { return }
        let batch = db.batch()
        batch.updateData(["status": approve ? "approved" : "declined"], forDocument: db.collection("unblockRequests").document(id))
        if approve {
            let blockRef = db.collection("blocks").document(r.blockId)
            switch r.ask {
            case .indefinitely:
                batch.updateData(["status": "ended", "endedAt": FieldValue.serverTimestamp(), "endReason": "requestApproved"], forDocument: blockRef)
                batch.deleteDocument(db.collection("activeBlocks").document(r.fromId))
            case .minutes(let m):
                batch.updateData(["pausedAt": FieldValue.serverTimestamp(), "pauseMinutes": m], forDocument: blockRef)
            }
        }
        do { try await batch.commit() } catch { throw refused(error, "Couldn't answer that.") }
        notifyPush(kind: "answer", blockId: r.blockId, toId: r.fromId)
    }

    // MARK: - Groups

    func createGroup(name: String, inviteIds: [String]) async throws {
        guard let me else { throw BackendError.notSignedIn }
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n.count <= BlockRules.groupNameMaxLength else { throw BackendError.message("Give it a short name.") }
        guard inviteIds.count < BlockRules.groupMaxMembers else { throw BackendError.message("That's too many people.") }
        do {
            try await db.collection("groups").document().setData(["name": n, "createdBy": me, "members": [me], "invited": inviteIds,
                                                                   "createdAt": FieldValue.serverTimestamp()])
        } catch { throw refused(error, "Couldn't make the group.") }
    }

    func respondToGroupInvite(_ groupId: String, accept: Bool) async throws {
        guard let me, let d = groupDocs.first(where: { $0.documentID == groupId }) else { return }
        let members = d.data()["members"] as? [String] ?? []
        let invited = (d.data()["invited"] as? [String] ?? []).filter { $0 != me }
        do {
            try await db.collection("groups").document(groupId).updateData(["members": accept ? members + [me] : members, "invited": invited])
        } catch { throw refused(error, "Couldn't answer that invite.") }
    }

    func leaveGroup(_ groupId: String) async throws {
        guard let me, let d = groupDocs.first(where: { $0.documentID == groupId }) else { return }
        for b in snap.blocks where b.groupId == groupId && b.status == .active && b.isRunning(at: .now) {
            if b.fromId == me { try await endBlock(b.id) }
            if b.toId == me { try await withdraw(from: b) }
        }
        let members = (d.data()["members"] as? [String] ?? []).filter { $0 != me }
        let batch = db.batch()
        for p in groupPermissionDocs where (p.data()["groupId"] as? String) == groupId && (p.data()["blockee"] as? String) == me {
            batch.deleteDocument(p.reference)
        }
        if members.isEmpty { batch.deleteDocument(d.reference) }
        else { batch.updateData(["members": members], forDocument: d.reference) }
        do { try await batch.commit() } catch { throw refused(error, "Couldn't leave the group.") }
    }

    func setGroupPermission(groupId: String, memberId: String, allow: Bool, choseApps: Bool) async throws {
        guard let me else { throw BackendError.notSignedIn }
        let ref = db.collection("groupPermissions").document("\(groupId)__\(me)__\(memberId)")
        if allow {
            guard choseApps else { throw BackendError.message("Pick at least one app first.") }
            do {
                try await ref.setData(["groupId": groupId, "blockee": me, "blocker": memberId, "members": [me, memberId],
                                       "createdAt": FieldValue.serverTimestamp()])
            } catch { throw refused(error, "Couldn't save that.") }
            return
        }
        if let b = snap.blocks.first(where: { $0.fromId == memberId && $0.toId == me && $0.groupId == groupId && $0.isRunning(at: .now) }) {
            try await withdraw(from: b)
        } else {
            let batch = db.batch()
            batch.deleteDocument(ref)
            batch.setData(activity("withdrew", to: memberId, group: nil), forDocument: db.collection("activity").document())
            do { try await batch.commit() } catch { throw refused(error, "Couldn't take it back.") }
        }
    }

    // MARK: - Push

    /// The Firestore documents above are the truth. Pushing the news to a closed app needs a relay outside Firebase
    /// (see docs/instant-block.md); until that exists the other person's app learns about it when it is open.
    private func notifyPush(kind: String, blockId: String, toId: String) {
        PushRelay.notify(kind: kind, id: blockId)
    }

    func registerDevice(token: String) {
        guard let me else { return }
        Task { try? await db.collection("pushTokens").document(me).setData(["token": token, "at": FieldValue.serverTimestamp()]) }
    }

    /// Sends the caller's Firebase ID token so a relay can prove who is asking. Used by PushRelay.
    func idToken() async -> String? { try? await Auth.auth().currentUser?.getIDToken() }
}

/// Tells the push relay (a small Cloudflare Worker, docs/instant-block.md) that something just happened, so the other phone
/// can be woken even if the app is closed. The relay re-checks everything against Firestore AS THE CALLER, so this call
/// carries no authority of its own: it only carries the caller's login token and the id of the document.
/// Does nothing until AppConfig.pushRelayURL is set. Failures are ignored: the Firestore write already happened.
enum PushRelay {
    static func notify(kind: String, id: String) {
        guard let base = AppConfig.pushRelayURL else { return }
        Task {
            guard let token = try? await Auth.auth().currentUser?.getIDToken() else { return }
            var req = URLRequest(url: base.appendingPathComponent("notify"))
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["kind": kind, "id": id])
            req.timeoutInterval = 10
            if let (_, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode != 200 {
                dlog("push relay refused or failed for \(kind)")
            }
        }
    }
}
#endif
