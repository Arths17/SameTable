#if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseFirestore) && canImport(FirebaseFunctions)
import Foundation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
import AuthenticationServices

/// Real backend. Reads come from Firestore listeners, every write is a Cloud Function call
/// (the security rules deny client writes; see firestore.rules).
final class FirebaseBackend: BackendService {
    private let db = Firestore.firestore()
    private let functions = Functions.functions()
    private var onUpdate: ((Snapshot) -> Void)?
    private var authHandle: AuthStateDidChangeListenerHandle?
    private var listeners: [ListenerRegistration] = []

    // Raw pieces, merged into one Snapshot.
    private var snap = Snapshot()
    private var profiles: [String: UserProfile] = [:]
    private var friendshipDocs: [QueryDocumentSnapshot] = []
    private var uid: String? { Auth.auth().currentUser?.uid }

    var signedIn: Bool { Auth.auth().currentUser != nil }

    func start(onUpdate: @escaping (Snapshot) -> Void) {
        self.onUpdate = onUpdate
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            self?.detach()
            if let user { self?.attach(uid: user.uid) } else { self?.snap = Snapshot(); self?.push() }
        }
    }

    private func push() { onUpdate?(snap) }

    private func detach() { listeners.forEach { $0.remove() }; listeners = [] }

    // MARK: Listeners

    private func attach(uid: String) {
        listeners.append(db.collection("users").document(uid).addSnapshotListener { [weak self] doc, _ in
            guard let self, let d = doc?.data() else { return }
            self.snap.inviteCode = d["inviteCode"] as? String ?? ""
            self.snap.blockingEnabled = d["blockingEnabled"] as? Bool ?? true
            let e = d["emergency"] as? [String: Any]
            let tz = d["timeZone"] as? String ?? "UTC"
            let today = DateFormatter.dayKey(timeZone: tz).string(from: .now)
            self.snap.emergencyUsedToday = (e?["day"] as? String) == today ? (e?["count"] as? Int ?? 0) : 0
            self.push()
        })
        listeners.append(db.collection("profiles").document(uid).addSnapshotListener { [weak self] doc, _ in
            guard let self, let d = doc?.data() else { return }
            self.snap.me = UserProfile(id: uid, username: d["username"] as? String ?? "", displayName: d["displayName"] as? String ?? "")
            self.push()
        })
        listeners.append(db.collection("friendships").whereField("members", arrayContains: uid).addSnapshotListener { [weak self] qs, _ in
            guard let self, let qs else { return }
            self.friendshipDocs = qs.documents
            self.loadProfiles(for: qs.documents, me: uid)
        })
        listeners.append(db.collection("blocks").whereField("members", arrayContains: uid)
            .order(by: "startedAt", descending: true).limit(to: 50).addSnapshotListener { [weak self] qs, _ in
                guard let self, let qs else { return }
                self.snap.blocks = qs.documents.compactMap { Self.block(from: $0) }
                self.push()
            })
        listeners.append(db.collection("unblockRequests").whereField("members", arrayContains: uid)
            .order(by: "createdAt", descending: true).limit(to: 50).addSnapshotListener { [weak self] qs, _ in
                guard let self, let qs else { return }
                self.snap.requests = qs.documents.compactMap { Self.request(from: $0) }
                self.push()
            })
        listeners.append(db.collection("activity").whereField("toId", isEqualTo: uid)
            .order(by: "at", descending: true).limit(to: 50).addSnapshotListener { [weak self] qs, _ in
                guard let self, let qs else { return }
                self.snap.activity = qs.documents.compactMap { d in
                    let x = d.data()
                    guard let kind = (x["kind"] as? String).flatMap(ActivityKind.init(rawValue:)),
                          let actor = x["actorId"] as? String, let at = (x["at"] as? Timestamp)?.dateValue() else { return nil }
                    return Activity(id: d.documentID, actorId: actor, toId: uid, kind: kind, at: at)
                }
                self.push()
            })
    }

    private func loadProfiles(for docs: [QueryDocumentSnapshot], me: String) {
        let others = docs.compactMap { ($0.data()["members"] as? [String])?.first { $0 != me } }
        let missing = others.filter { profiles[$0] == nil }
        Task {
            for id in missing {
                if let d = try? await db.collection("profiles").document(id).getDocument().data() {
                    profiles[id] = UserProfile(id: id, username: d["username"] as? String ?? "", displayName: d["displayName"] as? String ?? "Someone")
                }
            }
            rebuildFriends(me: me)
        }
        if missing.isEmpty { rebuildFriends(me: me) }
    }

    private func rebuildFriends(me: String) {
        snap.friends = friendshipDocs.compactMap { d in
            let x = d.data()
            guard let members = x["members"] as? [String], let other = members.first(where: { $0 != me }),
                  let profile = profiles[other], let status = x["status"] as? String else { return nil }
            let state: FriendshipState = status == "accepted" ? .accepted : ((x["requestedBy"] as? String) == me ? .outgoingRequest : .incomingRequest)
            let muted = (x["muted"] as? [String: Bool])?[me] ?? false
            let partner = x["partner"] as? [String: [String: Any]] ?? [:]
            var partnership: Partnership?
            if !partner.isEmpty {
                partnership = Partnership(
                    iAgreed: partner[me]?["agreed"] as? Bool ?? false, theyAgreed: partner[other]?["agreed"] as? Bool ?? false,
                    iChoseApps: partner[me]?["choseApps"] as? Bool ?? false, theyChoseApps: partner[other]?["choseApps"] as? Bool ?? false)
            }
            return Friend(profile: profile, state: state, muted: muted, partnership: partnership)
        }
        push()
    }

    private static func block(from d: QueryDocumentSnapshot) -> Block? {
        let x = d.data()
        guard let from = x["fromId"] as? String, let to = x["toId"] as? String,
              let started = (x["startedAt"] as? Timestamp)?.dateValue(), let expires = (x["expiresAt"] as? Timestamp)?.dateValue(),
              let status = (x["status"] as? String).flatMap(BlockStatus.init(rawValue:)) else { return nil }
        let dur = x["duration"] as? [String: Any]
        let duration: BlockDuration = (dur?["kind"] as? String) == "untilUnlocked" ? .untilUnlocked : .minutes(dur?["minutes"] as? Int ?? 15)
        var b = Block(id: d.documentID, fromId: from, toId: to, duration: duration,
                      isPartnerBlock: x["isPartnerBlock"] as? Bool ?? false, startedAt: started, expiresAt: expires,
                      message: x["message"] as? String, status: status)
        b.endedAt = (x["endedAt"] as? Timestamp)?.dateValue()
        b.endReason = (x["endReason"] as? String).flatMap(EndReason.init(rawValue:))
        b.pausedUntil = (x["pausedUntil"] as? Timestamp)?.dateValue()
        return b
    }

    private static func request(from d: QueryDocumentSnapshot) -> UnblockRequest? {
        let x = d.data()
        guard let blockId = x["blockId"] as? String, let from = x["fromId"] as? String, let to = x["toId"] as? String,
              let status = (x["status"] as? String).flatMap(RequestStatus.init(rawValue:)),
              let at = (x["createdAt"] as? Timestamp)?.dateValue(), let ask = x["ask"] as? [String: Any] else { return nil }
        let a: UnblockAsk = (ask["kind"] as? String) == "indefinitely" ? .indefinitely : .minutes(ask["minutes"] as? Int ?? 15)
        return UnblockRequest(id: d.documentID, blockId: blockId, fromId: from, toId: to, ask: a, status: status, createdAt: at)
    }

    // MARK: Calls

    @discardableResult
    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> Any? {
        do {
            return try await functions.httpsCallable(name).call(data).data
        } catch {
            // Show the server's own wording ("They're already locked.") when it sent one.
            let ns = error as NSError
            if ns.domain == FunctionsErrorDomain, let msg = ns.userInfo[NSLocalizedDescriptionKey] as? String {
                throw BackendError.message(msg)
            }
            throw error
        }
    }

    // MARK: Accounts

    func signInForDevelopment(name: String) async throws {
        #if DEBUG
        try await Auth.auth().signInAnonymously()
        try await call("bootstrap", ["displayName": name, "timeZone": TimeZone.current.identifier])
        #else
        throw BackendError.message("Not available.")
        #endif
    }

    func signInWithApple(idToken: String, rawNonce: String) async throws {
        let cred = OAuthProvider.appleCredential(withIDToken: idToken, rawNonce: rawNonce, fullName: nil)
        let result = try await Auth.auth().signIn(with: cred)
        let name = result.user.displayName ?? "Friend"
        try await call("bootstrap", ["displayName": name, "timeZone": TimeZone.current.identifier])
    }

    func claimUsername(_ raw: String) async throws {
        guard BlockRules.cleanUsername(raw) != nil else { throw BackendError.invalidUsername }
        try await call("claimUsername", ["username": raw])
    }

    func signOut() { try? Auth.auth().signOut() }

    func deleteAccount() async throws {
        try await call("deleteAccount")
        try? Auth.auth().signOut()
    }

    // MARK: Friends

    func addFriend(usernameOrCode: String) async throws { try await call("addFriend", ["query": usernameOrCode]) }
    func respondToFriendRequest(from id: String, accept: Bool) async throws { try await call("respondFriend", ["fromId": id, "accept": accept]) }
    func removeFriend(_ id: String) async throws { try await call("removeFriend", ["friendId": id]) }
    func setMuted(_ id: String, muted: Bool) async throws { try await call("setMuted", ["friendId": id, "muted": muted]) }
    func report(userId: String, reason: String) async throws { try await call("reportUser", ["userId": userId, "reason": reason]) }

    // MARK: Blocks

    func sendBlock(to id: String, duration: BlockDuration, message: String?) async throws {
        var data: [String: Any] = ["toId": id]
        switch duration {
        case .minutes(let m): data["minutes"] = m
        case .untilUnlocked: data["untilUnlocked"] = true
        }
        if let message, !message.isEmpty { data["message"] = message }
        try await call("sendBlock", data)
    }
    func endBlock(_ blockId: String) async throws { try await call("endBlock", ["blockId": blockId]) }
    func emergencyUnblock(blockId: String) async throws { try await call("emergencyUnblock", ["blockId": blockId]) }
    func setBlockingEnabled(_ on: Bool) async throws { try await call("setBlockingEnabled", ["on": on]) }
    func reportScreenTimeRevoked() async throws { try await call("reportRevoked") }

    // MARK: Partners

    func setPartnership(with id: String, agree: Bool, choseApps: Bool) async throws {
        try await call("setPartnership", ["friendId": id, "agree": agree, "choseApps": choseApps])
    }
    func requestUnblock(blockId: String, ask: UnblockAsk) async throws {
        let a: [String: Any]
        switch ask {
        case .minutes(let m): a = ["kind": "minutes", "minutes": m]
        case .indefinitely: a = ["kind": "indefinitely"]
        }
        try await call("requestUnblock", ["blockId": blockId, "ask": a])
    }
    func respondToUnblockRequest(_ id: String, approve: Bool) async throws {
        try await call("respondUnblock", ["requestId": id, "approve": approve])
    }

    // MARK: Push

    func registerDevice(token: String) {
        guard signedIn else { return }
        Task { try? await call("registerDevice", ["token": token]) }
    }
}

private extension DateFormatter {
    static func dayKey(timeZone: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_CA")
        f.timeZone = TimeZone(identifier: timeZone) ?? .gmt
        f.dateFormat = "yyyy-MM-dd"
        return f
    }
}
#endif
