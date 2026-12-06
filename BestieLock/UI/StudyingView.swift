import SwiftUI

/// You're at the table. Signature moment: your seat slides in and the lamp comes on.
struct StudyingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var big: CGFloat = 76
    @State private var seated = false
    @State private var showEndEarly = false
    @State private var checkingOut = false
    @State private var confirmClose = false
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
            if let p = model.participation, !p.isSolo { model.watch(p.tableId, token: "study", on: true) }
        }
        .onDisappear { model.watch("", token: "study", on: false) }
    }

    @ViewBuilder private func studying(_ p: Participation) -> some View {
        let table = model.table(p.tableId)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                HStack {
                    SectionLabel("At \(p.tableName)")
                    Spacer()
                    Button("Back to home") { model.studyHidden = true }.font(.subheadline.weight(.medium)).frame(minHeight: Theme.minTap)
                }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(TimeText.clock(p.endsAt.timeIntervalSince(ctx.date)))
                        .font(.system(size: big, weight: .semibold, design: .serif).monospacedDigit())
                        .foregroundStyle(Theme.ink).minimumScaleFactor(0.5).lineLimit(1)
                        .accessibilityLabel("\(TimeText.words(p.endsAt.timeIntervalSince(ctx.date))) left")
                }
                Text("until \(TimeText.time(p.endsAt))").foregroundStyle(Theme.inkSoft)

                GoalCard(title: p.activity?.rawValue ?? "Your goal", text: p.goal, seed: p.sessionId)
                if p.isSolo {
                    NookScene(level: model.journal.state.nookLevel, seats: [
                        NookSeatInfo(id: "personal", name: "You", goal: p.goal, mood: .focused, cover: 0, present: true, pencil: true)
                    ], lampOn: seated, arrived: seated, label: "Your nook. Focusing on \(p.goal)", style: model.journal.state.nookStyle)
                } else if let table {
                    NookScene(level: model.nookLevel(table), seats: model.nookSeats(table), lampOn: seated, highlight: model.me?.id, arrived: seated,
                              label: model.nookLabel(table), style: model.nookStyle(for: table))
                }

                if p.lockedMyself && p.releasedAt == nil {
                    Label {
                        Text(model.authorization == .unavailable ? "Preview only. Apps are not blocked on this device." : model.lockProblem.map { "Your lock didn't go up: \($0)" } ?? "Your study apps are locked until \(TimeText.time(p.endsAt)). You chose this.")
                            .font(.subheadline).foregroundStyle(Theme.ink)
                    } icon: { Image(systemName: model.lockProblem == nil ? "lock" : "exclamationmark.triangle").foregroundStyle(Theme.amber) }
                }

                if p.lockedMyself && p.releasedAt == nil {
                    Button("Unlock my apps now") { model.endLockEarly() }.buttonStyle(OutlineButtonStyle())
                    Text("Safety first. Your session can keep going without blocking.").font(.footnote).foregroundStyle(Theme.inkSoft)
                }
                if let problem = model.lockProblem, p.releasedAt != nil {
                    Text("Blocking stopped: \(problem). Your focus session can continue.").font(.footnote).foregroundStyle(Theme.inkSoft)
                }
                Button("I'm done early") {
                    if p.lockedMyself && p.releasedAt == nil { showEndEarly = true }
                    else { model.finishEarly(); checkingOut = true }
                }
                    .buttonStyle(OutlineButtonStyle()).padding(.top, Theme.Space.m)
                if !p.isSolo, let hostId = table?.live?.hostId, hostId == model.me?.id {
                    Button("Close the table for everyone…") { confirmClose = true }
                        .font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).underline().frame(maxWidth: .infinity, minHeight: Theme.minTap)
                        .confirmationDialog("Close this session for everyone?", isPresented: $confirmClose, titleVisibility: .visible) {
                            Button("Close it for everyone", role: .destructive) { model.closeTable(p.tableId) }
                        } message: { Text("The table closes to new arrivals. Everyone keeps control of their own focus timer and apps.") }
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
                    model.finishEarly(); dismiss(); done()
                }
                .buttonStyle(PrimaryButtonStyle()).disabled(left > 0)
                Button("Unlock immediately for safety") { model.finishEarly(); dismiss(); done() }
                    .buttonStyle(OutlineButtonStyle())
                Button("Stay at the table") { dismiss() }.buttonStyle(AmberButtonStyle())
                Spacer()
            }
            .padding(Theme.Space.xl)
            .background(PaperBackground(lamp: 0.3))
            .task {
                let readyAt = Date.now.addingTimeInterval(TimeInterval(TableRules.endEarlyWait))
                while !Task.isCancelled && left > 0 {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    left = max(0, Int(ceil(readyAt.timeIntervalSinceNow)))
                }
            }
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
                HStack { Spacer(); NibView(mood: outcome == .done ? .happy : outcome == .partly ? .shrug : outcome == .no ? .sigh : .idle, cover: NibPalette.index(for: model.me?.id ?? ""), size: 96); Spacer() }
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
                Button("Save and finish") {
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
