import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var deletePassword = ""
    @State private var confirmDelete = false
    @State private var showPicker = false

    var body: some View {
        List {
            Section {
                LabeledContent("Screen Time access", value: authText)
                if model.authorization == .notDetermined {
                    Button("Allow Screen Time access") { Task { await model.requestScreenTimeAccess() } }
                }
                Button("Choose my study apps (\(model.blocking.selectionCount(for: .mine)))") { showPicker = true }
            } header: { SectionLabel("Lock myself") } footer: {
                Text("Optional. When you start a session you can lock these apps on this phone, and only you can start or end it. The list stays on this phone. Nobody else can lock, unlock or see your apps.")
            }

            #if DEBUG
            Section { NavigationLink("Nib gallery") { NibGalleryView() } } header: { SectionLabel("Debug") }
            #endif
            if !model.snapshot.blocked.isEmpty {
                Section {
                    ForEach(model.snapshot.blocked) { p in
                        HStack { Text(p.displayName); Spacer(); Button("Unblock") { model.run { try await model.backend.unblock(p.id) } } }
                    }
                } header: { SectionLabel("Blocked people") }
            }
            Section {
                LabeledContent("Username", value: "@\(model.me?.username ?? "")")
                LabeledContent("Invite code", value: model.snapshot.inviteCode)
                Link("Contact support", destination: URL(string: "mailto:\(AppConfig.supportEmail)")!)
                Button("Sign out") { model.signOut() }
                Button("Delete account", role: .destructive) { confirmDelete = true }
            } header: { SectionLabel("Account") }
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
