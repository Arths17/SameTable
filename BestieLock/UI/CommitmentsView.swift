import SwiftUI

struct CommitmentsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showNew = false
    @State private var showArchived = false
    @State private var selected: FocusCommitment?

    private var archived: [FocusCommitment] { (model.journal.state.commitments ?? []).filter(\.archived) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Text("Make room for what matters.").font(Theme.hand(30, relativeTo: .title)).foregroundStyle(Theme.ink)
                    Text("A finished goal keeps a promise. Partly and not today still belong in your story. Your past progress stays, even when a new day or week begins.")
                        .foregroundStyle(Theme.inkSoft)
                    ForEach(model.commitments) { commitment in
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
                    Button("Make a commitment") { showNew = true }.buttonStyle(OutlineButtonStyle())
                        .disabled(model.commitments.count >= 20)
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
            .onChange(of: model.participation?.sessionId) { _, id in if id != nil { dismiss() } }
            .sheet(isPresented: $showNew) { NewCommitmentView() }
            .sheet(item: $selected) { PullUpChairView(table: nil, commitment: $0) }
            .withErrorBanner()
        }
    }
}

private struct NewCommitmentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var activity = FocusActivity.reading
    @State private var cadence = CommitmentCadence.daily
    @State private var target = 1

    var body: some View {
        NavigationStack {
            Form {
                Section {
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
                    Text("Only finished goals from linked focus sessions count. Weeks start Monday in your current time zone. This commitment stays on this phone.")
                }
                Button("Keep a little promise") {
                    do {
                        try model.journal.update { try $0.addCommitment(title: title, activity: activity, cadence: cadence, target: target) }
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
