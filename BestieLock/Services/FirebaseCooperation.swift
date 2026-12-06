#if canImport(FirebaseAuth) && canImport(FirebaseFirestore)
import Foundation
import FirebaseAuth
import FirebaseFirestore

extension FirebaseBackend {
    private var cooperationDB: Firestore { Firestore.firestore() }
    private func cooperationUID() throws -> String {
        guard let uid = Auth.auth().currentUser?.uid else { throw BackendError.notSignedIn }
        return uid
    }
    private func promises(_ group: String) -> CollectionReference {
        cooperationDB.collection("groups").document(group).collection("commitments")
    }

    func cooperation(tableID: String, afterID: String?) async throws -> CooperationSnapshot {
        let uid = try cooperationUID()
        // Query exactly the authorized audience; private promises cannot be listed by other table members.
        var query: Query = promises(tableID).whereField("audience", arrayContains: uid).order(by: FieldPath.documentID()).limit(to: 21)
        if let afterID { query = query.start(after: [afterID]) }
        let docs = try await query.getDocuments(source: .server)
        var result = CooperationSnapshot(fetchedAt: .now, hasMore: docs.documents.count > 20,
                                          nextCursor: docs.documents.count > 20 ? docs.documents[19].documentID : nil)
        for doc in docs.documents.prefix(20) {
            let data = doc.data()
            guard let title = data["title"] as? String,
                  let activity = (data["activity"] as? String).flatMap(FocusActivity.init(rawValue:)),
                  let cadence = (data["cadence"] as? String).flatMap(CommitmentCadence.init(rawValue:)),
                  let target = data["target"] as? Int, let owner = data["ownerID"] as? String,
                  let audience = data["audience"] as? [String], let at = data["createdAt"] as? Timestamp else { continue }
            let promise = FocusCommitment(id: doc.documentID, title: title, activity: activity, cadence: cadence,
                                          target: target, createdAt: at.dateValue(), archived: data["archived"] as? Bool ?? false,
                                          groupID: tableID, ownerID: owner, audience: audience)
            result.commitments.append(promise)
            let period = SharedPeriod.number(for: cadence, at: .now)
            // Reads only on explicit refresh/open, never while a person is focusing.
            async let members = doc.reference.collection("participants").limit(to: 21).getDocuments(source: .server)
            async let totals = doc.reference.collection("periods").whereField("period", isEqualTo: period).limit(to: 21).getDocuments(source: .server)
            async let entries = doc.reference.collection("entries")
                .whereField("occurredAt", isGreaterThanOrEqualTo: Timestamp(date: TableRules.weekStart().addingTimeInterval(-7 * 86400)))
                .order(by: "occurredAt", descending: true).limit(to: 101).getDocuments(source: .server)
            let (m, p, e) = try await (members, totals, entries)
            result.historyLimited = (result.historyLimited ?? false) || m.documents.count > 20 || p.documents.count > 20 || e.documents.count > 100
            for d in m.documents.prefix(20) {
                if let at = d.data()["joinedAt"] as? Timestamp {
                    result.members.append(CommitmentMember(commitmentID: doc.documentID, userID: d.documentID, joinedAt: at.dateValue()))
                }
            }
            for d in p.documents.prefix(20) {
                let x = d.data()
                if let user = x["userID"] as? String, let period = x["period"] as? Int {
                    result.periods.append(CommitmentPeriod(commitmentID: doc.documentID, userID: user, period: period,
                                                           done: x["done"] as? Int ?? 0, partly: x["partly"] as? Int ?? 0,
                                                           notToday: x["notToday"] as? Int ?? 0, lastEntryID: x["lastEntryID"] as? String ?? ""))
                }
            }
            for d in e.documents.prefix(100) {
                let x = d.data()
                if let user = x["userID"] as? String, let outcome = (x["outcome"] as? String).flatMap(Outcome.init(rawValue:)),
                   let at = x["occurredAt"] as? Timestamp, let period = x["period"] as? Int {
                    result.entries.append(CommitmentEntry(id: d.documentID, groupID: tableID, commitmentID: doc.documentID,
                                                          userID: user, outcome: outcome, occurredAt: at.dateValue(), period: period,
                                                          minutes: x["minutes"] as? Int ?? 0))
                }
            }
        }
        let room = try await cooperationDB.collection("groups").document(tableID).collection("nook").document("main").getDocument(source: .server)
        if let data = room.data() { result.nook = Self.decodeNook(data) }
        result.hasMore = result.nextCursor != nil || (result.historyLimited ?? false)
        return result
    }

    func createCommitment(_ commitment: FocusCommitment) async throws {
        let uid = try cooperationUID()
        guard let group = commitment.groupID, commitment.ownerID == uid else { throw BackendError.notSignedIn }
        let ref = promises(group).document(commitment.id)
        let existing = try await ref.getDocument(source: .server)
        if existing.exists { return } // Never rewrite metadata on a replay.
        try await ref.setData(["title": commitment.title, "activity": commitment.activity.rawValue, "cadence": commitment.cadence.rawValue,
                               "target": commitment.target, "ownerID": uid, "audience": commitment.audience ?? [uid],
                               "archived": false, "createdAt": FieldValue.serverTimestamp()])
    }

    func joinCommitment(tableID: String, commitmentID: String) async throws {
        let uid = try cooperationUID()
        let ref = promises(tableID).document(commitmentID).collection("participants").document(uid)
        if try await ref.getDocument(source: .server).exists { return }
        try await ref.setData(["userID": uid, "joinedAt": FieldValue.serverTimestamp()])
    }

    func recordCommitment(_ entry: CommitmentEntry) async throws {
        let uid = try cooperationUID()
        guard entry.userID == uid else { throw BackendError.notSignedIn }
        let ref = promises(entry.groupID).document(entry.commitmentID)
        let item = ref.collection("entries").document(entry.id)
        let period = ref.collection("periods").document(uid + "_" + String(entry.period))
        let source = String(entry.id.dropFirst(uid.count + 1))
        let group = cooperationDB.collection("groups").document(entry.groupID)
        let roomRef = group.collection("nook").document("main")
        let awardID = entry.commitmentID + "_" + uid + "_" + String(entry.period)
        let awardRef = group.collection("roomAwards").document(awardID)
        do {
            _ = try await cooperationDB.runTransaction { transaction, error in
                do {
                    if try transaction.getDocument(item).exists { return nil }
                    let old = try transaction.getDocument(period).data() ?? [:]
                    let promise = try transaction.getDocument(ref).data() ?? [:]
                    let done = (old["done"] as? Int ?? 0) + (entry.outcome == .done ? 1 : 0)
                    let target = promise["target"] as? Int ?? 1
                    var room: NookProgress?
                    if done >= target, try !transaction.getDocument(awardRef).exists {
                        let previous = try transaction.getDocument(roomRef).data()
                        var progress = previous.map(Self.decodeNook) ?? NookProgress()
                        let previousRewards = progress.unlocked
                        let members = try transaction.getDocument(group).data()?["members"] as? [String] ?? []
                        let candidate = members.contains(entry.legacyUserID ?? "") ? (entry.legacyUserID ?? uid) : uid
                        let days = try transaction.getDocument(group.collection("streaks").document(candidate)).data()?["days"] as? Int ?? 0
                        if days > progress.legacyDays { progress.legacyDays = days; progress.legacyUserID = candidate }
                        if previous == nil { progress.style = .legacy(days: progress.legacyDays) }
                        progress.keptPromises += 1
                        progress.style.welcomeNewFurniture(from: previousRewards, to: progress.unlocked)
                        progress.lastAwardID = awardID
                        room = progress
                    }
                    // All reads precede writes. The entry, period, one-time award and room advance atomically.
                    transaction.setData(["userID": uid, "sourceID": source, "outcome": entry.outcome.rawValue,
                                         "occurredAt": Timestamp(date: entry.occurredAt), "period": entry.period,
                                         "minutes": entry.minutes, "at": FieldValue.serverTimestamp()], forDocument: item)
                    transaction.setData(["userID": uid, "period": entry.period, "done": done,
                                         "partly": (old["partly"] as? Int ?? 0) + (entry.outcome == .partly ? 1 : 0),
                                         "notToday": (old["notToday"] as? Int ?? 0) + (entry.outcome == .no ? 1 : 0),
                                         "lastEntryID": entry.id], forDocument: period)
                    if let room {
                        transaction.setData(["userID": uid, "commitmentID": entry.commitmentID, "period": entry.period,
                                             "at": FieldValue.serverTimestamp()], forDocument: awardRef)
                        transaction.setData(Self.nookFields(room), forDocument: roomRef)
                    }
                    return nil
                } catch let failure as NSError { error?.pointee = failure; return nil }
            }
        } catch {
            // Optimistic mobile transactions can race with another delivery of this exact intent.
            // A confirmed existing entry is success; never try to rewrite or increment it again.
            if let saved = try? await item.getDocument(source: .server), saved.exists,
               saved.data()?["userID"] as? String == uid,
               saved.data()?["outcome"] as? String == entry.outcome.rawValue { return }
            throw error
        }
    }

    func decorateNook(tableID: String, style: NookStyle, legacyUserID: String?) async throws {
        let uid = try cooperationUID()
        let group = cooperationDB.collection("groups").document(tableID)
        let ref = group.collection("nook").document("main")
        _ = try await cooperationDB.runTransaction { transaction, error in
            do {
                var room = try transaction.getDocument(ref).data().map(Self.decodeNook) ?? NookProgress()
                let members = try transaction.getDocument(group).data()?["members"] as? [String] ?? []
                let candidate = members.contains(legacyUserID ?? "") ? (legacyUserID ?? uid) : uid
                let days = try transaction.getDocument(group.collection("streaks").document(candidate)).data()?["days"] as? Int ?? 0
                if days > room.legacyDays { room.legacyDays = days; room.legacyUserID = candidate }
                room.style = style
                transaction.setData(Self.nookFields(room), forDocument: ref)
                return nil
            } catch let failure as NSError { error?.pointee = failure; return nil }
        }
    }

    private nonisolated static func decodeNook(_ data: [String: Any]) -> NookProgress {
        let values = data["style"] as? [String: Any] ?? [:]
        let decorations = Set(NookDecoration.allCases.filter { values[$0.rawValue] as? Bool == true })
        let style = NookStyle(theme: (values["theme"] as? String).flatMap(NookRoomTheme.init(rawValue:)) ?? .library,
                              decorations: decorations, accessory: (values["accessory"] as? String).flatMap(NibAccessory.init(rawValue:)) ?? .none)
        return NookProgress(keptPromises: data["keptPromises"] as? Int ?? 0, legacyDays: data["legacyDays"] as? Int ?? 0,
                            legacyUserID: data["legacyUserID"] as? String ?? "", lastAwardID: data["lastAwardID"] as? String ?? "",
                            style: style, updatedAt: (data["updatedAt"] as? Timestamp)?.dateValue() ?? .distantPast)
    }

    private nonisolated static func nookFields(_ room: NookProgress) -> [String: Any] {
        var style: [String: Any] = ["theme": room.style.theme.rawValue, "accessory": room.style.accessory.rawValue]
        for item in NookDecoration.allCases { style[item.rawValue] = room.style.decorations.contains(item) }
        return ["keptPromises": room.keptPromises, "legacyDays": room.legacyDays, "legacyUserID": room.legacyUserID,
                "lastAwardID": room.lastAwardID, "style": style, "updatedAt": FieldValue.serverTimestamp()]
    }

    func changeCommitment(tableID: String, commitmentID: String, audience: [String], archived: Bool) async throws {
        _ = try cooperationUID()
        let ref = promises(tableID).document(commitmentID)
        // Transactions require a connection: privacy changes aren't silently queued offline.
        _ = try await cooperationDB.runTransaction { transaction, error in
            do {
                _ = try transaction.getDocument(ref)
                transaction.updateData(["audience": audience, "archived": archived], forDocument: ref)
                return nil
            } catch let failure as NSError { error?.pointee = failure; return nil }
        }
    }
}
#endif
