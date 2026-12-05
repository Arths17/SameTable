import SwiftUI

/// What you see when someone has locked you. Also the signature "receiving" moment.
struct LockedView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var thrown = false
    @State private var confirmEmergency = false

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
        LatchView(progress: thrown ? 1 : 0, height: 44)
            .colorMultiply(.white)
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
                Text("Asked \(sender) to unlock \(r.ask.label). Waiting.").foregroundStyle(Theme.onLatch)
            } else {
                Menu {
                    ForEach(BlockRules.allowedMinutes, id: \.self) { m in
                        Button("\(m) minutes") { model.run { try await model.backend.requestUnblock(blockId: b.id, ask: .minutes(m)) } }
                    }
                    Button("For good") { model.run { try await model.backend.requestUnblock(blockId: b.id, ask: .indefinitely) } }
                } label: {
                    Text("Ask \(sender) to unlock").font(.body.weight(.semibold))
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
    }
}
