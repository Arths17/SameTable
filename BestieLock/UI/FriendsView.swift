import SwiftUI

/// Friends are how you find people for a table. Adding one only lets you invite each other to tables.
struct FriendsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var invitationCode: String?
    @State private var query = ""
    @State private var busy = false
    @State private var removing: Friend?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("Friends").font(Theme.display).foregroundStyle(Theme.ink)

                SectionLabel("Add someone")
                if invitationCode != nil {
                    Text("Your friend shared a code. Review it below and choose Add to send a request. This doesn't share your goals or join a table.").font(.footnote).foregroundStyle(Theme.inkSoft)
                }
                let addLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                addLayout {
                    TextField("Their username or code (TBL-…)", text: $query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().paperField("add")
                    Button("Add") {
                        busy = true
                        Task {
                            if await model.attempt({ [backend = model.backend, query] in try await backend.addFriend(usernameOrCode: query) }) { query = "" }
                            busy = false
                        }
                    }
                    .buttonStyle(QuietButtonStyle()).disabled(busy || query.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                HStack {
                    Text("Your code").font(.footnote).foregroundStyle(Theme.inkSoft)
                    Text(model.snapshot.inviteCode).font(Theme.hand(26)).foregroundStyle(Theme.ink)
                    Spacer()
                    ShareLink(item: AppRoute.friend(model.snapshot.inviteCode).url) { Image(systemName: "square.and.arrow.up").frame(width: Theme.minTap, height: Theme.minTap) }
                        .accessibilityLabel("Share your code")
                }

                if !model.incomingRequests.isEmpty {
                    SectionLabel("Asked to join you")
                    ForEach(model.incomingRequests) { f in
                        HStack {
                            Initials(name: f.profile.displayName)
                            Text(f.profile.displayName).foregroundStyle(Theme.ink)
                            Spacer()
                            Button("Accept") { model.run { try await model.backend.respondToFriendRequest(from: f.id, accept: true) } }.buttonStyle(QuietButtonStyle()).fontWeight(.semibold)
                            Button("Decline") { model.run { try await model.backend.respondToFriendRequest(from: f.id, accept: false) } }.buttonStyle(QuietButtonStyle())
                        }
                    }
                }
                if !model.outgoingRequests.isEmpty {
                    SectionLabel("Waiting on")
                    ForEach(model.outgoingRequests) { f in
                        HStack {
                            Initials(name: f.profile.displayName)
                            Text(f.profile.displayName).foregroundStyle(Theme.ink)
                            Spacer()
                            Button("Cancel") { model.run { try await model.backend.removeFriend(f.id) } }.buttonStyle(QuietButtonStyle())
                        }
                    }
                }

                SectionLabel("Your people")
                if model.friends.isEmpty {
                    Text("Nobody yet. Share your code, or add someone above.").font(Theme.hand(26, relativeTo: .title2)).foregroundStyle(Theme.ink).rotationEffect(.degrees(-1))
                }
                ForEach(model.friends) { f in
                    HStack(spacing: Theme.Space.m) {
                        Initials(name: f.profile.displayName)
                        VStack(alignment: .leading) {
                            Text(f.profile.displayName).foregroundStyle(Theme.ink)
                            Text("@\(f.profile.username)").font(.footnote).foregroundStyle(Theme.inkSoft)
                        }
                        Spacer()
                        Menu {
                            Button(f.muted ? "Unmute" : "Mute") { model.run { try await model.backend.setMuted(f.id, muted: !f.muted) } }
                            Button("Remove friend", role: .destructive) { removing = f }
                        } label: { Image(systemName: "ellipsis").frame(width: Theme.minTap, height: Theme.minTap) }
                            .accessibilityLabel("Options for \(f.profile.displayName)")
                        SafetyMenu(userId: f.id, name: f.profile.displayName) { Image(systemName: "flag").frame(width: Theme.minTap, height: Theme.minTap) }
                            .accessibilityLabel("Report or block \(f.profile.displayName)")
                    }
                    .frame(minHeight: Theme.minTap)
                }
            }
            .padding(Theme.Space.xl)
        }
        .onAppear { if let invitationCode { query = invitationCode } }
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .background(PaperBackground(lamp: 0.25))
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Remove \(removing?.profile.displayName ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove", role: .destructive) { if let f = removing { model.run { try await model.backend.removeFriend(f.id) } } }
        }
    }
}
