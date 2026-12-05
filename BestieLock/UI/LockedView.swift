import SwiftUI

/// What you see when someone has locked you. Also the signature "receiving" moment.
struct LockedView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var thrown = false
    @State private var confirmEmergency = false
    @State private var showBreak = false

    var body: some View {
        ZStack {
            Theme.latch.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Spacer()
                    Button("Close") { dismiss() }.foregroundStyle(Theme.onLatch).font(.body.weight(.semibold))
                }
                if let b = model.blockOnMe {
                    content(b)
                } else {
                    Spacer()
                    Text("You're free.").font(Theme.display).foregroundStyle(Theme.onLatch)
                    Spacer()
                }
            }
            .padding(24)
        }
        .onAppear {
            if reduceMotion { thrown = true } else { withAnimation(.easeIn(duration: 0.35)) { thrown = true } }
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
        .onChange(of: model.blockOnMe == nil) { _, gone in if gone { /* leave the "You're free" state for a moment */ } }
    }

    @ViewBuilder private func content(_ b: Block) -> some View {
        let sender = model.name(of: b.fromId)
        let paused = b.isPaused(at: model.now)
        Spacer()
        LatchView(progress: thrown ? 1 : 0, height: 44, bolt: Theme.onLatch)
            .frame(maxWidth: 260)
        Text(paused ? "\(sender) gave you a break" : "\(sender) locked you")
            .font(Theme.displayBig).foregroundStyle(Theme.onLatch)
        if paused, let until = b.pausedUntil {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text("Back on in \(TimeText.clock(max(0, until.timeIntervalSince(ctx.date))))")
                    .font(Theme.time).foregroundStyle(Theme.onLatch)
            }
        } else if b.duration == .untilUnlocked {
            Text("Until \(sender) unlocks it").font(Theme.title).foregroundStyle(Theme.onLatch)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(TimeText.clock(b.remaining(at: ctx.date)))
                    .font(Theme.time).foregroundStyle(Theme.onLatch)
                    .accessibilityLabel("\(TimeText.words(b.remaining(at: ctx.date))) left")
            }
        }
        if let m = b.message { Text("“\(m)”").font(.title3.italic()).foregroundStyle(Theme.onLatch) }
        if let p = model.applyProblem {
            Text("Nothing got locked on this phone: \(p)").font(.footnote).foregroundStyle(Theme.onLatch)
        }
        Spacer()

        if model.waitingForAccept != nil {
            Button("Accept the lock") { model.accept(b) }
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(Theme.latch)
                .background(Theme.onLatch, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        do {
            if let r = model.pendingRequest(for: b.id) {
                Text("Asked \(sender) for \(r.ask.label). Waiting.").foregroundStyle(Theme.onLatch)
            } else if b.isPaused(at: model.now) {
                Text("On a break. The lock comes back by itself.").foregroundStyle(Theme.onLatch)
            } else {
                Button { showBreak = true } label: {
                    Text("Ask \(sender) for a break").font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(Theme.latch)
                        .background(Theme.onLatch, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        Button("I really need this (\(model.emergencyLeft) left today)") { confirmEmergency = true }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.onLatch)
            .frame(minHeight: 44)
            .disabled(model.emergencyLeft == 0)
            .confirmationDialog("Emergency unblock?", isPresented: $confirmEmergency, titleVisibility: .visible) {
                Button("Unblock now", role: .destructive) { model.run { try await model.backend.emergencyUnblock(blockId: b.id) } }
            } message: { Text("\(sender) will be told. Uses 1 of your \(BlockRules.emergencyUnblocksPerDay) for today.") }
            .sheet(isPresented: $showBreak) { BreakRequestSheet(block: b, senderName: sender) }
    }
}

/// Ask for a break (5, 15, 30 minutes or your own length) or a full unlock, with a short note.
struct BreakRequestSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let block: Block
    let senderName: String
    private enum Choice: Hashable { case m5, m15, m30, custom, full }
    @State private var choice: Choice = .m15
    @State private var customText = "10"
    @State private var unit = 0       // 0 minutes, 1 hours
    @State private var message = ""

    private var customMinutes: Int? {
        guard let n = Int(customText.trimmingCharacters(in: .whitespaces)), n > 0 else { return nil }
        let m = unit == 0 ? n : n * 60
        return (1...BlockRules.maxBreakMinutes).contains(m) ? m : nil
    }
    private var ask: UnblockAsk? {
        switch choice {
        case .m5: return .minutes(5)
        case .m15: return .minutes(15)
        case .m30: return .minutes(30)
        case .custom: return customMinutes.map { .minutes($0) }
        case .full: return .indefinitely
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("What do you need", selection: $choice) {
                        Text("5 min break").tag(Choice.m5)
                        Text("15 min break").tag(Choice.m15)
                        Text("30 min break").tag(Choice.m30)
                        Text("A break of my own length").tag(Choice.custom)
                        Text("Unlock me completely").tag(Choice.full)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if choice == .custom {
                        HStack {
                            TextField("10", text: $customText).keyboardType(.numberPad).frame(maxWidth: 80)
                            Picker("Unit", selection: $unit) { Text("min").tag(0); Text("hours").tag(1) }.pickerStyle(.segmented)
                        }
                        if customMinutes == nil { Text("1 minute up to a day.").font(.footnote).foregroundStyle(Theme.slate) }
                    }
                } header: { Text("What do you need") } footer: {
                    Text(choice == .full ? "\(senderName) can say yes or not now. A yes ends the lock."
                                         : "\(senderName) can say yes or not now. The lock comes back on its own when the break ends.")
                }
                Section {
                    TextField("Say why (optional)", text: $message, axis: .vertical).lineLimit(1...3)
                        .onChange(of: message) { _, v in if v.count > BlockRules.messageMaxLength { message = String(v.prefix(BlockRules.messageMaxLength)) } }
                } footer: { Text("\(message.count)/\(BlockRules.messageMaxLength)") }
                Section {
                    Button("Ask \(senderName)") {
                        guard let ask else { return }
                        Task {
                            let ok = await model.attempt { [backend = model.backend, id = block.id, message] in
                                try await backend.requestUnblock(blockId: id, ask: ask, message: message)
                            }
                            if ok { dismiss() }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(ask == nil)
                    .listRowInsets(.init()).listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Ask for a break")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .withErrorBanner()
        }
    }
}
