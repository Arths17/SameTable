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
                    Text("You pick the apps. They stay on your phone. They can lock you right away, with no asking. You can ask them to unlock, or take it back any time.")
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
                Text(block.duration == .untilUnlocked ? "Until you unlock" : "\(TimeText.clock(block.remaining(at: ctx.date))) left")
                    .font(Theme.time).foregroundStyle(Theme.latch)
                    .accessibilityLabel(block.duration == .untilUnlocked ? "Until you unlock" : "\(TimeText.words(block.remaining(at: ctx.date))) left")
            }
            if let ask = model.pendingRequest(for: block.id) {
                Text("\(name) asked to unlock \(ask.ask.label).").foregroundStyle(Theme.slate)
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
    @State private var minutes = 30
    @State private var untilUnlocked = false
    @State private var message = ""

    var duration: BlockDuration { untilUnlocked ? .untilUnlocked : .minutes(minutes) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("How long", selection: $minutes) {
                        ForEach(BlockRules.allowedMinutes, id: \.self) { Text($0 == 60 ? "1 hr" : "\($0) min").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(untilUnlocked)
                    Toggle("Until I unlock it", isOn: $untilUnlocked)
                } header: { Text("How long") } footer: {
                    if untilUnlocked { Text("Stays on until you unlock it. Ends by itself after \(BlockRules.untilUnlockedSafetyHours) hours.") }
                }
                Section {
                    TextField("Say something (optional)", text: $message, axis: .vertical)
                        .lineLimit(1...3)
                        .onChange(of: message) { _, v in if v.count > BlockRules.messageMaxLength { message = String(v.prefix(BlockRules.messageMaxLength)) } }
                } footer: { Text("\(message.count)/\(BlockRules.messageMaxLength)") }

                Section {
                    HoldToLock(title: "Hold to lock \(target.displayName)") {
                        Task {
                            let ok = await model.attempt { try await model.backend.sendBlock(to: target.id, duration: duration, message: message, groupId: groupId) }
                            try? await Task.sleep(for: .milliseconds(ok ? 700 : 200))
                            if ok { dismiss() }
                        }
                    }
                    .listRowInsets(.init())
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("Locks only the apps \(target.displayName) picked for you. They can end it for an emergency, twice a day.")
                }
            }
            .navigationTitle("Lock \(target.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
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
                    Toggle("\(f.profile.displayName) can lock these apps right away, with no asking.", isOn: $consent)
                    Text("You can still ask them to unlock, use an emergency unblock (2 a day), turn blocking off, or take this back. They're told when you do.")
                        .font(.footnote).foregroundStyle(Theme.slate)
                } header: { Text("2. Say yes") }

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
            .onAppear {
                count = model.blocking.selectionCount(for: scope)
                consent = f.canLockMe
            }
        }
    }
}
