import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmOff = false
    @State private var deletePassword = ""
    @State private var confirmDelete = false

    var body: some View {
        List {
            Section {
                Toggle("Let others lock me", isOn: Binding(
                    get: { model.snapshot.blockingEnabled },
                    set: { on in
                        if on { model.run { try await model.backend.setBlockingEnabled(true) } } else { confirmOff = true }
                    }))
            } header: { Label2("Blocking") } footer: {
                Text("Off means nobody can lock you. People you've said yes to are told.")
            }

            Section {
                LabeledContent("Screen Time access", value: authText)
                if model.authorization == .notDetermined {
                    Button("Allow Screen Time access") { Task { await model.requestScreenTimeAccess() } }
                }
            } header: { Label2("Your apps") } footer: {
                Text("You pick the apps separately for each person you let lock you. Those picks stay on this phone. Nobody else, including us, can see which apps.")
            }

            Section {
                LabeledContent("Username", value: "@\(model.me?.username ?? "")")
                LabeledContent("Invite code", value: model.snapshot.inviteCode)
                Link("Contact support", destination: URL(string: "mailto:\(AppConfig.supportEmail)")!)
                Button("Sign out") { model.signOut() }
                Button("Delete account", role: .destructive) { confirmDelete = true }
            } header: { Label2("Account") }

            #if DEBUG
            if let mock = model.backend as? MockBackend {
                Section {
                    Button("Maya locks me 15 min") { mock.simulateBlock(from: "maya", duration: .minutes(15), message: "Bio exam Thursday. Phone away.") }
                    Button("Maya locks me until she unlocks") { mock.simulateBlock(from: "maya", duration: .untilUnlocked, message: nil) }
                    Button("Maya locks me via Finals crew") { mock.simulateBlock(from: "maya", duration: .minutes(30), message: "library time", groupId: "g-crew") }
                    Button("Locker approves my ask") { mock.simulateAnswer(approve: true) }
                    Button("Locker declines my ask") { mock.simulateAnswer(approve: false) }
                    Button("Locker lifts the lock") { mock.simulateBlockerLifts() }
                } header: { Label2("Mock backend (debug only)") }
            }
            #endif
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Settings")
                .confirmationDialog("Turn blocking off?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Turn off", role: .destructive) { model.run { try await model.backend.setBlockingEnabled(false) } }
        } message: { Text("Any lock on you ends now. Whoever locked you is told.") }
        .alert("Delete your account?", isPresented: $confirmDelete) {
            SecureField("Your password", text: $deletePassword)
            Button("Delete everything", role: .destructive) {
                let pw = deletePassword
                deletePassword = ""
                Task { _ = await model.deleteAccount(password: pw) }
            }
            Button("Cancel", role: .cancel) { deletePassword = "" }
        } message: { Text("Your profile, friends and history are removed. This can't be undone. Type your password to confirm.") }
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
