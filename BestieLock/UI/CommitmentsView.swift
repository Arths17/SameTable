import SwiftUI

struct CommitmentsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showNew = false
    @State private var showArchived = false
    @State private var selected: FocusCommitment?

    private var archived: [FocusCommitment] {
        (model.journal.state.commitments ?? []).filter(\.archived)
        + model.tables.flatMap { model.cooperation($0.id).commitments }.filter { $0.archived && $0.ownerID == model.me?.id }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Text("Make room for what matters.").font(Theme.hand(30, relativeTo: .title)).foregroundStyle(Theme.ink)
                    Text("A finished goal keeps a promise. Partly and not today still belong in your story. Your past progress stays, even when a new day or week begins.")
                        .foregroundStyle(Theme.inkSoft)
                    ForEach(model.personalCommitments) { commitment in
                        let count = commitment.progress(in: model.history, at: model.now)
                        VStack(alignment: .leading, spacing: Theme.Space.s) {
                            Text(commitment.title).font(Theme.title).foregroundStyle(Theme.ink)
                            Text("\(count)/\(commitment.target) finished goals \(commitment.periodLabel)").font(.subheadline).foregroundStyle(Theme.inkSoft)
                            if count >= commitment.target {
                                Label("Promise kept. A good place to stop.", systemImage: "checkmark.circle").foregroundStyle(Theme.ink)
                            } else {
                                Button("Work on this") { selected = commitment }.buttonStyle(AmberButtonStyle()).disabled(model.participation != nil)
                            }
                            Button("Put this on the shelf") { model.archiveCommitment(commitment.id, archived: true) }.buttonStyle(QuietButtonStyle())
                            PencilLine(seed: commitment.id).stroke(Theme.rule, lineWidth: 1).frame(height: 5)
                        }
                    }
                    ForEach(model.sharedCommitments) { SharedCommitmentRow(commitment: $0, insideCommitmentSheet: true) }
                    Button("Make a commitment") { showNew = true }.buttonStyle(OutlineButtonStyle())
                        .disabled(model.personalCommitments.count >= 20)
                    if model.participation != nil {
                        Text("Your focus session is still going. Finish it before starting another.").font(.footnote).foregroundStyle(Theme.inkSoft)
                    }
                    if !archived.isEmpty {
                        DisclosureGroup("On the shelf (\(archived.count))", isExpanded: $showArchived) {
                            ForEach(archived) { commitment in
                                HStack {
                                    Text(commitment.title).foregroundStyle(Theme.ink)
                                    Spacer()
                                    Button("Bring back") { model.archiveCommitment(commitment.id, archived: false) }
                                        .frame(minHeight: Theme.minTap)
                                }
                            }
                        }.tint(Theme.green)
                    }
                }.padding(Theme.Space.xl)
            }
            .background(PaperBackground(lamp: 0.2))
            .navigationTitle("Your commitments").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $showNew) { NewCommitmentView() }
            .sheet(item: $selected, onDismiss: { if model.participation != nil { dismiss() } }) { PullUpChairView(table: nil, commitment: $0) }
            .withErrorBanner()
        }
    }
}

struct NewCommitmentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var activity = FocusActivity.reading
    @State private var cadence = CommitmentCadence.daily
    @State private var target = 1
    @State private var groupID = ""
    @State private var audience: Set<String> = []

    init(initialGroupID: String = "") { _groupID = State(initialValue: initialGroupID) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Keep this promise with", selection: $groupID) {
                        Text("Just me").tag("")
                        ForEach(model.tables) { Text($0.name).tag($0.id) }
                    }
                    .onChange(of: groupID) { _, _ in audience = Set([model.me?.id ?? ""]) }
                    if let table = model.table(groupID) {
                        Text("Choose everyone who can read this promise and its check-ins. Later, visibility can be narrowed, but adding readers requires a new promise.").font(.footnote)
                        ForEach(table.members.filter { $0.id != model.me?.id }) { member in
                            Toggle(member.displayName, isOn: Binding(get: { audience.contains(member.id) }, set: { on in
                                if on { audience.insert(member.id) } else { audience.remove(member.id) }
                            }))
                        }
                    }
                    TextField("e.g. Read a chapter", text: $title, axis: .vertical)
                        .onChange(of: title) { _, value in title = String(value.prefix(TableRules.goalMax)) }
                    Picker("Activity", selection: $activity) {
                        ForEach(FocusActivity.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Repeat", selection: $cadence) {
                        ForEach(CommitmentCadence.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Stepper("\(target) finished goal\(target == 1 ? "" : "s")", value: $target, in: 1...7)
                } header: { Text("What will you make time for?") } footer: {
                    Text(groupID.isEmpty ? "Only finished goals from linked focus sessions count. Weeks start Monday in your current time zone. This commitment stays on this phone." : "Join voluntarily and check in at different times, or link a focus session. Shared days and Monday-based weeks use UTC so everyone agrees. Private session goals and notes are never copied into shared check-ins.")
                }
                Button("Keep a little promise") {
                    if !groupID.isEmpty {
                        if model.createSharedCommitment(title: title, activity: activity, cadence: cadence, target: target, group: groupID, audience: audience) { dismiss() }
                        return
                    }
                    do {
                        try model.journal.update { try $0.addCommitment(title: title, activity: activity, cadence: cadence, target: target) }
                        model.dailyReminder.reconcile(owner: model.journal.owner, hasCommitments: !model.commitments.isEmpty)
                        dismiss()
                    } catch { model.errorText = error.localizedDescription }
                }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .scrollContentBackground(.hidden).background(PaperBackground())
            .navigationTitle("New commitment").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .withErrorBanner()
        }
    }
}
