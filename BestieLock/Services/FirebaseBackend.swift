#if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseFirestore)
import Foundation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

/// Real backend on the free Spark plan: no Cloud Functions. The app reads with Firestore listeners and writes
/// straight to Firestore. firestore.rules is the whole security model, and firebase-tests/ proves it in the emulator.
/// Anything that must happen "together" (a session, the open-table marker and the host's seat) is one batch.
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
    private var blockDocs: [QueryDocumentSnapshot] = []
    private var memberGroupDocs: [QueryDocumentSnapshot] = []
    private var invitedGroupDocs: [QueryDocumentSnapshot] = []
    private var groupDocs: [QueryDocumentSnapshot] { memberGroupDocs + invitedGroupDocs }
    // Per-table pieces (live table, seats, beats, streaks, notes), merged into `snap.tables`.
    private struct LiveRaw { var sessionId: String; var hostId: String; var startedAt: Date; var minutes: Int }
    private var tableListeners: [String: [ListenerRegistration]] = [:]
    private var seatListeners: [String: ListenerRegistration] = [:]
    private var beatListener: ListenerRegistration?
    private var watched: String?
    private var liveByTable: [String: LiveRaw] = [:]
    private var seatsByTable: [String: [Seat]] = [:]
    private var beatsByTable: [String: [String: Date]] = [:]
    private var streaksByTable: [String: [String: Streak]] = [:]
    private var notesByTable: [String: [Note]] = [:]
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
    var userID: String? { Auth.auth().currentUser?.uid }
    private var me: String? { Auth.auth().currentUser?.uid }

    // MARK: - Lifecycle

    func start(onUpdate: @escaping (Snapshot) -> Void) {
        self.onUpdate = onUpdate
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            guard let self else { return }
            self.detach()
            self.profiles = [:]; self.friendshipDocs = []; self.blockDocs = []; self.memberGroupDocs = []; self.invitedGroupDocs = []
            self.resetTables()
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
                self.rebuildTables(me: uid)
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
        listen(db.collection("userBlocks").whereField("blocker", isEqualTo: uid), "blocked people") { [weak self] docs in
            self?.blockDocs = docs; self?.loadProfiles(me: uid)
        }
        listen(db.collection("groups").whereField("members", arrayContains: uid), "tables") { [weak self] docs in
            self?.memberGroupDocs = docs; self?.syncTableListeners(me: uid); self?.loadProfiles(me: uid)
        }
        listen(db.collection("groups").whereField("invited", arrayContains: uid), "table invites") { [weak self] docs in
            self?.invitedGroupDocs = docs; self?.loadProfiles(me: uid)
        }
    }

    private func loadProfiles(me: String) {
        var ids = Set<String>()
        for d in friendshipDocs { (d.data()["members"] as? [String])?.forEach { ids.insert($0) } }
        for d in groupDocs { for k in ["members", "invited"] { (d.data()[k] as? [String])?.forEach { ids.insert($0) } } }
        for notes in notesByTable.values { notes.forEach { ids.insert($0.fromId) } }
        for d in blockDocs { if let b = d.data()["blocked"] as? String { ids.insert(b) } }
        ids.remove(me)
        let missing = ids.filter { profiles[$0] == nil }
        func rebuild() { rebuildFriends(me: me); rebuildTables(me: me) }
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
        let muted = Set(UserDefaults.standard.stringArray(forKey: "mutedFriends") ?? [])
        snap.blocked = blockDocs.compactMap { ($0.data()["blocked"] as? String).flatMap { profiles[$0] } }.sorted { $0.displayName < $1.displayName }
        snap.friends = friendshipDocs.compactMap { d in
            let x = d.data()
            guard let members = x["members"] as? [String], let other = members.first(where: { $0 != me }),
                  let profile = profiles[other], let status = x["status"] as? String else { return nil }
            let state: FriendshipState = status == "accepted" ? .accepted : ((x["requestedBy"] as? String) == me ? .outgoingRequest : .incomingRequest)
            return Friend(profile: profile, state: state, muted: muted.contains(other))
        }
        push()
    }

    // MARK: - Per-table listeners

    private func resetTables() {
        tableListeners.values.forEach { $0.forEach { $0.remove() } }
        seatListeners.values.forEach { $0.remove() }
        beatListener?.remove()
        tableListeners = [:]; seatListeners = [:]; beatListener = nil; watched = nil
        liveByTable = [:]; seatsByTable = [:]; beatsByTable = [:]; streaksByTable = [:]; notesByTable = [:]
    }

    private func syncTableListeners(me: String) {
        let ids = Set(memberGroupDocs.map { $0.documentID })
        for id in tableListeners.keys where !ids.contains(id) {
            tableListeners[id]?.forEach { $0.remove() }; tableListeners[id] = nil
            seatListeners[id]?.remove(); seatListeners[id] = nil
            liveByTable[id] = nil; seatsByTable[id] = nil; beatsByTable[id] = nil; streaksByTable[id] = nil; notesByTable[id] = nil
        }
        for id in ids where tableListeners[id] == nil { attachTable(id, me: me) }
    }

    private func attachTable(_ g: String, me: String) {
        let ref = db.collection("groups").document(g)
        var regs: [ListenerRegistration] = []
        regs.append(ref.collection("live").document("now").addSnapshotListener { [weak self] doc, error in
            guard let self else { return }
            if let error { dlog("live \(g): \(error)"); return }
            let d = doc?.data(with: .estimate)
            if let d, let sid = d["sessionId"] as? String, let host = d["hostId"] as? String,
               let at = (d["startedAt"] as? Timestamp)?.dateValue(), let m = d["plannedMinutes"] as? Int {
                let changed = self.liveByTable[g]?.sessionId != sid
                self.liveByTable[g] = LiveRaw(sessionId: sid, hostId: host, startedAt: at, minutes: m)
                if changed { self.attachSeats(g, sid) }
            } else {
                self.liveByTable[g] = nil
                self.seatListeners[g]?.remove(); self.seatListeners[g] = nil
                self.seatsByTable[g] = nil; self.beatsByTable[g] = nil
                if self.watched == g { self.refreshBeats() }
            }
            self.rebuildTables(me: me)
        })
        regs.append(ref.collection("streaks").addSnapshotListener { [weak self] qs, error in
            guard let self, let qs else { if let error { dlog("streaks \(g): \(error)") }; return }
            var out: [String: Streak] = [:]
            for d in qs.documents {
                let x = d.data()
                if let days = x["days"] as? Int, let last = x["lastDay"] as? Int, let wk = x["weekNo"] as? Int,
                   let wm = x["weekMinutes"] as? Int, let sid = x["lastSessionId"] as? String {
                    out[d.documentID] = Streak(days: days, lastDay: last, weekNo: wk, weekMinutes: wm, lastSessionId: sid)
                }
            }
            self.streaksByTable[g] = out
            self.rebuildTables(me: me)
        })
        regs.append(ref.collection("notes").whereField("toId", isEqualTo: me).addSnapshotListener { [weak self] qs, error in
            guard let self, let qs else { if let error { dlog("notes \(g): \(error)") }; return }
            self.notesByTable[g] = qs.documents.compactMap { d in
                let x = d.data(with: .estimate)
                guard let kind = (x["kind"] as? String).flatMap(NoteKind.init(rawValue:)), let from = x["fromId"] as? String,
                      let text = x["text"] as? String, let at = (x["at"] as? Timestamp)?.dateValue() else { return nil }
                return Note(id: d.documentID, kind: kind, fromId: from, text: text, at: at)
            }.sorted { $0.at > $1.at }
            self.loadProfiles(me: me)
        })
        tableListeners[g] = regs
    }

    private func attachSeats(_ g: String, _ sid: String) {
        seatListeners[g]?.remove()
        guard let me else { return }
        seatListeners[g] = db.collection("groups").document(g).collection("sessions").document(sid).collection("seats")
            .addSnapshotListener { [weak self] qs, error in
                guard let self, let qs else { if let error { dlog("seats \(g): \(error)") }; return }
                self.seatsByTable[g] = qs.documents.compactMap { d in
                    let x = d.data(with: .estimate)
                    guard let goal = x["goal"] as? String, let at = (x["joinedAt"] as? Timestamp)?.dateValue() else { return nil }
                    return Seat(id: d.documentID, goal: goal, joinedAt: at,
                                outcome: (x["outcome"] as? String).flatMap(Outcome.init(rawValue:)) ?? .pending,
                                note: x["note"] as? String ?? "", lockedMyself: x["lockedMyself"] as? Bool ?? false, lastBeat: nil)
                }
                self.rebuildTables(me: me)
            }
        if watched == g { refreshBeats() }
    }

    func watchTable(_ tableId: String?) {
        guard watched != tableId else { return }
        watched = tableId
        refreshBeats()
    }

    private func refreshBeats() {
        beatListener?.remove(); beatListener = nil
        guard let g = watched, let sid = liveByTable[g]?.sessionId, let me else { return }
        beatListener = db.collection("groups").document(g).collection("sessions").document(sid).collection("beats")
            .addSnapshotListener { [weak self] qs, error in
                guard let self, let qs else { if let error { dlog("beats \(g): \(error)") }; return }
                var out: [String: Date] = [:]
                for d in qs.documents { if let at = (d.data(with: .estimate)["at"] as? Timestamp)?.dateValue() { out[d.documentID] = at } }
                self.beatsByTable[g] = out
                self.rebuildTables(me: me)
            }
    }

    private func rebuildTables(me: String) {
        guard let mine = snap.me else { return }
        func profile(_ id: String) -> UserProfile? { id == me ? mine : profiles[id] }
        snap.tables = groupDocs.map { d in
            let x = d.data()
            let g = d.documentID
            let memberIds = x["members"] as? [String] ?? []
            let invitedIds = x["invited"] as? [String] ?? []
            var live: LiveSession?
            if let raw = liveByTable[g] {
                let beats = beatsByTable[g] ?? [:]
                let seats = (seatsByTable[g] ?? []).map { s -> Seat in var s = s; s.lastBeat = beats[s.id]; return s }.sorted { $0.joinedAt < $1.joinedAt }
                live = LiveSession(id: raw.sessionId, hostId: raw.hostId, startedAt: raw.startedAt, plannedMinutes: raw.minutes, seats: seats)
            }
            return StudyTable(id: g, name: x["name"] as? String ?? "Table", members: memberIds.compactMap(profile),
                              invited: invitedIds.filter { $0 != me }.compactMap(profile), iAmInvited: invitedIds.contains(me),
                              live: live, streaks: streaksByTable[g] ?? [:], notes: notesByTable[g] ?? [])
        }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        push()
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
            batch.setData(["inviteCode": code, "timeZone": TimeZone.current.identifier, "createdAt": FieldValue.serverTimestamp()],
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
        return "TBL-" + String((0..<4).map { _ in alphabet.randomElement()! })
    }

    func claimUsername(_ raw: String) async throws {
        guard let name = TableRules.cleanUsername(raw) else { throw BackendError.invalidUsername }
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
        // 1. Leave every table (and clear my streaks there), answer invites.
        for t in snap.tables { if t.iAmInvited { try await respondToTableInvite(t.id, accept: false) } else { try await leaveTable(t.id) } }
        // 2. Remove everything of mine.
        let batch = db.batch()
        for d in friendshipDocs { batch.deleteDocument(d.reference) }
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
        if q.uppercased().hasPrefix("TBL-") {
            otherId = try await db.collection("inviteCodes").document(q.uppercased()).getDocument().data()?["uid"] as? String
        } else if let name = TableRules.cleanUsername(q.replacingOccurrences(of: "@", with: "")) {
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
        let batch = db.batch()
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

    func report(userId: String, reason: String, kind: ReportKind, groupId: String?, excerpt: String?) async throws {
        guard let me else { throw BackendError.notSignedIn }
        var d: [String: Any] = ["reporter": me, "reported": userId, "reason": String(reason.prefix(100)), "kind": kind.rawValue, "at": FieldValue.serverTimestamp()]
        if let groupId { d["groupId"] = groupId }
        if let excerpt, !excerpt.isEmpty { d["excerpt"] = String(excerpt.prefix(120)) }
        do { try await db.collection("reports").addDocument(data: d) } catch { throw refused(error, "Couldn't send that report.") }
    }

    func block(_ userId: String) async throws {
        guard let me else { throw BackendError.notSignedIn }
        let batch = db.batch()
        batch.setData(["blocker": me, "blocked": userId, "at": FieldValue.serverTimestamp()], forDocument: db.collection("userBlocks").document("\(me)_\(userId)"))
        if friendshipDocs.contains(where: { $0.documentID == Self.pairId(me, userId) }) {
            batch.deleteDocument(db.collection("friendships").document(Self.pairId(me, userId)))
        }
        do { try await batch.commit() } catch { throw refused(error, "Couldn't block them.") }
    }

    func unblock(_ userId: String) async throws {
        guard let me else { throw BackendError.notSignedIn }
        try await db.collection("userBlocks").document("\(me)_\(userId)").delete()
    }

    private static func pairId(_ a: String, _ b: String) -> String { a < b ? "\(a)_\(b)" : "\(b)_\(a)" }

    // MARK: - Tables

    private func table(_ id: String) -> DocumentReference { db.collection("groups").document(id) }

    func createTable(name: String, inviteIds: [String]) async throws {
        guard let me else { throw BackendError.notSignedIn }
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n.count <= TableRules.tableNameMax else { throw BackendError.message("Give the table a short name.") }
        guard inviteIds.count < TableRules.tableMax else { throw BackendError.message("A table seats \(TableRules.tableMax), you included.") }
        do {
            try await db.collection("groups").document().setData(["name": n, "createdBy": me, "members": [me], "invited": inviteIds,
                                                                   "createdAt": FieldValue.serverTimestamp()])
        } catch { throw refused(error, "Couldn't set up the table.") }
    }

    func respondToTableInvite(_ tableId: String, accept: Bool) async throws {
        guard let me, let d = groupDocs.first(where: { $0.documentID == tableId }) else { return }
        let members = d.data()["members"] as? [String] ?? []
        let invited = (d.data()["invited"] as? [String] ?? []).filter { $0 != me }
        do { try await table(tableId).updateData(["members": accept ? members + [me] : members, "invited": invited]) }
        catch { throw refused(error, accept ? "That table is full." : "Couldn't answer that invite.") }
    }

    func leaveTable(_ tableId: String) async throws {
        guard let me, let d = groupDocs.first(where: { $0.documentID == tableId }) else { return }
        let members = (d.data()["members"] as? [String] ?? []).filter { $0 != me }
        let batch = db.batch()
        batch.deleteDocument(table(tableId).collection("streaks").document(me))
        if members.isEmpty { batch.deleteDocument(d.reference) } else { batch.updateData(["members": members], forDocument: d.reference) }
        do { try await batch.commit() } catch { throw refused(error, "Couldn't leave the table.") }
    }

    // MARK: - Sessions

    private func seatData(goal: String, lockedMyself: Bool) -> [String: Any] {
        ["goal": goal, "joinedAt": FieldValue.serverTimestamp(), "outcome": "pending", "note": "", "lockedMyself": lockedMyself]
    }
    private func cleanGoal(_ s: String) throws -> String {
        let g = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !g.isEmpty else { throw BackendError.message("Say what you'll get done first.") }
        guard g.count <= TableRules.goalMax else { throw BackendError.message("Keep it under \(TableRules.goalMax) characters.") }
        return g
    }

    func startSession(tableId: String, minutes: Int, goal: String, lockedMyself: Bool) async throws -> String {
        guard let me else { throw BackendError.notSignedIn }
        guard (TableRules.minMinutes...TableRules.maxMinutes).contains(minutes) else { throw BackendError.message("15 minutes to 4 hours.") }
        let goal = try cleanGoal(goal)
        let t = table(tableId)
        let sid = t.collection("sessions").document().documentID
        let batch = db.batch()
        batch.setData(["hostId": me, "startedAt": FieldValue.serverTimestamp(), "plannedMinutes": minutes], forDocument: t.collection("sessions").document(sid))
        batch.setData(["sessionId": sid, "hostId": me, "startedAt": FieldValue.serverTimestamp(), "plannedMinutes": minutes], forDocument: t.collection("live").document("now"))
        batch.setData(seatData(goal: goal, lockedMyself: lockedMyself), forDocument: t.collection("sessions").document(sid).collection("seats").document(me))
        do { try await batch.commit() } catch { throw refused(error, "Someone already has this table going.") }
        return sid
    }

    func sitDown(tableId: String, goal: String, lockedMyself: Bool) async throws -> String {
        guard let me else { throw BackendError.notSignedIn }
        guard let sid = liveByTable[tableId]?.sessionId else { throw BackendError.message("That table has closed.") }
        let goal = try cleanGoal(goal)
        do { try await table(tableId).collection("sessions").document(sid).collection("seats").document(me).setData(seatData(goal: goal, lockedMyself: lockedMyself)) }
        catch { throw refused(error, "That table has closed.") }
        return sid
    }

    func beat(tableId: String, sessionId: String) async throws {
        guard let me else { throw BackendError.notSignedIn }
        try await table(tableId).collection("sessions").document(sessionId).collection("beats").document(me).setData(["at": FieldValue.serverTimestamp()])
    }

    func checkOut(tableId: String, sessionId: String, outcome: Outcome, note: String, studiedMinutes: Int) async throws {
        guard let me else { throw BackendError.notSignedIn }
        guard outcome != .pending else { return }
        let t = table(tableId)
        let seat = t.collection("sessions").document(sessionId).collection("seats").document(me)
        let current = try await seat.getDocument(source: .server)
        if let saved = current.data()?["outcome"] as? String, saved != Outcome.pending.rawValue {
            // A previous attempt may have reached the server before the app was terminated.
            return
        }
        let text = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TableRules.noteMax))
        let planned = liveByTable[tableId]?.sessionId == sessionId ? (liveByTable[tableId]?.minutes ?? TableRules.maxMinutes) : TableRules.maxMinutes
        // The seat answer is what matters. The streak rides along when the rules accept it, and is skipped if they don't.
        if outcome != .no, let streak = nextStreak(tableId: tableId, sessionId: sessionId, minutes: min(max(0, studiedMinutes), planned)) {
            let batch = db.batch()
            batch.updateData(["outcome": outcome.rawValue, "note": text], forDocument: seat)
            batch.setData(streak, forDocument: t.collection("streaks").document(me))
            do { try await batch.commit(); return } catch { dlog("streak write refused: \(error)") }
        }
        do { try await seat.updateData(["outcome": outcome.rawValue, "note": text]) }
        catch { throw refused(error, "Couldn't save that. You may have answered already.") }
    }

    private func nextStreak(tableId: String, sessionId: String, minutes: Int) -> [String: Any]? {
        guard let me else { return nil }
        let today = TableRules.utcDay(), week = TableRules.weekNo(day: today)
        let old = streaksByTable[tableId]?[me]
        if let old, old.lastSessionId == sessionId { return nil }
        var days = 1, wm = minutes
        if let old {
            days = old.lastDay == today ? old.days : (old.lastDay == today - 1 ? old.days + 1 : 1)
            wm = (old.weekNo == week ? old.weekMinutes : 0) + minutes
        }
        return ["days": days, "lastDay": today, "weekNo": week, "weekMinutes": wm, "lastSessionId": sessionId]
    }

    func closeTable(tableId: String) async throws {
        do { try await table(tableId).collection("live").document("now").delete() }
        catch { throw refused(error, "Only the person who pulled up the first chair can close it early.") }
    }

    func send(_ kind: NoteKind, to id: String, in tableId: String, text: String) async throws {
        guard let me else { throw BackendError.notSignedIn }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= TableRules.noteMax else { throw BackendError.message("Keep it short.") }
        let batch = db.batch()
        let g = table(tableId)
        batch.setData(["kind": kind.rawValue, "fromId": me, "toId": id, "text": t, "at": FieldValue.serverTimestamp()], forDocument: g.collection("notes").document())
        batch.setData(["kind": kind.rawValue, "fromId": me, "toId": id, "at": FieldValue.serverTimestamp()], forDocument: g.collection("marks").document("\(kind.rawValue)_\(me)_\(id)"))
        do { try await batch.commit() }
        catch { throw refused(error, kind == .nudge ? "That didn't go through. One nudge every 10 minutes, to anyone." : "That didn't go through. Try again in a minute.") }
    }

    func deleteNote(_ noteId: String, in tableId: String) async throws {
        try await table(tableId).collection("notes").document(noteId).delete()
    }

    func recap(tableId: String) async throws -> Recap {
        let start = TableRules.weekStart()
        let sessions = try await table(tableId).collection("sessions").whereField("startedAt", isGreaterThanOrEqualTo: Timestamp(date: start))
            .order(by: "startedAt").limit(to: 40).getDocuments().documents
        var rows: [String: RecapRow] = [:]
        var total = 0
        let names = Dictionary(uniqueKeysWithValues: (snap.tables.first { $0.id == tableId }?.members ?? []).map { ($0.id, $0.displayName) })
        for s in sessions {
            let planned = s.data()["plannedMinutes"] as? Int ?? 0
            for seat in try await s.reference.collection("seats").getDocuments().documents {
                let x = seat.data()
                let outcome = (x["outcome"] as? String).flatMap(Outcome.init(rawValue:)) ?? .pending
                var r = rows[seat.documentID] ?? RecapRow(id: seat.documentID, name: names[seat.documentID] ?? "Someone", sessions: 0, finished: 0, partly: 0, minutes: 0)
                r.sessions += 1
                if outcome == .done { r.finished += 1 } else if outcome == .partly { r.partly += 1 }
                r.minutes += planned
                total += planned
                rows[seat.documentID] = r
            }
        }
        return Recap(weekStart: start, sessions: sessions.count, minutes: total, rows: rows.values.sorted { $0.minutes > $1.minutes })
    }
}
#endif
