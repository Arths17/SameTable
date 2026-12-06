import SwiftUI

struct SharedCommitmentSection: View {
    let tableID: String
    @Environment(AppModel.self) private var model
    @State private var showNew = false
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionLabel("Promises at this table")
            Text("Different hours. Something worth showing up for.").font(Theme.hand(26, relativeTo: .title2)).foregroundStyle(Theme.ink)
            if let problem = model.cooperationProblems[tableID] { Text(problem).font(.footnote).foregroundStyle(Theme.inkSoft) }
            ForEach(model.cooperation(tableID).commitments.filter { !$0.archived }) { SharedCommitmentRow(commitment: $0) }
            DisclosureGroup("On the shelf") {
                ForEach(model.cooperation(tableID).commitments.filter(\.archived)) { SharedCommitmentRow(commitment: $0) }
            }.tint(Theme.ink)
            if model.cooperation(tableID).nextCursor != nil {
                Button("Load more promises") { Task { await model.refreshCooperation(tableID, force: true, more: true) } }
                    .buttonStyle(QuietButtonStyle()).disabled(model.refreshingGroups.contains(tableID))
            }
            if model.cooperation(tableID).hasMore {
                Text("This is a limited view. Some promises or check-ins aren't included in these summaries.").font(.footnote).foregroundStyle(Theme.inkSoft)
            }
            Button("Make a commitment") { showNew = true }.buttonStyle(OutlineButtonStyle())
            let pending = (model.journal.state.cooperationOutbox ?? []).filter { $0.groupID == tableID }
            if !pending.isEmpty {
                Text("\(pending.count) changes saved on this phone, waiting to share. Pending check-ins aren't counted as shared progress.").font(.footnote).foregroundStyle(Theme.inkSoft)
                Button("Retry sharing") { model.syncHistory(manual: true) }.buttonStyle(QuietButtonStyle())
            }
        }
        .sheet(isPresented: $showNew) { NewCommitmentView(initialGroupID: tableID) }
    }
}

struct SharedCommitmentRow: View {
    let commitment: FocusCommitment
    var insideCommitmentSheet = false
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var showFocus = false
    @State private var showPrivacy = false
    @State private var checkIn: Outcome?

    var body: some View {
        let group = commitment.groupID ?? ""
        let snapshot = model.cooperation(group)
        let people = snapshot.members.filter { $0.commitmentID == commitment.id && (commitment.audience ?? []).contains($0.userID) }
        let pending = (model.journal.state.cooperationOutbox ?? []).contains { $0.commitmentID == commitment.id }
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .top) {
                Text(commitment.title).font(Theme.title).foregroundStyle(Theme.ink)
                Spacer()
                if let owner = commitment.ownerID, owner != model.me?.id {
                    SafetyMenu(userId: owner, name: model.name(of: owner), kind: .goal, groupId: group, excerpt: commitment.title) {
                        Image(systemName: "flag").frame(width: Theme.minTap, height: Theme.minTap)
                    }
                }
            }
            Text("\(model.table(group)?.name ?? "Private table") · \(SharedPeriod.label(commitment.cadence))").font(.footnote).foregroundStyle(Theme.inkSoft)
            Text("Visible to \((commitment.audience ?? []).map { model.name(of: $0) }.joined(separator: ", ")).")
                .font(.caption).foregroundStyle(Theme.inkSoft)
            ForEach(people) { person in
                HStack {
                    let n = snapshot.progress(commitment, userID: person.userID, at: model.now)
                    Label("\(model.name(of: person.userID)): \(n)/\(commitment.target) goals", systemImage: n >= commitment.target ? "checkmark.circle" : "bookmark")
                        .font(.subheadline).foregroundStyle(Theme.ink)
                    Spacer()
                    if person.userID != model.me?.id {
                        Menu {
                            Button("Cheer: A little at a time.") { model.run { try await model.backend.send(.cheer, to: person.userID, in: group, text: "A little at a time. Glad we're doing this together.") } }
                            Button("Nudge: Make room this week?") { model.run { try await model.backend.send(.nudge, to: person.userID, in: group, text: "Making room for our promise this week? No rush to reply.") } }
                        } label: { Image(systemName: "paperplane").frame(width: Theme.minTap, height: Theme.minTap) }
                        .accessibilityLabel("Encourage \(model.name(of: person.userID))")
                    }
                }
            }
            if pending { Text("Saved here · waiting to share").font(.caption).foregroundStyle(Theme.inkSoft) }
            if commitment.archived {
                Text("On the shelf. Your past work stays.").font(.footnote).foregroundStyle(Theme.inkSoft)
            } else if !model.hasJoined(commitment) {
                Text("Joining shares check-ins with the people above. Kept promises also grow this table's nook without exposing your promise to other members. Nobody can enroll you for you.").font(.footnote).foregroundStyle(Theme.inkSoft)
                Button("I'll work on this too") { model.joinSharedCommitment(commitment) }.buttonStyle(OutlineButtonStyle())
            } else if model.progress(for: commitment) < commitment.target {
                Button("Focus on this") { showFocus = true }.buttonStyle(AmberButtonStyle()).disabled(model.participation != nil)
                Menu("Check in without a timer") {
                    Button("Finished a goal") { checkIn = .done }
                    Button("Got part of the way") { checkIn = .partly }
                    Button("Not today") { checkIn = .no }
                }.frame(minHeight: Theme.minTap).foregroundStyle(Theme.ink).disabled(pending)
            } else {
                Label("Your promise is kept for this period. A good place to stop.", systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(Theme.ink)
            }
            if commitment.ownerID == model.me?.id {
                Button("Visibility and shelf") { showPrivacy = true }.buttonStyle(QuietButtonStyle())
            }
            PencilLine(seed: commitment.id).stroke(Theme.rule, lineWidth: 1).frame(height: 5)
        }
        .sheet(isPresented: $showFocus, onDismiss: {
            if model.participation != nil {
                if insideCommitmentSheet { dismiss() } else { model.revealStudy() }
            }
        }) { PullUpChairView(table: nil, commitment: commitment) }
        .sheet(isPresented: $showPrivacy) { CommitmentPrivacyView(commitment: commitment) }
        .confirmationDialog("Share this check-in?", isPresented: Binding(get: { checkIn != nil }, set: { if !$0 { checkIn = nil } }), titleVisibility: .visible) {
            Button("Share \(checkIn?.label ?? "check-in")") {
                if let outcome = checkIn { model.checkInShared(commitment, outcome: outcome) }
                checkIn = nil
            }
        } message: { Text("Only the promise's invited audience sees your outcome. Every honest answer is welcome.") }
    }
}

private struct CommitmentPrivacyView: View {
    let commitment: FocusCommitment
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var audience: Set<String> = []
    @State private var archived = false
    @State private var busy = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Who can read this promise and its past check-ins?") {
                    ForEach(model.table(commitment.groupID ?? "")?.members ?? []) { member in
                        Toggle(member.displayName, isOn: Binding(get: { audience.contains(member.id) }, set: { on in
                            if on { audience.insert(member.id) } else { audience.remove(member.id) }
                        })).disabled(member.id == commitment.ownerID || !(commitment.audience ?? []).contains(member.id))
                    }
                }
                Section {
                    Toggle("On the shelf", isOn: $archived)
                    Text("Shelving stops new contributions. Past work remains. You can narrow visibility; inviting new readers requires a new promise, so past contributors never get a surprise audience. Changes require a connection and apply after acceptance. Previously downloaded copies cannot be recalled.").font(.footnote)
                }
                Button(busy ? "Saving…" : "Save visibility") {
                    busy = true
                    Task {
                        if await model.changeSharedCommitment(commitment, audience: audience.sorted(), archived: archived) { dismiss() }
                        busy = false
                    }
                }.disabled(busy)
            }
            .navigationTitle("Private promise").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .onAppear { audience = Set(commitment.audience ?? []); archived = commitment.archived }
            .withErrorBanner()
        }
    }
}

struct SharedWeeklySummary: View {
    let tableID: String
    @Environment(AppModel.self) private var model
    var body: some View {
        let snapshot = model.cooperation(tableID)
        let entries = snapshot.weeklyEntries(at: model.now)
        let finished = entries.filter { $0.outcome == .done }.count
        let partly = entries.filter { $0.outcome == .partly }.count
        let people = Set(entries.map(\.userID)).count
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionLabel("Promises, even on different schedules")
            Text(entries.isEmpty ? "A quiet page so far. There's still room to begin." : "\(people) people showed up for \(Set(entries.map(\.commitmentID)).count) promises. \(finished) goals finished, \(partly) partway there.")
                .font(Theme.hand(27, relativeTo: .title2)).foregroundStyle(Theme.ink)
            ForEach(snapshot.commitments.filter { c in entries.contains { $0.commitmentID == c.id } }) { c in
                let checks = entries.filter { $0.commitmentID == c.id }
                Text("“\(c.title)” — \(checks.filter { $0.outcome == .done }.count) finished contributions. \(Set(checks.map(\.userID)).count) people made room.")
                    .font(.subheadline).foregroundStyle(Theme.ink)
            }
            Text("Only promises visible to you are included. Outcomes are self-reported; no rankings. Shared weeks start Monday, UTC.\(snapshot.hasMore ? " This is a limited view, not an all-time total." : "")")
                .font(.footnote).foregroundStyle(Theme.inkSoft)
        }
    }
}
