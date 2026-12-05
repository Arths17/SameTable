import SwiftUI

struct GroupsView: View {
    @Environment(AppModel.self) private var model
    @State private var showCreate = false

    var body: some View {
        List {
            let invites = model.snapshot.groups.filter { $0.iAmInvited }
            if !invites.isEmpty {
                Section {
                    ForEach(invites) { g in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(g.name).font(Theme.body.weight(.semibold))
                            Text("\(g.members.count) in. Joining doesn't let anyone lock you. You decide that after.")
                                .font(.footnote).foregroundStyle(Theme.slate)
                            HStack {
                                Button("No thanks") { model.run { try await model.backend.respondToGroupInvite(g.id, accept: false) } }
                                    .buttonStyle(QuietButtonStyle())
                                Button("Join") { model.run { try await model.backend.respondToGroupInvite(g.id, accept: true) } }
                                    .buttonStyle(PrimaryButtonStyle())
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: { Label2("Invites") }
            }
            Section {
                let mine = model.snapshot.groups.filter { !$0.iAmInvited }
                if mine.isEmpty { Text("No groups yet. Make one for the people you study or live with.").foregroundStyle(Theme.slate) }
                ForEach(mine) { g in
                    NavigationLink(value: g.id) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.name).font(Theme.body.weight(.semibold))
                            Text("\(g.members.count == 1 ? "1 person" : "\(g.members.count) people") · \(g.iAllow.count) can lock you")
                                .font(.footnote).foregroundStyle(Theme.slate)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } header: { Label2("Groups") }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle("Groups")
        .navigationDestination(for: String.self) { GroupDetailView(groupId: $0) }
        .toolbar { Button { showCreate = true } label: { Image(systemName: "plus") }.accessibilityLabel("New group") }
        .sheet(isPresented: $showCreate) { CreateGroupSheet() }
    }
}

struct CreateGroupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var picked: Set<String> = []

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Group name", text: $name) } footer: { Text("Up to \(BlockRules.groupNameMaxLength) characters.") }
                Section("Add friends") {
                    ForEach(model.friends) { f in
                        Button {
                            if picked.contains(f.id) { picked.remove(f.id) } else { picked.insert(f.id) }
                        } label: {
                            HStack {
                                Text(f.profile.displayName).foregroundStyle(Theme.ink)
                                Spacer()
                                if picked.contains(f.id) { Image(systemName: "checkmark").foregroundStyle(Theme.latch) }
                            }
                        }
                        .accessibilityAddTraits(picked.contains(f.id) ? .isSelected : [])
                    }
                }
                Section {
                    Button("Make group") {
                        Task { if await model.attempt({ try await model.backend.createGroup(name: name, inviteIds: Array(picked)) }) { dismiss() } }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                } footer: { Text("They get asked to join. Being in a group doesn't let anyone lock anyone.") }
            }
            .navigationTitle("New group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .withErrorBanner()
        }
    }
}

struct GroupDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let groupId: String
    @State private var count = 0
    @State private var lockTarget: UserProfile?
    @State private var confirmAllow: UserProfile?
    @State private var confirmLeave = false

    var body: some View {
        if let g = model.snapshot.groups.first(where: { $0.id == groupId }) {
            let scope = SelectionScope.group(g.id)
            List {
                Section {
                    NavigationLink {
                        model.blocking.picker(for: scope, onChange: { count = model.blocking.selectionCount(for: scope) })
                            .navigationTitle("Apps this group can lock")
                    } label: {
                        LabeledContent("Apps", value: count == 0 ? "None yet" : "\(count) chosen")
                    }
                } header: { Label2("Your apps for this group") } footer: {
                    Text("Pick these first. They stay on your phone and apply to anyone here you say yes to.")
                }

                Section {
                    ForEach(g.members.filter { $0.id != model.me?.id }) { m in
                        memberRow(g, m)
                    }
                    ForEach(g.invited) { m in
                        HStack { Text(m.displayName); Spacer(); Text("Asked").foregroundStyle(Theme.slate) }
                            .accessibilityElement(children: .combine)
                    }
                } header: { Label2("People") } footer: {
                    Text("The switch is your yes: that person can lock you right away, for any length of time or with no end. The lock button shows when they said yes to you.")
                }

                Section { Button("Leave group", role: .destructive) { confirmLeave = true } }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(g.name)
            .onAppear { count = model.blocking.selectionCount(for: scope) }
            .sheet(item: $lockTarget) { SendLockSheet(target: $0, groupId: g.id) }
            .confirmationDialog("Let \(confirmAllow?.displayName ?? "them") lock you?", isPresented: Binding(get: { confirmAllow != nil }, set: { if !$0 { confirmAllow = nil } }), titleVisibility: .visible) {
                Button("Say yes") {
                    if let m = confirmAllow { model.run { try await model.backend.setGroupPermission(groupId: g.id, memberId: m.id, allow: true, choseApps: count > 0) } }
                    confirmAllow = nil
                }
                Button("Cancel", role: .cancel) { confirmAllow = nil }
            } message: {
                Text("They can lock you right away, for any length of time, or with no end at all (until they unlock you). You can ask for a break or a full unlock, use 2 emergency unblocks a day, turn blocking off, or take this back. They're told when you do.")
            }
            .confirmationDialog("Leave \(g.name)?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Leave", role: .destructive) { model.run { try await model.backend.leaveGroup(g.id) }; dismiss() }
            } message: { Text("Locks through this group end.") }
        }
    }

    @ViewBuilder private func memberRow(_ g: FriendGroup, _ m: UserProfile) -> some View {
        let lockedByMe = model.blockFromMe(to: m.id) != nil
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { g.iAllow.contains(m.id) },
                set: { on in
                    if on { confirmAllow = m }      // saying yes needs a clear "I understand"
                    else { model.run { try await model.backend.setGroupPermission(groupId: g.id, memberId: m.id, allow: false, choseApps: count > 0) } }
                }
            )) {
                VStack(alignment: .leading) {
                    Text(m.displayName).font(Theme.body.weight(.semibold))
                    Text(g.iAllow.contains(m.id) ? "Can lock you" : "Can't lock you").font(.footnote).foregroundStyle(Theme.slate)
                }
            }
            .disabled(count == 0 && !g.iAllow.contains(m.id))
            if lockedByMe, let b = model.blockFromMe(to: m.id) {
                LockedByMeBlock(block: b, name: m.displayName)
            } else if g.allowMe.contains(m.id) {
                Button("Lock \(m.displayName)…") { lockTarget = m }.buttonStyle(QuietButtonStyle())
            }
        }
        .padding(.vertical, 4)
    }
}

extension UserProfile {}
