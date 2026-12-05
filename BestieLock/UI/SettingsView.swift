import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var friendCount = 0
    @State private var confirmOff = false
    @State private var confirmDelete = false

    var body: some View {
        List {
            Section {
                Toggle("Let friends lock me", isOn: Binding(
                    get: { model.snapshot.blockingEnabled },
                    set: { on in
                        if on { model.run { try await model.backend.setBlockingEnabled(true) } } else { confirmOff = true }
                    }))
            } header: { Label2("Blocking") } footer: {
                Text("Off means nobody can lock you. Partners are told.")
            }

            Section {
                NavigationLink {
                    model.blocking.picker(for: .friends, onChange: { friendCount = model.blocking.selectionCount(for: .friends) })
                        .navigationTitle("Apps friends can lock")
                } label: {
                    LabeledContent("Apps friends can lock", value: friendCount == 0 ? "None yet" : "\(friendCount)")
                }
                LabeledContent("Screen Time access", value: authText)
                if model.authorization == .notDetermined {
                    Button("Allow Screen Time access") { Task { await model.requestScreenTimeAccess() } }
                }
            } header: { Label2("Your apps") } footer: {
                Text("What you pick stays on this phone. Nobody else, including us, can see which apps.")
            }

            Section {
                LabeledContent("Username", value: "@\(model.me?.username ?? "")")
                LabeledContent("Invite code", value: model.snapshot.inviteCode)
                Link("Contact support", destination: URL(string: "mailto:\(AppConfig.supportEmail)")!)
                Button("Sign out") { model.backend.signOut() }
                Button("Delete account", role: .destructive) { confirmDelete = true }
            } header: { Label2("Account") }

            #if DEBUG
            if let mock = model.backend as? MockBackend {
                Section {
                    Button("Maya (partner) locks me 15 min") { mock.simulateBlock(from: "maya", duration: .minutes(15), message: "Bio exam Thursday. Phone away.") }
                    Button("Maya locks me until she unlocks") { mock.simulateBlock(from: "maya", duration: .untilUnlocked, message: nil) }
                    Button("Dev (friend) locks me 30 min") { mock.simulateBlock(from: "dev", duration: .minutes(30), message: "lol") }
                    Button("Partner approves my ask") { mock.simulateAnswer(approve: true) }
                    Button("Partner declines my ask") { mock.simulateAnswer(approve: false) }
                    Button("Partner lifts the lock") { mock.simulatePartnerLifts() }
                } header: { Label2("Mock backend (debug only)") }
            }
            #endif
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Settings")
        .onAppear { friendCount = model.blocking.selectionCount(for: .friends) }
        .confirmationDialog("Turn blocking off?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Turn off", role: .destructive) { model.run { try await model.backend.setBlockingEnabled(false) } }
        } message: { Text("Any lock on you ends now. Partners are told.") }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { model.run { try await model.backend.deleteAccount() } }
        } message: { Text("Your profile, friends and history are removed. This can't be undone.") }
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
