import SwiftUI

/// Home: your tables, and who's sitting at them right now.
struct TablesView: View {
    @Environment(AppModel.self) private var model
    @State private var showNew = false
    @State private var showSolo = false
    @State private var showHistory = false
    @State private var showCommitments = false
    @State private var showNook = false
    #if DEBUG
    @State private var previewNook = false
    #endif

    private func line(_ t: StudyTable) -> String {
        guard let live = t.live, live.isOpen(at: model.now) else { return "Nobody's here yet. Be the first." }
        let here = live.seats.filter { model.isHere($0) }.map { model.name(of: $0.id) }
        let left = TimeText.words(live.endsAt.timeIntervalSince(model.now))
        switch here.count {
        case 0: return "The lamp's on. \(left) left."
        case 1: return "\(here[0]) pulled up a chair. \(left) left."
        default: return "\(here.prefix(2).joined(separator: " and "))\(here.count > 2 ? " and \(here.count - 2) more" : "") are in. \(left) left."
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                HStack(alignment: .firstTextBaseline) {
                    Text("SameTable").font(Theme.display).foregroundStyle(Theme.ink)
                    Spacer()
                    Button { showNew = true } label: { Image(systemName: "plus").font(.title2.weight(.semibold)).frame(width: Theme.minTap, height: Theme.minTap) }
                        .accessibilityLabel("Set up a new table").disabled(!model.signedIn)
                }

                personalFocus
                commitmentShelf
                SectionLabel("With friends")
                if !model.cooperationProblems.isEmpty {
                    Label("Shared updates aren't available. Your saved work and solo focus are still here.", systemImage: "arrow.triangle.2.circlepath")
                        .font(.footnote).foregroundStyle(Theme.inkSoft)
                }
                ForEach(model.tableInvites) { t in
                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        Text("\(t.members.first?.displayName ?? "Someone") saved you a seat at “\(t.name)”").font(Theme.headline).foregroundStyle(Theme.ink)
                        HStack {
                            Button("Take the seat") { model.run { try await model.backend.respondToTableInvite(t.id, accept: true) } }.buttonStyle(PrimaryButtonStyle())
                            Button("Not this time") { model.run { try await model.backend.respondToTableInvite(t.id, accept: false) } }.buttonStyle(QuietButtonStyle())
                        }
                    }
                    .padding(Theme.Space.m)
                    .background(Theme.card, in: HandCut(seed: t.id))
                    .overlay(HandCut(seed: t.id).stroke(Theme.rule, lineWidth: 1))
                    .rotationEffect(.degrees(t.id.wobble * 0.8))
                }

                if model.tables.isEmpty && model.tableInvites.isEmpty {
                    empty
                } else {
                    ForEach(Array(model.tables.enumerated()), id: \.element.id) { i, t in
                        NavigationLink(value: t.id) {
                            VStack(alignment: .leading, spacing: Theme.Space.s) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(t.name).font(Theme.title).foregroundStyle(Theme.ink)
                                    Spacer()
                                    if model.isOpen(t) { Image(systemName: "lightbulb.fill").foregroundStyle(Theme.amber).accessibilityLabel("A table is open") }
                                }
                                Text(line(t)).font(model.isOpen(t) ? Theme.hand(24) : .subheadline).foregroundStyle(model.isOpen(t) ? Theme.ink : Theme.inkSoft)
                                NookScene(level: model.nookLevel(t), seats: model.nookSeats(t), compact: true, lampOn: model.isOpen(t), label: model.nookLabel(t), style: model.nookStyle(for: t))
                                PencilLine(seed: t.id).stroke(Theme.rule, lineWidth: 1.4).frame(height: 5).padding(.top, Theme.Space.xs)
                            }
                            .padding(.leading, CGFloat(i % 2) * 6)   // not quite lined up
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(Theme.Space.xl)
            if !model.tables.isEmpty {
                VStack(spacing: Theme.Space.s) {
                    NibView(mood: .idle, cover: NibPalette.index(for: model.me?.id ?? ""), size: 70)
                    Text("Pull up another chair").font(Theme.hand(30, relativeTo: .title)).foregroundStyle(Theme.ink)
                    Text("Room for another crowd? Set up a second table.").font(.footnote).foregroundStyle(Theme.inkSoft)
                    Button("Set up another table") { showNew = true }.buttonStyle(OutlineButtonStyle()).frame(maxWidth: 260)
                }
                .frame(maxWidth: .infinity).padding(.vertical, Theme.Space.xl)
            }
        }
        .contentMargins(.bottom, 96, for: .scrollContent)
        .background(PaperBackground(lamp: model.tables.contains { model.isOpen($0) } ? 0.7 : 0.25))
        .navigationDestination(for: String.self) { TableView(tableId: $0) }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showNew) { NewTableSheet() }
        .sheet(isPresented: $showSolo, onDismiss: { model.revealStudy() }) { PullUpChairView(table: nil) }
        .sheet(isPresented: $showHistory) { FocusHistoryView() }
        .sheet(isPresented: $showCommitments, onDismiss: { model.revealStudy() }) { CommitmentsView() }
        .sheet(isPresented: $showNook) { NookStudioView(groupID: nil) }
        #if DEBUG
        .sheet(isPresented: $previewNook) { NookStudioView(groupID: "preview-table") }
        #endif
        .task(id: model.tables.map(\.id).joined(separator: ",") + (model.me?.id ?? "")) {
            await model.refreshSharedHome()
            #if DEBUG
            if model.signedIn && ProcessInfo.processInfo.arguments.contains("-previewNook") { previewNook = true }
            #endif
        }
        .refreshable { for table in model.tables { await model.refreshCooperation(table.id, force: true) }; model.syncHistory(manual: true) }
    }

    private var commitmentShelf: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel("Promises you're keeping")
            ForEach(model.commitments.prefix(3)) { commitment in
                let progress = model.progress(for: commitment)
                Button { showCommitments = true } label: {
                HStack(alignment: .top) {
                    Image(systemName: progress >= commitment.target ? "checkmark.circle" : "bookmark")
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Text(commitment.title).font(Theme.headline)
                        Text("\(progress)/\(commitment.target) goals \(commitment.isShared ? SharedPeriod.label(commitment.cadence) : commitment.periodLabel)").font(.footnote).foregroundStyle(Theme.inkSoft)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
                }.foregroundStyle(Theme.ink).frame(minHeight: Theme.minTap).contentShape(Rectangle()).accessibilityElement(children: .combine)
                }.buttonStyle(.plain).accessibilityHint("Open your commitments to focus or check in")
            }
            Button(model.commitments.isEmpty ? "Make a commitment" : "Your commitments") { showCommitments = true }
                .buttonStyle(QuietButtonStyle())
            PencilLine(seed: "commitments").stroke(Theme.rule, lineWidth: 1).frame(height: 5)
        }
    }

    private var personalFocus: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("A little room for what matters.").font(Theme.hand(30, relativeTo: .title)).foregroundStyle(Theme.ink)
            if let p = model.participation {
                Text(p.goal).font(Theme.headline).foregroundStyle(Theme.ink)
                Button(model.phase == .needsCheckOut ? "Tell Nib how it went" : "Back to focusing") { model.studyHidden = false }
                    .buttonStyle(AmberButtonStyle())
            } else {
                Text("Choose one thing to finish. Nib will keep your seat warm.").foregroundStyle(Theme.inkSoft)
                if model.history.isEmpty {
                    Text("Choose your time, focus at your own pace, then tell Nib how it went. Commitments you keep bring lasting pieces into your nook. Friends can join you whenever they're ready.").font(.footnote).foregroundStyle(Theme.inkSoft)
                }
                Button("Start focusing") { showSolo = true }.buttonStyle(AmberButtonStyle())
            }
            NookScene(level: model.journal.state.nookLevel, seats: [
                NookSeatInfo(id: "personal", name: "You", goal: model.participation?.goal,
                             mood: model.participation == nil ? .idle : .focused, cover: 0,
                             present: true, pencil: model.participation != nil)
            ], compact: true, lampOn: model.participation != nil, label: "Your personal nook. \(model.journal.state.completedGoals) goals finished.", style: model.journal.state.nookStyle)
            if model.participation == nil {
                if let reflection = model.journal.state.reflection { FocusReflectionView(reflection: reflection) { showNook = true } }
                NookJourneyView(contributions: model.journal.state.completedGoals, unlocked: model.journal.state.unlockedNookRewards)
            }
            Button("Make this nook yours") { showNook = true }.buttonStyle(QuietButtonStyle())
            Button("Your focus history (\(model.history.count))") { showHistory = true }.buttonStyle(QuietButtonStyle())
            if model.history.contains(where: \.pendingUpload) || !(model.journal.state.cooperationOutbox ?? []).isEmpty {
                Text("Saved on this phone. Some table answers are waiting to sync.").font(.footnote).foregroundStyle(Theme.inkSoft)
                Button("Retry sharing answers") { model.syncHistory(manual: true) }.buttonStyle(QuietButtonStyle())
            }
            PencilLine(seed: "homefocus").stroke(Theme.rule, lineWidth: 1.4).frame(height: 5)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Save a seat for your people.").font(Theme.title).foregroundStyle(Theme.ink)
            Text(model.signedIn ? "Start a private table and invite up to five friends. You can focus at different times, too." : "Focus on your own now. Sign in on the Friends tab when you want company.")
                .foregroundStyle(Theme.inkSoft)
            Text("The kettle's on.").font(Theme.hand(28, relativeTo: .title2)).foregroundStyle(Theme.ink).rotationEffect(.degrees(-1.5))
            if model.signedIn {
                Button("Set up a table") { showNew = true }.buttonStyle(OutlineButtonStyle()).padding(.top, Theme.Space.s)
            }
            if model.signedIn && model.friends.isEmpty {
                Text("You'll need a friend first. Add one on the Friends tab.").font(.footnote).foregroundStyle(Theme.inkSoft)
            }
        }
        .padding(.top, Theme.Space.xl)
    }
}

struct NewTableSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var picked: Set<String> = []
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    SectionLabel("Name the table")
                    TextField("Finals crew", text: $name).font(Theme.hand(30, relativeTo: .title)).paperField("tablename")
                        .onChange(of: name) { _, v in if v.count > TableRules.tableNameMax { name = String(v.prefix(TableRules.tableNameMax)) } }
                    SectionLabel("Who's invited (up to \(TableRules.tableMax - 1))")
                    if model.friends.isEmpty {
                        Text("No friends yet. Add someone on the Friends tab, then come back.").foregroundStyle(Theme.inkSoft)
                    }
                    ForEach(model.friends) { f in
                        Button {
                            if picked.contains(f.id) { picked.remove(f.id) } else if picked.count < TableRules.tableMax - 1 { picked.insert(f.id) }
                        } label: {
                            HStack {
                                Initials(name: f.profile.displayName)
                                Text(f.profile.displayName).foregroundStyle(Theme.ink)
                                Spacer()
                                Image(systemName: picked.contains(f.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(picked.contains(f.id) ? Theme.green : Theme.inkSoft)
                            }
                            .frame(minHeight: Theme.minTap)
                        }
                        .accessibilityAddTraits(picked.contains(f.id) ? .isSelected : [])
                    }
                    Text("A table seats \(TableRules.tableMax), you included. Everyone you invite has to say yes first.").font(.footnote).foregroundStyle(Theme.inkSoft)
                    Button("Set the table") {
                        busy = true
                        Task {
                            if await model.attempt({ [backend = model.backend, name, picked] in try await backend.createTable(name: name, inviteIds: Array(picked)) }) { dismiss() }
                            busy = false
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(Theme.Space.xl)
            }
            .background(PaperBackground(lamp: 0.3))
            .navigationTitle("New table").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .withErrorBanner()
        }
    }
}
