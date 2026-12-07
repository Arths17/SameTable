import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var deletePassword = ""
    @State private var confirmDelete = false
    @State private var showPicker = false

    var body: some View {
        List {
            Section {
                Toggle("Show my countdown outside SameTable", isOn: Binding(get: { model.surfaces.enabled }, set: {
                    model.surfaces.setEnabled($0, session: model.participation, owner: model.journal.owner)
                }))
                if let message = model.surfaces.message { Text(message).font(.footnote) }
            } header: { SectionLabel("Widgets & Live Activities") } footer: {
                Text("Off by default. Widgets open your nook without showing activity. Opt in to your own countdown and a Live Activity. Goals, tables and friends are never included. iOS controls widget refresh and Live Activity availability.")
            }

            Section {
                Toggle("Remind me when focus ends", isOn: Binding(get: { model.reminders.enabled }, set: { on in
                    Task { await model.setReminderPreference(on) }
                })).disabled(model.reminders.requesting)
                if let message = model.reminders.message { Text(message).font(.footnote).foregroundStyle(Theme.inkSoft) }
                Toggle("A daily moment for my commitments", isOn: Binding(get: { model.dailyReminder.service.enabled }, set: { on in
                    Task {
                        await model.dailyReminder.service.setEnabled(on, session: model.dailyReminder.session(hasCommitments: !model.commitments.isEmpty), owner: model.journal.owner)
                        model.dailyReminder.reconcile(owner: model.journal.owner, hasCommitments: !model.commitments.isEmpty, force: true)
                    }
                })).disabled(model.dailyReminder.service.requesting)
                if model.dailyReminder.service.enabled {
                    DatePicker("Daily reminder", selection: Binding(get: { model.dailyReminder.time }, set: {
                        model.dailyReminder.setTime($0, owner: model.journal.owner, hasCommitments: !model.commitments.isEmpty)
                    }), displayedComponents: .hourAndMinute)
                }
                if let message = model.dailyReminder.service.message { Text(message).font(.footnote) }
                Link("Notification settings", destination: URL(string: UIApplication.openSettingsURLString)!)
            } header: { SectionLabel("A gentle reminder") } footer: {
                Text("Off by default. Choose a session-end reminder or one daily local reminder while you have commitments. Goals, table names and friends never appear on the Lock Screen. No streak reminders, marketing or server notifications.")
            }
            Section {
                LabeledContent("Screen Time access", value: authText)
                if model.authorization == .notDetermined || model.authorization == .denied {
                    Button("Allow Screen Time access") { Task { await model.requestScreenTimeAccess() } }
                }
                Button("Choose my study apps (\(model.blocking.selectionCount(for: .mine)))") { showPicker = true }
            } header: { SectionLabel("Lock myself") } footer: {
                Text("Optional. When you start a session you can lock these apps on this phone, and only you can start or end it. The list stays on this phone. Nobody else can lock, unlock or see your apps.")
            }

            #if DEBUG
            Section {
                NavigationLink("Nib gallery") { NibGalleryView() }
                NavigationLink("Local cosmetic purchase lab") { CosmeticStoreView() }
            } header: { SectionLabel("Debug") }
            #endif
            if !model.snapshot.blocked.isEmpty {
                Section {
                    ForEach(model.snapshot.blocked) { p in
                        HStack { Text(p.displayName); Spacer(); Button("Unblock") { model.run { try await model.backend.unblock(p.id) } } }
                    }
                } header: { SectionLabel("Blocked people") }
            }
            if model.signedIn {
            Section {
                LabeledContent("Username", value: "@\(model.me?.username ?? "")")
                LabeledContent("Invite code", value: model.snapshot.inviteCode)
                Link("Contact support", destination: URL(string: "mailto:\(AppConfig.supportEmail)")!)
                Button("Sign out") { model.signOut() }
                Button("Delete account", role: .destructive) { confirmDelete = true }
            } header: { SectionLabel("Account") }
            } else {
                Section {
                    Text("Your focus history lives on this phone. Sign in on the Friends tab for private tables.")
                    Button("Clear personal focus history", role: .destructive) {
                        do { try model.journal.update {
                            $0.personalFinishedTotal = $0.completedGoals
                            $0.reflection = nil
                            $0.personalUnlocked = $0.unlockedNookRewards
                            $0.personalStyle = $0.nookStyle
                            $0.history.removeAll()
                        } }
                        catch { model.errorText = error.localizedDescription }
                    }
                } header: { SectionLabel("On this phone") }
            }
        }
        .listRowBackgroundTheme()
        .contentMargins(.bottom, 96, for: .scrollContent)
        .onPaper()
        .navigationTitle("Settings")
        .sheet(isPresented: $showPicker) { StudyAppsPicker() }
        .alert("Delete your account?", isPresented: $confirmDelete) {
            SecureField("Your password", text: $deletePassword)
            Button("Delete everything", role: .destructive) {
                let pw = deletePassword
                deletePassword = ""
                Task { _ = await model.deleteAccount(password: pw) }
            }
            Button("Cancel", role: .cancel) { deletePassword = "" }
        } message: { Text("Your profile and friends are removed and you leave your tables. This can't be undone. Type your password to confirm.") }
    }

    private var authText: String {
        switch model.authorization {
        case .approved: return "On"
        case .denied: return "Off"
        case .notDetermined: return "Not asked"
        case .unavailable: return "Test mode"
        }
    }
}

private extension View {
    func listRowBackgroundTheme() -> some View { listRowBackground(Theme.card.opacity(0.7)) }
}
