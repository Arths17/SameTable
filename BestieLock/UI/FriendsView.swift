import SwiftUI

struct FriendsView: View {
    @Environment(AppModel.self) private var model
    @State private var showAdd = false

    var body: some View {
        List {
            if let b = model.blockOnMe {
                Section {
                    Button { model.showLocked = true } label: { LockedBanner(block: b) }
                        .listRowBackground(Theme.latch)
                }
            }

            if !model.requestsForMe.isEmpty {
                Section { ForEach(model.requestsForMe) { UnlockAskRow(request: $0) } } header: { Label2("Asking you to unlock") }
            }

            if !model.incomingRequests.isEmpty {
                Section {
                    ForEach(model.incomingRequests) { f in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(f.profile.displayName).font(Theme.body.weight(.semibold))
                                Text("@\(f.profile.username)").font(.footnote).foregroundStyle(Theme.slate)
                            }
                            .accessibilityElement(children: .combine)
                            Spacer()
                            Button("Decline") { model.run { try await model.backend.respondToFriendRequest(from: f.id, accept: false) } }
                                .buttonStyle(.borderless).foregroundStyle(Theme.slate)
                                .accessibilityLabel("Decline \(f.profile.displayName)")
                            Button("Accept") { model.run { try await model.backend.respondToFriendRequest(from: f.id, accept: true) } }
                                .buttonStyle(.borderless).fontWeight(.semibold)
                                .accessibilityLabel("Accept \(f.profile.displayName)")
                        }
                    }
                } header: { Label2("Wants to be friends") }
            }

            Section {
                if model.friends.isEmpty {
                    Text("No friends yet. Tap + and add someone by username or code.")
                        .foregroundStyle(Theme.slate)
                }
                ForEach(model.friends) { f in
                    NavigationLink(value: f.id) { FriendRow(friend: f) }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { model.run { try await model.backend.removeFriend(f.id) } } label: { Label("Remove", systemImage: "person.badge.minus") }
                            Button { model.run { try await model.backend.setMuted(f.id, muted: !f.muted) } } label: {
                                Label(f.muted ? "Unmute" : "Mute", systemImage: f.muted ? "bell" : "bell.slash")
                            }.tint(Theme.slate)
                        }
                }
                ForEach(model.outgoingRequests) { f in
                    HStack {
                        Text(f.profile.displayName)
                        Spacer()
                        Text("Asked").foregroundStyle(Theme.slate)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: { Label2("Friends") }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle("Friends")
        .navigationDestination(for: String.self) { FriendDetailView(friendId: $0) }
        .toolbar {
            Button { showAdd = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add friend")
        }
        .sheet(isPresented: $showAdd) { AddFriendSheet() }
    }
}

struct LockedBanner: View {
    @Environment(AppModel.self) private var model
    let block: Block
    var body: some View {
        let sender = model.name(of: block.fromId)
        VStack(alignment: .leading, spacing: 2) {
            Text("\(sender) locked you").font(.body.weight(.bold))
            Text(block.isPaused(at: model.now) ? "On a break" : block.leftText(at: model.now))
                .font(.subheadline)
        }
        .foregroundStyle(Theme.onLatch)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the lock screen")
    }
}

struct FriendRow: View {
    @Environment(AppModel.self) private var model
    let friend: Friend

    var status: String {
        if let b = model.blockFromMe(to: friend.id) { return "Locked by you · \(b.leftText(at: model.now))" }
        if let b = model.blockOnMe, b.fromId == friend.id { return "Locked you · \(b.leftText(at: model.now))" }
        var parts: [String] = []
        if friend.canLock && friend.canLockMe { parts.append("Partners") }
        else if friend.canLock { parts.append("You can lock them") }
        else if friend.canLockMe { parts.append("Can lock you") }
        if friend.muted { parts.append("Muted") }
        return parts.isEmpty ? "@\(friend.profile.username)" : parts.joined(separator: " · ")
    }

    var body: some View {
        let lockedByMe = model.blockFromMe(to: friend.id) != nil
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.profile.displayName).font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(status).font(.footnote).foregroundStyle(lockedByMe ? Theme.latch : Theme.slate)
            }
            Spacer()
            LatchGlyph(locked: lockedByMe)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct UnlockAskRow: View {
    @Environment(AppModel.self) private var model
    let request: UnblockRequest
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(model.name(of: request.fromId)) wants out").font(Theme.body.weight(.semibold))
            Text("Asked for \(request.ask.label)").foregroundStyle(Theme.slate)
            if let m = request.message { Text("“\(m)”").italic().foregroundStyle(Theme.ink) }
            HStack {
                Button("Not now") { model.run { try await model.backend.respondToUnblockRequest(request.id, approve: false) } }
                    .buttonStyle(QuietButtonStyle())
                Button(request.ask == .indefinitely ? "Unlock" : "Give break") { model.run { try await model.backend.respondToUnblockRequest(request.id, approve: true) } }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(.vertical, 4)
    }
}

struct AddFriendSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Username or code", text: $query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Send request") {
                        Task { if await model.attempt({ try await model.backend.addFriend(usernameOrCode: query) }) { dismiss() } }
                    }
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                } footer: { Text("They have to accept before anything can be locked.") }

                Section("Your invite") {
                    LabeledContent("Code", value: model.snapshot.inviteCode)
                    ShareLink(item: URL(string: "\(AppConfig.inviteScheme)://add?code=\(model.snapshot.inviteCode)")!,
                              message: Text("Add me on Offlimits. Code: \(model.snapshot.inviteCode)")) {
                        Text("Share invite link")
                    }
                }
            }
            .navigationTitle("Add a friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .withErrorBanner()
        }
    }
}
