import SwiftUI

/// You're at the table. Signature moment: your seat slides in and the lamp comes on.
struct StudyingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var big: CGFloat = 76
    @State private var seated = false
    @State private var showEndEarly = false
    @State private var checkingOut = false
    @State private var why = ""

    var body: some View {
        ZStack {
            PaperBackground(lamp: seated ? 1 : 0.05).animation(reduceMotion ? .easeIn(duration: 0.3) : .easeOut(duration: 1.1), value: seated)
            if let p = model.participation {
                if model.phase == .needsCheckOut || checkingOut {
                    CheckOutForm(p: p, why: why)
                } else {
                    studying(p)
                }
            }
        }
        .overlay(alignment: .top) { ErrorBanner() }
        .sheet(isPresented: $showEndEarly) { EndEarlySheet(why: $why) { checkingOut = true } }
        .onAppear {
            if reduceMotion { withAnimation(.easeIn(duration: 0.3)) { seated = true } }
            else { withAnimation(.spring(response: 0.8, dampingFraction: 0.72)) { seated = true } }
            if let p = model.participation { model.watch(p.tableId, token: "study", on: true) }
        }
        .onDisappear { if let p = model.participation { model.watch(p.tableId, token: "study", on: false) } }
    }

    @ViewBuilder private func studying(_ p: Participation) -> some View {
        let table = model.table(p.tableId)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                HStack {
                    SectionLabel("At \(p.tableName)")
                    Spacer()
                    Button("Back to the table") { model.studyHidden = true }.font(.subheadline.weight(.medium)).frame(minHeight: Theme.minTap)
                }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(TimeText.clock(p.endsAt.timeIntervalSince(ctx.date)))
                        .font(.system(size: big, weight: .semibold, design: .serif).monospacedDigit())
                        .foregroundStyle(Theme.ink).minimumScaleFactor(0.5).lineLimit(1)
                        .accessibilityLabel("\(TimeText.words(p.endsAt.timeIntervalSince(ctx.date))) left")
                }
                Text("until \(TimeText.time(p.endsAt))").foregroundStyle(Theme.inkSoft)

                GoalCard(title: "You're finishing", text: p.goal, seed: p.sessionId)
                    .offset(x: seated || reduceMotion ? 0 : -420).opacity(seated || !reduceMotion ? 1 : 0)

                if p.lockedMyself {
                    Label {
                        Text(model.lockProblem.map { "Your lock didn't go up: \($0)" } ?? "Your study apps are locked until \(TimeText.time(p.endsAt)). You chose this.")
                            .font(.subheadline).foregroundStyle(Theme.ink)
                    } icon: { Image(systemName: model.lockProblem == nil ? "lock" : "exclamationmark.triangle").foregroundStyle(Theme.amber) }
                }

                if let live = table?.live, live.id == p.sessionId {
                    SectionLabel("At the table").padding(.top, Theme.Space.s)
                    ForEach(live.seats) { s in
                        TableSeat(name: model.name(of: s.id), goal: s.goal,
                                  status: s.outcome == .pending ? (model.isHere(s) ? "here" : "stepped away") : s.outcome.label,
                                  here: model.isHere(s), streak: table.map { model.streak(for: s.id, in: $0) } ?? 0, seed: s.id + live.id)
                    }
                }

                Button("I'm done early") { if p.lockedMyself { showEndEarly = true } else { checkingOut = true } }
                    .buttonStyle(QuietButtonStyle()).padding(.top, Theme.Space.m)
                if table?.live?.hostId == model.me?.id {
                    Button("Close the table for everyone", role: .destructive) { model.closeTable(p.tableId) }.buttonStyle(QuietButtonStyle()).font(.footnote)
                }
            }
            .padding(Theme.Space.xl)
        }
    }
}

/// Ending a self-lock early: a short pause so it's a decision, not a reflex. Only you can end it, and you always can.
struct EndEarlySheet: View {
    @Binding var why: String
    var done: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var left = TableRules.endEarlyWait

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("Take a breath.").font(Theme.display).foregroundStyle(Theme.ink)
                Text("You chose to lock your study apps until \(model.participation.map { TimeText.time($0.endsAt) } ?? "the end"). It's your call to end it, and you can. First, \(TableRules.endEarlyWait) seconds.")
                    .foregroundStyle(Theme.inkSoft)
                TextField("Why? (optional)", text: $why, axis: .vertical).lineLimit(1...2).font(Theme.hand(26, relativeTo: .title2)).paperField("why")
                    .onChange(of: why) { _, v in if v.count > TableRules.noteMax { why = String(v.prefix(TableRules.noteMax)) } }
                Button(left > 0 ? "Wait \(left)…" : "Unlock my apps and finish") {
                    model.endLockEarly(); dismiss(); done()
                }
                .buttonStyle(PrimaryButtonStyle()).disabled(left > 0)
                Button("Stay at the table") { dismiss() }.buttonStyle(AmberButtonStyle())
                Spacer()
            }
            .padding(Theme.Space.xl)
            .background(PaperBackground(lamp: 0.3))
            .task { while left > 0 { try? await Task.sleep(for: .seconds(1)); left -= 1 } }
            .accessibilityElement(children: .contain)
        }
        .presentationDetents([.large])
    }
}

/// "Did you finish it?" Self-reported, in your own words.
struct CheckOutForm: View {
    let p: Participation
    var why: String
    @Environment(AppModel.self) private var model
    @State private var outcome: Outcome?
    @State private var note = ""
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text(model.now >= p.endsAt ? "Time. Did you finish it?" : "Before you go: did you finish it?").font(Theme.display).foregroundStyle(Theme.ink)
                GoalCard(title: "You said", text: p.goal, seed: p.sessionId)
                ForEach([Outcome.done, .partly, .no], id: \.self) { o in
                    Button { outcome = o } label: {
                        HStack {
                            Text(o == .done ? "Finished it" : o == .partly ? "Got part of the way" : "Not today").foregroundStyle(outcome == o ? Theme.onGreen : Theme.ink)
                            Spacer()
                            Image(systemName: outcome == o ? "checkmark.circle.fill" : "circle").foregroundStyle(outcome == o ? Theme.onGreen : Theme.inkSoft)
                        }
                        .padding(.horizontal, Theme.Space.l).frame(minHeight: 54)
                        .background(outcome == o ? Theme.green : Theme.card, in: HandCut(seed: "o\(o.rawValue)"))
                        .overlay(HandCut(seed: "o\(o.rawValue)").stroke(Theme.rule, lineWidth: 1))
                    }
                    .accessibilityAddTraits(outcome == o ? .isSelected : [])
                }
                TextField("Anything to add? (optional)", text: $note, axis: .vertical).lineLimit(1...2)
                    .font(Theme.hand(26, relativeTo: .title2)).paperField("note")
                    .onChange(of: note) { _, v in if v.count > TableRules.noteMax { note = String(v.prefix(TableRules.noteMax)) } }
                Button("Save and leave the table") {
                    guard let outcome else { return }
                    busy = true
                    Task { _ = await model.checkOut(outcome, note: note.isEmpty ? why : note); busy = false }
                }
                .buttonStyle(PrimaryButtonStyle()).disabled(outcome == nil || busy)
                Text("Only you say how it went. Nobody checks, and nobody grades you.").font(.footnote).foregroundStyle(Theme.inkSoft)
            }
            .padding(Theme.Space.xl)
        }
        .onAppear { note = why }
    }
}
