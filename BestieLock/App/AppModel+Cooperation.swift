import Foundation

extension AppModel {
    func cooperation(_ group: String) -> CooperationSnapshot {
        guard let uid = me?.id, let table = snapshot.tables.first(where: { $0.id == group }),
              table.members.contains(where: { $0.id == uid }) else { return CooperationSnapshot() }
        return (journal.state.cooperationCache?[group] ?? CooperationSnapshot()).visible(to: uid, blocked: blockedIds)
    }

    var sharedCommitments: [FocusCommitment] {
        guard let uid = me?.id else { return [] }
        var result = tables.flatMap { cooperation($0.id).commitments }.filter { !$0.archived }
        for mutation in journal.state.cooperationOutbox ?? [] where mutation.action == .create {
            if let c = mutation.commitment, c.ownerID == uid, table(c.groupID ?? "") != nil,
               !result.contains(where: { $0.id == c.id }) { result.append(c) }
        }
        return result
    }

    func progress(for commitment: FocusCommitment) -> Int {
        guard let group = commitment.groupID else { return commitment.progress(in: history, at: now) }
        return cooperation(group).progress(commitment, userID: me?.id ?? "", at: now)
    }

    func hasJoined(_ c: FocusCommitment) -> Bool {
        guard let group = c.groupID, let uid = me?.id else { return !c.isShared }
        return cooperation(group).joined(c.id, userID: uid)
            || (journal.state.cooperationOutbox ?? []).contains { $0.commitmentID == c.id && $0.action == .join }
    }

    func refreshCooperation(_ group: String, force: Bool = false, more: Bool = false) async {
        guard signedIn, table(group) != nil, !refreshingGroups.contains(group) else { return }
        if !force && !more && Date.now.timeIntervalSince(cooperation(group).fetchedAt) < 120 { return }
        let owner = journal.owner
        refreshingGroups.insert(group)
        defer { refreshingGroups.remove(group) }
        do {
            let previous = cooperation(group)
            var value = try await backend.cooperation(tableID: group, afterID: more ? previous.nextCursor : nil)
            if more {
                let ids = Set(value.commitments.map(\.id))
                value.commitments = previous.commitments.filter { !ids.contains($0.id) } + value.commitments
                value.members = previous.members.filter { !ids.contains($0.commitmentID) } + value.members
                value.periods = previous.periods.filter { !ids.contains($0.commitmentID) } + value.periods
                value.entries = previous.entries.filter { !ids.contains($0.commitmentID) } + value.entries
                value.historyLimited = (previous.historyLimited ?? false) || (value.historyLimited ?? false)
                value.hasMore = value.nextCursor != nil || (value.historyLimited ?? false)
            }
            guard journal.owner == owner, backend.userID == owner, table(group) != nil else { return }
            for mutation in journal.state.cooperationOutbox ?? [] where mutation.groupID == group && mutation.action == .create {
                if let c = mutation.commitment, !value.commitments.contains(where: { $0.id == c.id }) { value.commitments.append(c) }
            }
            try journal.update { state in
                var cache = state.cooperationCache ?? [:]
                cache[group] = value
                state.cooperationCache = cache
            }
            cooperationProblems[group] = nil
        } catch {
            guard journal.owner == owner, backend.userID == owner else { return }
            let failure = error as NSError
            if failure.domain.contains("Firestore") && failure.code == 7 {
                try? journal.update { $0.cooperationCache?[group] = nil }
            }
            cooperationProblems[group] = "Sharing isn't available right now. Saved work stays on this phone. Pull to refresh when connected."
        }
    }

    func refreshSharedHome() async {
        for table in tables { await refreshCooperation(table.id) }
        syncCooperation()
    }

    @discardableResult
    func createSharedCommitment(title: String, activity: FocusActivity, cadence: CommitmentCadence,
                                target: Int, group: String, audience: Set<String>) -> Bool {
        guard let uid = me?.id, let table = snapshot.tables.first(where: { $0.id == group }),
              table.members.contains(where: { $0.id == uid }) else { return false }
        let allowed = Set(table.members.map(\.id))
        let audience = audience.union([uid])
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard audience.isSubset(of: allowed), !title.isEmpty, title.count <= TableRules.goalMax, (1...7).contains(target) else {
            errorText = "Choose a short promise and people at this table."; return false
        }
        let c = FocusCommitment(id: UUID().uuidString, title: title, activity: activity, cadence: cadence, target: target,
                                createdAt: .now, archived: false, groupID: group, ownerID: uid, audience: audience.sorted())
        do {
            try journal.update { state in
                var queue = state.cooperationOutbox ?? []
                queue.append(CooperationMutation(action: .create, groupID: group, commitmentID: c.id, commitment: c))
                queue.append(CooperationMutation(action: .join, groupID: group, commitmentID: c.id))
                state.cooperationOutbox = queue
                var cache = state.cooperationCache ?? [:]
                var value = cache[group] ?? CooperationSnapshot()
                value.commitments.append(c)
                cache[group] = value
                state.cooperationCache = cache
            }
            syncCooperation()
            return true
        } catch { errorText = error.localizedDescription; return false }
    }

    func joinSharedCommitment(_ commitment: FocusCommitment) {
        guard let group = commitment.groupID, !hasJoined(commitment), (commitment.audience ?? []).contains(me?.id ?? "") else { return }
        do {
            try journal.update { state in
                var queue = state.cooperationOutbox ?? []
                queue.append(CooperationMutation(action: .join, groupID: group, commitmentID: commitment.id))
                state.cooperationOutbox = queue
            }
            syncCooperation()
        } catch { errorText = error.localizedDescription }
    }

    /// Asynchronous accountability: no simultaneous session and no private goal/note upload required.
    func checkInShared(_ commitment: FocusCommitment, outcome: Outcome) {
        guard let group = commitment.groupID, let uid = me?.id, hasJoined(commitment), outcome != .pending else { return }
        let date = Date.now
        let entry = CommitmentEntry(id: uid + "_" + UUID().uuidString, groupID: group, commitmentID: commitment.id,
                                    userID: uid, outcome: outcome, occurredAt: date,
                                    period: SharedPeriod.number(for: commitment.cadence, at: date), minutes: 0, legacyUserID: bestLegacyContributor(group))
        do {
            try journal.update { state in
                var queue = state.cooperationOutbox ?? []
                queue.append(CooperationMutation(action: .entry, groupID: group, commitmentID: commitment.id, entry: entry))
                state.cooperationOutbox = queue
            }
            syncCooperation()
        } catch { errorText = error.localizedDescription }
    }

    func changeSharedCommitment(_ c: FocusCommitment, audience: [String], archived: Bool) async -> Bool {
        guard let group = c.groupID, c.ownerID == me?.id else { return false }
        let owner = journal.owner
        let ok = await attempt { [backend] in
            try await backend.changeCommitment(tableID: group, commitmentID: c.id, audience: audience, archived: archived)
        }
        guard owner == journal.owner, backend.userID == owner else { return false }
        if ok {
            await refreshCooperation(group, force: true)
            dailyReminder.reconcile(owner: journal.owner, hasCommitments: !commitments.isEmpty)
        }
        return ok
    }

    func bestLegacyContributor(_ group: String) -> String? {
        guard let table = snapshot.tables.first(where: { $0.id == group }) else { return nil }
        let current = Set(table.members.map(\.id))
        return table.streaks.filter { current.contains($0.key) }.max { $0.value.days < $1.value.days }?.key
    }

    func nookStyle(for table: StudyTable) -> NookStyle {
        cooperation(table.id).nook?.style ?? .legacy(days: table.streaks.values.map(\.days).max() ?? 0)
    }

    func unlockedNookRewards(group: String?) -> Set<NookReward> {
        guard let group else { return journal.state.unlockedNookRewards }
        let legacy = table(group)?.streaks.values.map(\.days).max() ?? 0
        return cooperation(group).nook?.unlocked.union(NookReward.allCases.filter { $0.threshold <= legacy })
            ?? Set(NookReward.allCases.filter { $0.threshold <= legacy })
    }

    @discardableResult
    func saveNookStyle(_ style: NookStyle, group: String?) -> Bool {
        guard style.allowed(by: unlockedNookRewards(group: group)) else { errorText = FocusStateError.invalidDecoration.localizedDescription; return false }
        do {
            if let group {
                guard signedIn, table(group) != nil else { return false }
                let legacy = bestLegacyContributor(group)
                try journal.update { state in
                    var queue = state.cooperationOutbox ?? []
                    queue.removeAll { $0.action == .decorate && $0.groupID == group }
                    queue.append(CooperationMutation(action: .decorate, groupID: group, commitmentID: "_nook", style: style, legacyUserID: legacy))
                    state.cooperationOutbox = queue
                }
                syncCooperation()
            } else { try journal.update { try $0.decoratePersonally(style) } }
            return true
        } catch { errorText = error.localizedDescription; return false }
    }

    func syncCooperation(manual: Bool = false) {
        guard signedIn, !cooperationSyncing else { return }
        if manual {
            do { try journal.update { state in
                for i in (state.cooperationOutbox ?? []).indices { state.cooperationOutbox?[i].attempts = 0 }
            } } catch { errorText = error.localizedDescription; return }
        }
        let all = journal.state.cooperationOutbox ?? []
        guard manual || Date.now.timeIntervalSince(lastCooperationSync) >= 60 || all.contains(where: { $0.attempts == 0 }) else { return }
        let pending = all.filter { $0.attempts < 3 }.prefix(5)
        guard !pending.isEmpty else { return }
        cooperationSyncing = true
        lastCooperationSync = .now
        let owner = journal.owner
        Task { [weak self] in
            guard let self else { return }
            defer { self.cooperationSyncing = false }
            var changed: Set<String> = []
            var failed: Set<String> = []
            for mutation in pending {
                guard self.journal.owner == owner, self.backend.userID == owner else { return }
                // Creation and enrollment must be acknowledged before dependent answers.
                guard !failed.contains(mutation.commitmentID) else { continue }
                do {
                    try self.journal.update { state in
                        if let i = state.cooperationOutbox?.firstIndex(where: { $0.id == mutation.id }) {
                            state.cooperationOutbox?[i].attempts += 1
                        }
                    }
                    switch mutation.action {
                    case .create:
                        guard let c = mutation.commitment else { throw FocusStateError.invalidCommitment }
                        try await self.backend.createCommitment(c)
                    case .join: try await self.backend.joinCommitment(tableID: mutation.groupID, commitmentID: mutation.commitmentID)
                    case .decorate:
                        guard let style = mutation.style else { throw FocusStateError.invalidDecoration }
                        try await self.backend.decorateNook(tableID: mutation.groupID, style: style, legacyUserID: mutation.legacyUserID)
                    case .entry:
                        guard let entry = mutation.entry else { throw FocusStateError.invalidCommitment }
                        try await self.backend.recordCommitment(entry)
                    }
                    guard self.journal.owner == owner, self.backend.userID == owner else { return }
                    try self.journal.update { $0.cooperationOutbox?.removeAll { $0.id == mutation.id } }
                    changed.insert(mutation.groupID)
                } catch {
                    guard self.journal.owner == owner, self.backend.userID == owner else { return }
                    failed.insert(mutation.commitmentID)
                    try? self.journal.update { state in
                        if let i = state.cooperationOutbox?.firstIndex(where: { $0.id == mutation.id }) {
                            state.cooperationOutbox?[i].problem = "Saved here. Sharing is waiting; retry when connected."
                        }
                    }
                }
            }
            for group in changed { await self.refreshCooperation(group, force: true) }
            self.syncHistory()
        }
    }
}
