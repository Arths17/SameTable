import SwiftUI

/// Start a session at a table, or sit down at one that's already going.
struct PullUpChairView: View {
    let table: StudyTable?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var minutes = 25
    @State private var activity = FocusActivity.study
    @State private var goal = ""
    @State private var lockMyself = false
    @State private var busy = false
    @State private var showPicker = false
    @State private var commitmentID: String?

    init(table: StudyTable?, commitment: FocusCommitment? = nil, initialMinutes: Int = 25) {
        self.table = table
        _minutes = State(initialValue: min(240, max(15, initialMinutes)))
        _goal = State(initialValue: commitment?.title ?? "")
        _activity = State(initialValue: commitment?.activity ?? .study)
        _commitmentID = State(initialValue: commitment?.id)
    }

    private var joining: Bool { table?.live?.isOpen(at: model.now) == true }
    private var appCount: Int { model.blocking.selectionCount(for: .mine) }
    private var canLock: Bool { model.authorization == .approved || model.authorization == .unavailable }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Text(joining ? "Sit down at \(table?.name ?? "your nook")" : "Pull up a chair").font(Theme.display).foregroundStyle(Theme.ink)

                    if table == nil {
                        Picker("What are you focusing on?", selection: $activity) {
                            ForEach(FocusActivity.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.tint(Theme.green)
                    }
                    if !joining {
                        SectionLabel("How long")
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 1 : 4)) {
                            ForEach(TableRules.quickMinutes, id: \.self) { m in
                                Button { minutes = m } label: {
                                    Text(TimeLabel.minutes(m)).font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: Theme.minTap)
                                        .foregroundStyle(minutes == m ? Theme.onGreen : Theme.ink)
                                        .background(minutes == m ? Theme.green : Theme.card, in: HandCut(seed: "q\(m)"))
                                        .overlay(HandCut(seed: "q\(m)").stroke(Theme.rule, lineWidth: 1))
                                }
                                .accessibilityAddTraits(minutes == m ? .isSelected : [])
                            }
                        }
                        Stepper(value: $minutes, in: TableRules.minMinutes...TableRules.maxMinutes, step: 5) {
                            Text("Or exactly \(TimeLabel.minutes(minutes))").foregroundStyle(Theme.ink)
                        }
                    } else if let live = table?.live {
                        Text("Open until \(TimeText.time(live.endsAt)). \(TimeText.words(live.endsAt.timeIntervalSince(model.now))) left.").foregroundStyle(Theme.inkSoft)
                    }

                    if !model.commitments.isEmpty {
                        Picker("Toward a commitment", selection: $commitmentID) {
                            Text("Just this session").tag(String?.none)
                            ForEach(model.commitments) { Text($0.title).tag(Optional($0.id)) }
                        }
                        .onChange(of: commitmentID) { _, id in
                            if let c = model.commitments.first(where: { $0.id == id }) { goal = c.title; activity = c.activity }
                        }
                    }
                    if let c = model.commitments.first(where: { $0.id == commitmentID }), c.isShared {
                        Text("Your outcome contributes to “\(c.title)”. People invited to that promise see the check-in; your private goal and note stay here. You can participate at your own time.")
                            .font(.footnote).foregroundStyle(Theme.inkSoft)
                    }
                    SectionLabel("What will you finish?")
                    TextField("e.g. chapter 3 problem set", text: $goal, axis: .vertical)
                        .font(Theme.hand(30, relativeTo: .title)).lineLimit(1...2).paperField("goal")
                        .onChange(of: goal) { _, v in if v.count > TableRules.goalMax { goal = String(v.prefix(TableRules.goalMax)) } }
                    Text("\(goal.count)/\(TableRules.goalMax)").font(.footnote).foregroundStyle(Theme.inkSoft)

                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        Toggle(isOn: $lockMyself) {
                            Text("Lock my study apps while I'm here").foregroundStyle(Theme.ink)
                        }
                        .disabled(!canLock && model.authorization != .notDetermined)
                        .onChange(of: lockMyself) { _, on in
                            if on && model.authorization == .notDetermined { Task { await model.requestScreenTimeAccess() } }
                        }
                        if lockMyself {
                            if model.authorization == .denied {
                                Text("Screen Time access is off for SameTable. You can turn it on in Settings.").font(.footnote).foregroundStyle(Theme.inkSoft)
                            } else if appCount == 0 {
                                Text("No apps picked yet.").font(.footnote).foregroundStyle(Theme.inkSoft)
                            }
                            Button(appCount == 0 ? "Choose apps to lock" : "\(appCount) chosen. Change") { showPicker = true }.buttonStyle(QuietButtonStyle())
                        }
                        if model.authorization == .unavailable {
                            Text("Preview only. This build does not block apps.").font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                        }
                        Text("Only you control this phone. You can stop blocking at any time, including an immediate safety unlock.")
                            .font(.footnote).foregroundStyle(Theme.inkSoft)
                    }
                    .padding(Theme.Space.m)
                    .background(Theme.card.opacity(0.7), in: HandCut(seed: "lockbox"))

                    Button(table == nil ? "Lock in" : joining ? "Sit down" : "Pull up a chair") {
                        busy = true
                        Task {
                            let ok: Bool
                            if let table {
                                ok = joining ? await model.sitDown(table: table, goal: goal, lockMyself: lockMyself, commitmentID: commitmentID)
                                             : await model.startSession(table: table, minutes: minutes, goal: goal, lockMyself: lockMyself, commitmentID: commitmentID)
                            } else {
                                ok = model.startSolo(minutes: minutes, goal: goal, activity: activity, lockMyself: lockMyself, commitmentID: commitmentID)
                            }
                            busy = false
                            if ok { dismiss() }
                        }
                    }
                    .buttonStyle(AmberButtonStyle())
                    .disabled(busy || goal.trimmingCharacters(in: .whitespaces).isEmpty || (lockMyself && (!canLock || appCount == 0)))
                }
                .padding(Theme.Space.xl)
            }
            .background(PaperBackground(lamp: 0.5))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .sheet(isPresented: $showPicker) { StudyAppsPicker() }
            .withErrorBanner()
        }
    }
}

/// Choose which apps "lock my study apps" covers. The choice stays on this phone.
struct StudyAppsPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var tick = 0
    var body: some View {
        NavigationStack {
            model.blocking.picker(for: .mine, onChange: { tick += 1 })
                .overlay(alignment: .bottom) {
                    Text("\(model.blocking.selectionCount(for: .mine)) chosen").font(.footnote).padding().background(Theme.card).id(tick)
                }
                .navigationTitle("Study apps").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}
