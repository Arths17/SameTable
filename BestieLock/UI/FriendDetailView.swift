import SwiftUI

struct FriendDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let friendId: String
    @State private var showSend = false
    @State private var showPartner = false
    @State private var confirmRemove = false
    @State private var confirmUnpair = false
    @State private var reportReason: String?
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

                Section { lockSection(f) } header: { Label2("Lock") }

                Section { partnerSection(f) } header: { Label2("Partner") } footer: {
                    Text("Partners can lock each other instantly, until they unlock it. Built for study sessions.")
                }

                Section {
                    Button(f.muted ? "Unmute" : "Mute") { model.run { try await model.backend.setMuted(f.id, muted: !f.muted) } }
                    Button("Report \(f.profile.displayName)") { showReport = true }
                    Button("Remove friend", role: .destructive) { confirmRemove = true }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showSend) { SendLockSheet(friend: f) }
            .sheet(isPresented: $showPartner) { NavigationStack { PartnerSetupView(friendId: f.id) } }
            .confirmationDialog("Remove \(f.profile.displayName)?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    model.run { try await model.backend.removeFriend(f.id) }
                    dismiss()
                }
            } message: { Text("Any lock between you ends.") }
            .confirmationDialog("Unpair from \(f.profile.displayName)?", isPresented: $confirmUnpair, titleVisibility: .visible) {
                Button("Unpair", role: .destructive) { model.run { try await model.backend.setPartnership(with: f.id, agree: false, choseApps: false) } }
            } message: { Text("They get told. Locks between you end.") }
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
            VStack(alignment: .leading, spacing: 10) {
                Text("\(f.profile.displayName) is locked").font(Theme.title)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(b.duration == .untilUnlocked ? "Until you unlock" : "\(TimeText.clock(b.remaining(at: ctx.date))) left")
                        .font(Theme.time).foregroundStyle(Theme.latch)
                        .accessibilityLabel("\(TimeText.words(b.remaining(at: ctx.date))) left")
                }
                if let ask = model.pendingRequest(for: b.id) {
                    Text("\(f.profile.displayName) asked to unlock \(ask.ask.label).").foregroundStyle(Theme.slate)
                }
                Button("Unlock") { model.run { try await model.backend.endBlock(b.id) } }
                    .buttonStyle(QuietButtonStyle())
            }
        } else if let b = model.blockOnMe, b.fromId == f.id {
            Text("\(f.profile.displayName) has you locked.").foregroundStyle(Theme.slate)
        } else {
            Button("Lock \(f.profile.displayName)…") { showSend = true }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    @ViewBuilder private func partnerSection(_ f: Friend) -> some View {
        let p = f.partnership
        if f.isPartner {
            Label("You're partners", systemImage: "link").foregroundStyle(Theme.moss)
            Button("Change apps \(f.profile.displayName) can lock") { showPartner = true }
            Button("Unpair", role: .destructive) { confirmUnpair = true }
        } else if let p, p.iAgreed {
            Text("Waiting on \(f.profile.displayName) to say yes.").foregroundStyle(Theme.slate)
            Button("Cancel", role: .destructive) { confirmUnpair = true }
        } else if let p, p.theyAgreed {
            Text("\(f.profile.displayName) wants to be partners.").foregroundStyle(Theme.ink)
            Button("Set it up") { showPartner = true }
        } else {
            Button("Become partners…") { showPartner = true }
        }
    }
}

struct SendLockSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let friend: Friend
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
                    if friend.isPartner {
                        Toggle("Until I unlock it", isOn: $untilUnlocked)
                    }
                } header: { Text("How long") } footer: {
                    if untilUnlocked { Text("Stays on until you unlock it. Ends by itself after \(BlockRules.untilUnlockedSafetyHours) hours.") }
                }
                Section {
                    TextField("Say something (optional)", text: $message, axis: .vertical)
                        .lineLimit(1...3)
                        .onChange(of: message) { _, v in if v.count > BlockRules.messageMaxLength { message = String(v.prefix(BlockRules.messageMaxLength)) } }
                } footer: { Text("\(message.count)/\(BlockRules.messageMaxLength)") }

                Section {
                    HoldToLock(title: "Hold to lock \(friend.profile.displayName)") {
                        Task {
                            let ok = await model.attempt { try await model.backend.sendBlock(to: friend.id, duration: duration, message: message) }
                            try? await Task.sleep(for: .milliseconds(ok ? 700 : 200))
                            if ok { dismiss() }
                        }
                    }
                    .listRowInsets(.init())
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("Locks only the apps \(friend.profile.displayName) picked. They can end it for an emergency, twice a day.")
                }
            }
            .navigationTitle("Lock \(friend.profile.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
        }
        .presentationDetents([.large])
    }
}

struct PartnerSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let friendId: String
    @State private var consent = false
    @State private var count = 0

    var body: some View {
        if let f = model.friend(friendId) {
            let scope = SelectionScope.partner(f.id)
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
                    Text("You can still ask them to unlock, use an emergency unblock (2 a day), turn blocking off, or unpair. They're told when you do.")
                        .font(.footnote).foregroundStyle(Theme.slate)
                } header: { Text("2. Say yes") }

                Section {
                    Button("Agree") {
                        Task {
                            if await model.attempt({ try await model.backend.setPartnership(with: f.id, agree: true, choseApps: count > 0) }) { dismiss() }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!consent || count == 0)
                    .listRowInsets(.init()).listRowBackground(Color.clear)
                } footer: { Text("Needs both of you to say yes.") }
            }
            .navigationTitle("Partner with \(f.profile.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .onAppear {
                count = model.blocking.selectionCount(for: scope)
                consent = f.partnership?.iAgreed == true
            }
        }
    }
}
