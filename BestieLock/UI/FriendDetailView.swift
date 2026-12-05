import SwiftUI

struct FriendDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let friendId: String
    @State private var showSend = false
    @State private var showPermission = false
    @State private var confirmRemove = false
    @State private var confirmWithdraw = false
    @State private var showReport = false

    var body: some View {
        if let f = model.friend(friendId) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.profile.displayName).font(Theme.display).foregroundStyle(Theme.ink)
                        Text("@\(f.profile.username)").foregroundStyle(Theme.slate)
                    }
                    .listRowBackground(Color.clear)
                }

                Section { lockSection(f) } header: { Label2("Lock \(f.profile.displayName)") }

                Section { permissionSection(f) } header: { Label2("Lock you") } footer: {
                    Text("You pick the apps. They stay on your phone. They can lock you right away, with no asking, for any length of time or with no end. You can ask for a break or a full unlock, or take it back any time.")
                }

                Section {
                    Button(f.muted ? "Unmute" : "Mute") { model.run { try await model.backend.setMuted(f.id, muted: !f.muted) } }
                    Button("Report \(f.profile.displayName)") { showReport = true }
                    Button("Remove friend", role: .destructive) { confirmRemove = true }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showSend) { SendLockSheet(target: f.profile, groupId: nil) }
            .sheet(isPresented: $showPermission) { NavigationStack { PermissionSetupView(friendId: f.id) } }
            .confirmationDialog("Remove \(f.profile.displayName)?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    model.run { try await model.backend.removeFriend(f.id) }
                    dismiss()
                }
            } message: { Text("Any lock between you ends.") }
            .confirmationDialog("Take it back?", isPresented: $confirmWithdraw, titleVisibility: .visible) {
                Button("Take it back", role: .destructive) { model.run { try await model.backend.setPermission(for: f.id, allow: false, choseApps: false) } }
            } message: { Text("\(f.profile.displayName) can't lock you anymore. A lock on you now ends. They get told.") }
            .confirmationDialog("What's wrong?", isPresented: $showReport, titleVisibility: .visible) {
                ForEach(["Harassment", "Spam", "Pretending to be someone", "Something else"], id: \.self) { reason in
                    Button(reason) {
                        model.run { try await model.backend.report(userId: f.id, reason: reason) }
                        model.errorText = "Reported. Thanks."
                    }
                }
            }
        } else {
            Text("They're gone.").foregroundStyle(Theme.slate)
        }
    }

    @ViewBuilder private func lockSection(_ f: Friend) -> some View {
        if let b = model.blockFromMe(to: f.id) {
            LockedByMeBlock(block: b, name: f.profile.displayName)
        } else if let b = model.blockOnMe, b.fromId == f.id {
            Text("\(f.profile.displayName) has you locked.").foregroundStyle(Theme.slate)
        } else if f.canLock {
            Button("Lock \(f.profile.displayName)…") { showSend = true }
                .buttonStyle(PrimaryButtonStyle())
        } else {
            Text("\(f.profile.displayName) hasn't said you can lock them. Ask them to turn it on.")
                .foregroundStyle(Theme.slate)
        }
    }

    @ViewBuilder private func permissionSection(_ f: Friend) -> some View {
        if f.canLockMe {
            Label("\(f.profile.displayName) can lock you", systemImage: "checkmark").foregroundStyle(Theme.moss)
            Button("Change apps") { showPermission = true }
            Button("Take it back", role: .destructive) { confirmWithdraw = true }
        } else {
            Button("Let \(f.profile.displayName) lock you…") { showPermission = true }
        }
    }
}

/// A running lock I put on someone: countdown, any ask from them, unlock.
struct LockedByMeBlock: View {
    @Environment(AppModel.self) private var model
    let block: Block
    let name: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(name) is locked").font(Theme.title)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(block.isIndefinite ? "Until you unlock" : "\(TimeText.clock(block.remaining(at: ctx.date))) left")
                    .font(Theme.time).foregroundStyle(Theme.latch)
                    .accessibilityLabel(block.isIndefinite ? "No end time, until you unlock" : "\(TimeText.words(block.remaining(at: ctx.date))) left")
                if block.isPaused(at: ctx.date) { Text("On a break").font(.footnote).foregroundStyle(Theme.slate) }
            }
            if let ask = model.pendingRequest(for: block.id) {
                Text("\(name) asked for \(ask.ask.label)\(ask.message.map { ": “\($0)”" } ?? "").").foregroundStyle(Theme.slate)
            }
            Button("Unlock") { model.run { try await model.backend.endBlock(block.id) } }
                .buttonStyle(QuietButtonStyle())
        }
    }
}

struct SendLockSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let target: UserProfile
    let groupId: String?
    private enum Choice: Hashable { case m15, m30, h1, h2, custom, indefinite }
    @State private var choice: Choice = .m30
    @State private var customText = "45"
    @State private var unit = 0               // 0 minutes, 1 hours, 2 days
    @State private var message = ""

    private var customMinutes: Int? {
        guard let n = Int(customText.trimmingCharacters(in: .whitespaces)), n > 0 else { return nil }
        let m = n * [1, 60, 1440][unit]
        return (1...BlockRules.maxLockMinutes).contains(m) ? m : nil
    }
    private var duration: BlockDuration? {
        switch choice {
        case .m15: return .minutes(15)
        case .m30: return .minutes(30)
        case .h1: return .minutes(60)
        case .h2: return .minutes(120)
        case .custom: return customMinutes.map { .minutes($0) }
        case .indefinite: return .untilUnlocked
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("How long", selection: $choice) {
                        Text("15 min").tag(Choice.m15)
                        Text("30 min").tag(Choice.m30)
                        Text("1 hour").tag(Choice.h1)
                        Text("2 hours").tag(Choice.h2)
                        Text("My own length").tag(Choice.custom)
                        Text("Until I unlock it").tag(Choice.indefinite)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if choice == .custom {
                        HStack {
                            TextField("45", text: $customText).keyboardType(.numberPad).frame(maxWidth: 80)
                                .accessibilityLabel("Amount")
                            Picker("Unit", selection: $unit) { Text("min").tag(0); Text("hours").tag(1); Text("days").tag(2) }.pickerStyle(.segmented)
                        }
                        if let m = customMinutes { Text("= \(TimeLabel.minutes(m))").font(.footnote).foregroundStyle(Theme.slate) }
                        else { Text("1 minute up to a year.").font(.footnote).foregroundStyle(Theme.slate) }
                    }
                } header: { Text("How long") } footer: {
                    if choice == .indefinite {
                        Text("No end time. It stays on until you unlock \(target.displayName). \(target.displayName) can ask for a break or a full unlock, and still has 2 emergency unblocks a day.")
                    }
                }
                Section {
                    TextField("Say something (optional)", text: $message, axis: .vertical)
                        .lineLimit(1...3)
                        .onChange(of: message) { _, v in if v.count > BlockRules.messageMaxLength { message = String(v.prefix(BlockRules.messageMaxLength)) } }
                } footer: { Text("\(message.count)/\(BlockRules.messageMaxLength)") }

                Section {
                    HoldToLock(title: "Hold to lock \(target.displayName)", enabled: duration != nil) {
                        guard let duration else { return }
                        Task {
                            let ok = await model.attempt { [backend = model.backend, id = target.id, message, groupId] in
                                try await backend.sendBlock(to: id, duration: duration, message: message, groupId: groupId)
                            }
                            try? await Task.sleep(for: .milliseconds(ok ? 700 : 200))
                            if ok { dismiss() }
                        }
                    }
                    .listRowInsets(.init())
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("Locks only the apps \(target.displayName) picked for you.")
                }
            }
            .navigationTitle("Lock \(target.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .withErrorBanner()
        }
        .presentationDetents([.large])
    }
}

/// "Let them lock me": pick apps, say yes once.
struct PermissionSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let friendId: String
    @State private var consent = false
    @State private var count = 0
    @State private var startedUp = false

    var body: some View {
        if let f = model.friend(friendId) {
            let scope = SelectionScope.blocker(f.id)
            Form {
                Section {
                    Text("Pick the apps \(f.profile.displayName) can lock on your phone. They stay on your phone. We never see which ones.")
                    NavigationLink {
                        model.blocking.picker(for: scope, onChange: { count = model.blocking.selectionCount(for: scope) })
                            .navigationTitle("Apps \(f.profile.displayName) can lock")
                    } label: {
                        LabeledContent("Apps", value: count == 0 ? "None yet" : "\(count) chosen")
                    }
                } header: { Text("1. Your apps") }

                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("\(f.profile.displayName) can lock these apps on your phone right away, with no asking.", systemImage: "lock")
                        Label("A lock can be for any length of time, **or have no end at all**: it stays on until \(f.profile.displayName) unlocks it.", systemImage: "infinity")
                        Label("You can ask for a break or a full unlock, use 2 emergency unblocks a day, turn blocking off, or take this back. \(f.profile.displayName) is told when you do.", systemImage: "hand.raised")
                    }
                    .font(.subheadline)
                    Toggle("I understand a lock can have no end", isOn: $consent)
                } header: { Text("2. What you're agreeing to") }

                Section {
                    Button("Say yes") {
                        Task {
                            if await model.attempt({ try await model.backend.setPermission(for: f.id, allow: true, choseApps: count > 0) }) { dismiss() }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!consent || count == 0)
                    .listRowInsets(.init()).listRowBackground(Color.clear)
                } footer: { Text("It only goes one way. \(f.profile.displayName) decides separately if you can lock them.") }
            }
            .navigationTitle("Let \(f.profile.displayName) lock you")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .withErrorBanner()
            .onAppear {
                count = model.blocking.selectionCount(for: scope)
                // Only the first time: coming back from the app picker must not undo the switch.
                if !startedUp { consent = f.canLockMe; startedUp = true }
            }
        }
    }
}
