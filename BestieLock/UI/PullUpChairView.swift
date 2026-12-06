import SwiftUI

/// Start a session at a table, or sit down at one that's already going.
struct PullUpChairView: View {
    let table: StudyTable
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 45
    @State private var goal = ""
    @State private var lockMyself = false
    @State private var busy = false
    @State private var showPicker = false

    private var joining: Bool { table.live?.isOpen(at: model.now) == true }
    private var appCount: Int { model.blocking.selectionCount(for: .mine) }
    private var canLock: Bool { model.authorization == .approved || model.authorization == .unavailable }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Text(joining ? "Sit down at \(table.name)" : "Pull up a chair").font(Theme.display).foregroundStyle(Theme.ink)

                    if !joining {
                        SectionLabel("How long")
                        HStack {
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
                    } else if let live = table.live {
                        Text("Open until \(TimeText.time(live.endsAt)). \(TimeText.words(live.endsAt.timeIntervalSince(model.now))) left.").foregroundStyle(Theme.inkSoft)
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
                        Text("You chose this, and only you can end it. Nobody else can lock, unlock or see your apps. Ending early makes you wait \(TableRules.endEarlyWait) seconds first.")
                            .font(.footnote).foregroundStyle(Theme.inkSoft)
                    }
                    .padding(Theme.Space.m)
                    .background(Theme.card.opacity(0.7), in: HandCut(seed: "lockbox"))

                    Button(joining ? "Sit down" : "Pull up a chair") {
                        busy = true
                        Task {
                            let ok = joining ? await model.sitDown(table: table, goal: goal, lockMyself: lockMyself)
                                             : await model.startSession(table: table, minutes: minutes, goal: goal, lockMyself: lockMyself)
                            busy = false
                            if ok { dismiss() }
                        }
                    }
                    .buttonStyle(AmberButtonStyle())
                    .disabled(busy || goal.trimmingCharacters(in: .whitespaces).isEmpty || (lockMyself && appCount == 0 && model.authorization != .unavailable))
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
                .navigationTitle("Study apps").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}
