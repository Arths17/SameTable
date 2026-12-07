import SwiftUI

/// One table: who's here, pull up a chair, cheer people on, this week.
struct TableView: View {
    let tableId: String
    @Environment(AppModel.self) private var model
    @State private var showChair = false
    @State private var confirmLeave = false
    @State private var confirmClose = false
    @State private var showNook = false
    @State private var sent: Set<String> = []

    private static let cheers = ["You've got this.", "One more page.", "Proud of you.", "Saving your seat."]
    private static let nudges = ["Your chair's getting cold.", "Coming tonight?", "Pencils up!", "Table's open. Join us?"]

    var body: some View {
        if let t = model.table(tableId) {
            content(t)
        } else {
            Text("This table is gone.").foregroundStyle(Theme.inkSoft).frame(maxWidth: .infinity, maxHeight: .infinity).background(PaperBackground())
        }
    }

    private func status(_ s: Seat, _ live: LiveSession) -> String {
        if s.outcome != .pending { return s.outcome.label + (s.note.isEmpty ? "" : ": \(s.note)") }
        let mins = max(0, Int(model.now.timeIntervalSince(s.joinedAt) / 60))
        return model.isHere(s) ? "here for \(TimeLabel.minutes(mins))" : "stepped away"
    }

    @ViewBuilder private func content(_ t: StudyTable) -> some View {
        let live = t.live.flatMap { $0.isOpen(at: model.now) ? $0 : nil }
        let seated = model.participation?.tableId == t.id && model.participation?.sessionId == live?.id
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text(t.name).font(Theme.display).foregroundStyle(Theme.ink)
                ShareLink(item: AppRoute.table(t.id).url) { Label("Share table link", systemImage: "square.and.arrow.up") }
                Text("Only invited members can open this table. A link never adds someone.").font(.footnote).foregroundStyle(Theme.inkSoft)

                NookScene(level: model.nookLevel(t), seats: model.nookSeats(t), lampOn: live != nil, label: model.nookLabel(t), style: model.nookStyle(for: t))
                let kept = model.cooperation(t.id).nook?.keptPromises ?? 0
                Text("\(kept) promises kept together. Everything earned stays.").font(Theme.hand(24)).foregroundStyle(Theme.ink)
                NookJourneyView(contributions: max(kept, model.cooperation(t.id).nook?.legacyDays ?? 0), unlocked: model.unlockedNookRewards(group: t.id), shared: true)
                Button("Arrange the shared nook") { showNook = true }.buttonStyle(QuietButtonStyle())
                if let live {
                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                        Text("Open until \(TimeText.time(live.endsAt)) · \(TimeText.words(live.endsAt.timeIntervalSince(ctx.date))) left")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.inkSoft)
                    }
                    ForEach(live.seats.filter { $0.outcome != .pending }) { s in
                        Text("\(model.name(of: s.id)): \(status(s, live))").font(Theme.hand(22)).foregroundStyle(Theme.ink)
                    }
                    if seated {
                        Button("Back to your chair") { model.studyHidden = false }.buttonStyle(AmberButtonStyle())
                    } else if live.seat(of: model.me?.id ?? "") != nil {
                        Text("You've checked out of this one. The next session's yours to start.").font(Theme.hand(24)).foregroundStyle(Theme.ink)
                    } else {
                        Button("Sit down") { showChair = true }.buttonStyle(AmberButtonStyle())
                    }
                } else {
                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        Text("Nobody's here yet. Be the first.").font(Theme.hand(30, relativeTo: .title)).foregroundStyle(Theme.ink).rotationEffect(.degrees(-1))
                        Text("Start a session and everyone at the table can see you pulled up a chair.").foregroundStyle(Theme.inkSoft)
                    }
                    .padding(.vertical, Theme.Space.s)
                    Button("Pull up a chair") { showChair = true }.buttonStyle(AmberButtonStyle())
                }

                SharedCommitmentSection(tableID: t.id)
                SectionLabel("Your people").padding(.top, Theme.Space.m)
                ForEach(t.members) { m in
                    HStack(spacing: Theme.Space.m) {
                        Initials(name: m.displayName)
                        VStack(alignment: .leading) {
                            Text(m.id == model.me?.id ? "\(m.displayName) (you)" : m.displayName).foregroundStyle(Theme.ink)
                            let n = model.streak(for: m.id, in: t)
                            Text(n > 0 ? "\(n) day\(n == 1 ? "" : "s") in a row" : "no streak yet").font(.footnote).foregroundStyle(Theme.inkSoft)
                        }
                        Spacer()
                        if m.id != model.me?.id {
                            Menu {
                                Section("Cheer") { ForEach(Self.cheers, id: \.self) { send(.cheer, $0, to: m, in: t) } }
                                Section("Nudge") { ForEach(Self.nudges, id: \.self) { send(.nudge, $0, to: m, in: t) } }
                            } label: {
                                Image(systemName: sent.contains(m.id) ? "checkmark" : "paperplane").frame(width: Theme.minTap, height: Theme.minTap)
                            }
                            .accessibilityLabel("Cheer or nudge \(m.displayName)")
                            SafetyMenu(userId: m.id, name: m.displayName, groupId: t.id) { Image(systemName: "flag").frame(width: Theme.minTap, height: Theme.minTap) }
                                .accessibilityLabel("Report or block \(m.displayName)")
                        }
                    }
                    .frame(minHeight: Theme.minTap)
                }
                ForEach(t.invited) { m in
                    Text("\(m.displayName) hasn't said yes yet").font(.footnote).foregroundStyle(Theme.inkSoft)
                }
                Text("Cheers and nudges are only messages. Nobody can do anything to your phone.").font(.footnote).foregroundStyle(Theme.inkSoft)

                if !t.notes.isEmpty {
                    SectionLabel("Notes for you").padding(.top, Theme.Space.m)
                    ForEach(t.notes.prefix(8)) { n in
                        HStack(alignment: .top) {
                            Image(systemName: n.kind == .cheer ? "hand.thumbsup" : "bell").foregroundStyle(Theme.amber)
                            VStack(alignment: .leading) {
                                Text(n.text).font(Theme.hand(24)).foregroundStyle(Theme.ink)
                                Text("\(model.name(of: n.fromId)) · \(n.at.formatted(.relative(presentation: .named)))").font(.footnote).foregroundStyle(Theme.inkSoft)
                            }
                            Spacer()
                            SafetyMenu(userId: n.fromId, name: model.name(of: n.fromId), kind: .message, groupId: t.id, excerpt: n.text) { Image(systemName: "flag").frame(width: Theme.minTap, height: Theme.minTap) }
                                .accessibilityLabel("Report or block \(model.name(of: n.fromId))")
                            Button { model.run { try await model.backend.deleteNote(n.id, in: t.id) } } label: { Image(systemName: "xmark").frame(width: Theme.minTap, height: Theme.minTap) }
                                .accessibilityLabel("Throw away this note")
                        }
                        .rotationEffect(.degrees(n.id.wobble * 0.7))
                    }
                }

                NavigationLink { RecapView(tableId: t.id) } label: {
                    HStack { Text("This week at the table").font(Theme.headline); Spacer(); Image(systemName: "chevron.right") }
                        .foregroundStyle(Theme.ink).frame(minHeight: Theme.minTap)
                }
                .padding(.top, Theme.Space.m)
            }
            .padding(Theme.Space.xl)
        }
        .contentMargins(.top, 20, for: .scrollContent)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .background(PaperBackground(lamp: live == nil ? 0.2 : 0.8))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                if let live, live.hostId == model.me?.id { Button("Close this session for everyone", role: .destructive) { confirmClose = true } }
                Button("Leave this table", role: .destructive) { confirmLeave = true }
            } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Table options")
        }
        .confirmationDialog("Close this session for everyone?", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Close it for everyone", role: .destructive) { model.closeTable(t.id) }
        } message: { Text("The table closes to new arrivals. Everyone keeps control of their own focus timer and apps.") }
        .confirmationDialog("Leave \(t.name)?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) { model.run { try await model.backend.leaveTable(t.id) } }
        } message: { Text("Your streak here goes with you. You can be invited back.") }
        .sheet(isPresented: $showChair, onDismiss: { model.revealStudy() }) { PullUpChairView(table: t) }
        .sheet(isPresented: $showNook) { NookStudioView(groupID: t.id) }
        .task { await model.refreshCooperation(t.id) }
        .refreshable { await model.refreshCooperation(t.id, force: true); model.syncHistory(manual: true) }
        .onAppear { model.watch(t.id, token: "table", on: true) }
        .onDisappear { model.watch(t.id, token: "table", on: false) }
    }

    private func send(_ kind: NoteKind, _ text: String, to m: UserProfile, in t: StudyTable) -> some View {
        Button(text) {
            model.run {
                try await model.backend.send(kind, to: m.id, in: t.id, text: text)
                sent.insert(m.id)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }
}
