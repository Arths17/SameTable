import Foundation

/// In-memory backend with fake friends and one fake table, for previews and the Simulator without Firebase.
/// Follows the same limits as the real rules (TableRules), so the UI sees realistic errors.
final class MockBackend: BackendService {
    private var s = Snapshot()
    private var onUpdate: ((Snapshot) -> Void)?
    private var isSignedIn = false
    private var takenUsernames: Set<String> = ["maya", "dev", "juno", "sam", "priya"]
    private let people: [String: UserProfile] = [
        "maya": .init(id: "u-maya", username: "maya", displayName: "Maya"),
        "dev": .init(id: "u-dev", username: "dev", displayName: "Dev"),
        "juno": .init(id: "u-juno", username: "juno", displayName: "Juno"),
    ]
    private var lastSend: [String: Date] = [:]
    #if DEBUG
    var simulateOfflineCheckOut = false
    var simulateOfflineCooperation = false
    #endif

    var signedIn: Bool { isSignedIn }
    var userID: String? { s.me?.id }

    func start(onUpdate: @escaping (Snapshot) -> Void) { self.onUpdate = onUpdate; push() }
    func finishProfile() async throws {}
    private func push() { s.signedIn = isSignedIn; onUpdate?(s) }

    #if DEBUG
    func seedCooperationPreview() {
        let me = UserProfile(id: "u-me", username: "preview", displayName: "Alex")
        isSignedIn = true
        s.me = me
        s.signedIn = true
        s.friends = people.values.map { Friend(profile: $0, state: .accepted) }
        let group = "preview-table"
        s.tables = [StudyTable(id: group, name: "The evening table", members: [me, people["maya"]!, people["dev"]!], invited: [])]
        let c = FocusCommitment(id: "preview-promise", title: "Make room for a good book", activity: .reading, cadence: .weekly,
                                target: 2, createdAt: Date.now.addingTimeInterval(-86400), archived: false,
                                groupID: group, ownerID: me.id, audience: [me.id, "u-maya", "u-dev"])
        let number = SharedPeriod.number(for: .weekly, at: .now)
        shared[group] = CooperationSnapshot(commitments: [c], members: [
            CommitmentMember(commitmentID: c.id, userID: me.id, joinedAt: .now),
            CommitmentMember(commitmentID: c.id, userID: "u-maya", joinedAt: .now)
        ], periods: [CommitmentPeriod(commitmentID: c.id, userID: "u-maya", period: number, done: 1, partly: 1, notToday: 0, lastEntryID: "u-maya_read")],
        entries: [CommitmentEntry(id: "u-maya_read", groupID: group, commitmentID: c.id, userID: "u-maya", outcome: .done,
                                  occurredAt: Date.now.addingTimeInterval(-3600), period: number, minutes: 25)], fetchedAt: .now,
        nook: NookProgress(keptPromises: 7, style: NookStyle(decorations: [.rug, .fern, .bookshelf], accessory: .scarf), updatedAt: .now))
    }
    #endif

    private var shared: [String: CooperationSnapshot] = [:]
    private var nookAwards: [String: Set<String>] = [:]
    func cooperation(tableID: String, afterID: String?) async throws -> CooperationSnapshot {
        #if DEBUG
        if simulateOfflineCooperation { throw BackendError.message("Preview: offline") }
        #endif
        guard let uid = s.me?.id, s.tables.contains(where: { $0.id == tableID && $0.members.contains(where: { $0.id == uid }) }) else { throw BackendError.notSignedIn }
        var result = shared[tableID] ?? CooperationSnapshot()
        result.fetchedAt = .now
        return result.visible(to: uid, blocked: [])
    }
    func createCommitment(_ commitment: FocusCommitment) async throws {
        #if DEBUG
        if simulateOfflineCooperation { throw BackendError.message("Preview: offline") }
        #endif
        guard let group = commitment.groupID, commitment.ownerID == s.me?.id else { throw BackendError.notSignedIn }
        var value = shared[group] ?? CooperationSnapshot()
        if !value.commitments.contains(where: { $0.id == commitment.id }) { value.commitments.append(commitment) }
        shared[group] = value
    }
    func joinCommitment(tableID: String, commitmentID: String) async throws {
        #if DEBUG
        if simulateOfflineCooperation { throw BackendError.message("Preview: offline") }
        #endif
        guard let uid = s.me?.id, var value = shared[tableID],
              value.commitments.contains(where: { $0.id == commitmentID && ($0.audience ?? []).contains(uid) && !$0.archived }) else { throw BackendError.notSignedIn }
        if !value.joined(commitmentID, userID: uid) {
            value.members.append(CommitmentMember(commitmentID: commitmentID, userID: uid, joinedAt: .now))
        }
        shared[tableID] = value
    }
    func recordCommitment(_ entry: CommitmentEntry) async throws {
        #if DEBUG
        if simulateOfflineCheckOut || simulateOfflineCooperation { throw BackendError.message("Preview: offline") }
        #endif
        guard let uid = s.me?.id, uid == entry.userID, var value = shared[entry.groupID],
              value.joined(entry.commitmentID, userID: uid),
              value.commitments.contains(where: { $0.id == entry.commitmentID && !$0.archived && ($0.audience ?? []).contains(uid) }) else { throw BackendError.notSignedIn }
        if value.entries.contains(where: { $0.id == entry.id }) { return }
        value.entries.append(entry)
        let index = value.periods.firstIndex { $0.commitmentID == entry.commitmentID && $0.userID == uid && $0.period == entry.period }
        var period = index.map { value.periods[$0] } ?? CommitmentPeriod(commitmentID: entry.commitmentID, userID: uid, period: entry.period, done: 0, partly: 0, notToday: 0, lastEntryID: entry.id)
        period.done += entry.outcome == .done ? 1 : 0
        period.partly += entry.outcome == .partly ? 1 : 0
        period.notToday += entry.outcome == .no ? 1 : 0
        period.lastEntryID = entry.id
        if let index { value.periods[index] = period } else { value.periods.append(period) }
        if let commitment = value.commitments.first(where: { $0.id == entry.commitmentID }), period.done >= commitment.target {
            let award = commitment.id + "_" + uid + "_" + String(entry.period)
            if !(nookAwards[entry.groupID] ?? []).contains(award) {
                var room = value.nook ?? NookProgress()
                let previousRewards = room.unlocked
                let legacy = s.tables.first { $0.id == entry.groupID }?.streaks.max { $0.value.days < $1.value.days }
                if let legacy, legacy.value.days > room.legacyDays { room.legacyDays = legacy.value.days; room.legacyUserID = legacy.key }
                if value.nook == nil { room.style = .legacy(days: room.legacyDays) }
                room.keptPromises += 1
                room.style.welcomeNewFurniture(from: previousRewards, to: room.unlocked)
                room.lastAwardID = award
                room.updatedAt = .now
                value.nook = room
                nookAwards[entry.groupID, default: []].insert(award)
            }
        }
        shared[entry.groupID] = value
    }
    func decorateNook(tableID: String, style: NookStyle, legacyUserID: String?) async throws {
        #if DEBUG
        if simulateOfflineCooperation { throw BackendError.message("Preview: offline") }
        #endif
        guard let uid = s.me?.id, let table = s.tables.first(where: { $0.id == tableID && $0.members.contains(where: { $0.id == uid }) }) else { throw BackendError.notSignedIn }
        var value = shared[tableID] ?? CooperationSnapshot()
        var room = value.nook ?? NookProgress()
        let legacy = table.streaks.max { $0.value.days < $1.value.days }
        if let legacy, legacy.value.days > room.legacyDays { room.legacyDays = legacy.value.days; room.legacyUserID = legacy.key }
        guard style.allowed(by: room.unlocked) else { throw FocusStateError.invalidDecoration }
        room.style = style
        room.updatedAt = .now
        value.nook = room
        shared[tableID] = value
    }
    func changeCommitment(tableID: String, commitmentID: String, audience: [String], archived: Bool) async throws {
        #if DEBUG
        if simulateOfflineCooperation { throw BackendError.message("Preview: offline") }
        #endif
        guard var value = shared[tableID], let i = value.commitments.firstIndex(where: { $0.id == commitmentID }), value.commitments[i].ownerID == s.me?.id else { throw BackendError.notSignedIn }
        guard let uid = s.me?.id, audience.contains(uid), Set(audience).isSubset(of: Set(value.commitments[i].audience ?? [])) else { throw BackendError.notSignedIn }
        value.commitments[i].audience = audience
        value.commitments[i].archived = archived
        shared[tableID] = value
    }

    // MARK: Accounts

    func signUp(email: String, password: String, displayName: String) async throws {
        guard email.contains("@"), password.count >= 6 else { throw BackendError.message("Use a real email and 6+ characters.") }
        seed(name: displayName)
    }
    func signIn(email: String, password: String) async throws {
        guard email.contains("@"), password.count >= 6 else { throw BackendError.message("Wrong email or password.") }
        seed(name: email.split(separator: "@").first.map(String.init)?.capitalized ?? "Me")
    }
    func sendPasswordReset(email: String) async throws {}
    func signOut() { isSignedIn = false; s = Snapshot(); shared = [:]; nookAwards = [:]; push() }
    func deleteAccount(password: String) async throws { signOut() }

    private func seed(name: String) {
        isSignedIn = true
        s.me = .init(id: "u-me", username: "", displayName: name)
        s.inviteCode = "TBL-MACK"
        s.friends = [Friend(profile: people["maya"]!, state: .accepted), Friend(profile: people["dev"]!, state: .accepted)]
        push()
    }

    func claimUsername(_ raw: String) async throws {
        guard let name = TableRules.cleanUsername(raw) else { throw BackendError.invalidUsername }
        guard !takenUsernames.contains(name) else { throw BackendError.usernameTaken }
        takenUsernames.insert(name)
        s.me?.username = name
        push()
    }

    // MARK: Friends

    func addFriend(usernameOrCode: String) async throws {
        let q = usernameOrCode.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "@", with: "")
        guard let p = people[q] else { throw BackendError.userNotFound }
        guard !s.friends.contains(where: { $0.id == p.id }) else { throw BackendError.alreadyFriends }
        s.friends.append(Friend(profile: p, state: .outgoingRequest)); push()
    }
    func respondToFriendRequest(from id: String, accept: Bool) async throws {
        guard let i = s.friends.firstIndex(where: { $0.id == id }) else { return }
        if accept { s.friends[i].state = .accepted } else { s.friends.remove(at: i) }
        push()
    }
    func removeFriend(_ id: String) async throws { s.friends.removeAll { $0.id == id }; push() }
    func setMuted(_ id: String, muted: Bool) async throws {
        if let i = s.friends.firstIndex(where: { $0.id == id }) { s.friends[i].muted = muted; push() }
    }
    func report(userId: String, reason: String, kind: ReportKind, groupId: String?, excerpt: String?) async throws {}
    func block(_ userId: String) async throws {
        if let p = s.friends.first(where: { $0.id == userId })?.profile ?? people.values.first(where: { $0.id == userId }) { s.blocked.append(p) }
        s.friends.removeAll { $0.id == userId }; push()
    }
    func unblock(_ userId: String) async throws { s.blocked.removeAll { $0.id == userId }; push() }

    // MARK: Tables

    func createTable(name: String, inviteIds: [String]) async throws {
        guard let me = s.me else { throw BackendError.notSignedIn }
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n.count <= TableRules.tableNameMax else { throw BackendError.message("Give the table a short name.") }
        guard inviteIds.count < TableRules.tableMax else { throw BackendError.message("A table seats \(TableRules.tableMax), you included.") }
        let invited = inviteIds.compactMap { id in s.friends.first { $0.id == id }?.profile }
        s.tables.append(StudyTable(id: UUID().uuidString, name: n, members: [me], invited: invited)); push()
    }
    func respondToTableInvite(_ tableId: String, accept: Bool) async throws {
        guard let i = s.tables.firstIndex(where: { $0.id == tableId }), let me = s.me else { return }
        s.tables[i].iAmInvited = false
        if accept { s.tables[i].members.append(me) } else { s.tables.remove(at: i) }
        push()
    }
    func leaveTable(_ tableId: String) async throws { s.tables.removeAll { $0.id == tableId }; push() }
    func watchTable(_ tableId: String?) {}

    // MARK: Sessions

    private func index(_ id: String) throws -> Int {
        guard let i = s.tables.firstIndex(where: { $0.id == id }) else { throw BackendError.message("No such table.") }
        return i
    }
    private func seat(goal: String, locked: Bool) throws -> Seat {
        let g = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !g.isEmpty else { throw BackendError.message("Say what you'll get done first.") }
        guard g.count <= TableRules.goalMax else { throw BackendError.message("Keep it under \(TableRules.goalMax) characters.") }
        return Seat(id: s.me?.id ?? "u-me", goal: g, joinedAt: .now, outcome: .pending, note: "", lockedMyself: locked, lastBeat: .now)
    }

    func startSession(tableId: String, minutes: Int, goal: String, lockedMyself: Bool) async throws -> String {
        let i = try index(tableId)
        guard (TableRules.minMinutes...TableRules.maxMinutes).contains(minutes) else { throw BackendError.message("15 minutes to 4 hours.") }
        if let live = s.tables[i].live, live.isOpen(at: .now) { throw BackendError.message("Someone already has this table going.") }
        let sid = UUID().uuidString
        s.tables[i].live = LiveSession(id: sid, hostId: s.me?.id ?? "", startedAt: .now, plannedMinutes: minutes, seats: [try seat(goal: goal, locked: lockedMyself)])
        push()
        return sid
    }
    func sitDown(tableId: String, goal: String, lockedMyself: Bool) async throws -> String {
        let i = try index(tableId)
        guard var live = s.tables[i].live, live.isOpen(at: .now) else { throw BackendError.message("That table has closed.") }
        live.seats.append(try seat(goal: goal, locked: lockedMyself))
        s.tables[i].live = live; push()
        return live.id
    }
    func beat(tableId: String, sessionId: String) async throws {
        guard let i = try? index(tableId), var live = s.tables[i].live, let k = live.seats.firstIndex(where: { $0.id == s.me?.id }) else { return }
        live.seats[k].lastBeat = .now; s.tables[i].live = live; push()
    }
    func checkOut(tableId: String, sessionId: String, outcome: Outcome, note: String, studiedMinutes: Int) async throws {
        #if DEBUG
        if simulateOfflineCheckOut { throw BackendError.message("Preview: offline") }
        #endif
        let i = try index(tableId)
        guard var live = s.tables[i].live, let k = live.seats.firstIndex(where: { $0.id == s.me?.id }) else { return }
        guard live.seats[k].outcome == .pending else { throw BackendError.message("You already answered.") }
        live.seats[k].outcome = outcome; live.seats[k].note = String(note.prefix(TableRules.noteMax))
        s.tables[i].live = live
        if outcome != .no, let me = s.me {
            let today = TableRules.utcDay()
            var st = s.tables[i].streaks[me.id] ?? Streak(days: 0, lastDay: today, weekNo: TableRules.weekNo(day: today), weekMinutes: 0, lastSessionId: "")
            st.days = st.lastDay == today && st.days > 0 ? st.days : (st.lastDay == today - 1 ? st.days + 1 : 1)
            st.lastDay = today; st.weekMinutes += studiedMinutes; st.lastSessionId = sessionId
            s.tables[i].streaks[me.id] = st
        }
        push()
    }
    func closeTable(tableId: String) async throws { let i = try index(tableId); s.tables[i].live = nil; push() }

    func send(_ kind: NoteKind, to id: String, in tableId: String, text: String) async throws {
        let key = "\(kind.rawValue)-\(id)"
        let gap: TimeInterval = kind == .nudge ? 600 : 60
        if let last = lastSend[key], Date.now.timeIntervalSince(last) < gap {
            throw BackendError.message(kind == .nudge ? "Easy. One nudge every 10 minutes." : "Give them a minute before the next cheer.")
        }
        lastSend[key] = .now
    }
    func deleteNote(_ noteId: String, in tableId: String) async throws {
        if let i = try? index(tableId) { s.tables[i].notes.removeAll { $0.id == noteId }; push() }
    }
    func recap(tableId: String) async throws -> Recap {
        Recap(weekStart: TableRules.weekStart(), sessions: 0, minutes: 0, rows: [])
    }
}
