import SwiftUI

struct NookStudioView: View {
    let groupID: String?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var style = NookStyle()
    @State private var showPostcard = false
    private var unlocked: Set<NookReward> { model.unlockedNookRewards(group: groupID) }
    private var contributions: Int {
        guard let groupID else { return model.journal.state.completedGoals }
        let progress = model.cooperation(groupID).nook
        return max(progress?.keptPromises ?? 0, progress?.legacyDays ?? 0)
    }
    private var title: String { groupID.flatMap { model.table($0)?.name } ?? "Your nook" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Text(title).font(Theme.display).foregroundStyle(Theme.ink)
                    NookScene(level: 0, seats: [NookSeatInfo(id: "preview", name: "Nib", mood: .idle, cover: 0, present: true)],
                              compact: true, label: "Room preview. \(style.theme.label). \(style.decorations.count) decorations. Nib wearing \(style.accessory.rawValue).", style: style)
                    Text(groupID == nil ? "A little place of your own. Furniture arrives as you finish goals, and every earned piece stays." : "A place you've kept together. Each person keeping a promise earns one contribution per period. Earlier study milestones are honored too. No lost progress, no rankings.")
                        .font(Theme.hand(25, relativeTo: .title2)).foregroundStyle(Theme.ink)
                    NookJourneyView(contributions: contributions, unlocked: unlocked, shared: groupID != nil)
                    SectionLabel("The room")
                    Picker("Room theme", selection: $style.theme) {
                        ForEach(NookRoomTheme.allCases.filter { $0 == .library || unlocked.contains(NookReward(rawValue: $0.rawValue) ?? .garden) }, id: \.self) {
                            Text($0.label).tag($0)
                        }
                    }.tint(Theme.ink)
                    ForEach(NookDecoration.allCases, id: \.self) { decoration in
                        let reward = NookReward(rawValue: decoration.rawValue) ?? .rug
                        Toggle(isOn: Binding(get: { style.decorations.contains(decoration) }, set: { on in
                            if on { style.decorations.insert(decoration) } else { style.decorations.remove(decoration) }
                        })) {
                            Text(reward.label).foregroundStyle(Theme.ink)
                            if !unlocked.contains(reward) { Text("Arrives after \(reward.threshold) \(groupID == nil ? "finished goals" : "kept promises")").font(.caption).foregroundStyle(Theme.inkSoft) }
                        }.disabled(!unlocked.contains(reward))
                    }
                    Picker("Nib's accessory", selection: $style.accessory) {
                        Text("Just Nib").tag(NibAccessory.none)
                        ForEach(NibAccessory.allCases.filter { $0 != .none && unlocked.contains(NookReward(rawValue: $0.rawValue) ?? .scarf) }, id: \.self) {
                            Text(NookReward(rawValue: $0.rawValue)?.label ?? $0.rawValue).tag($0)
                        }
                    }.tint(Theme.ink)
                    Button(groupID == nil ? "Keep this look" : "Save the table's look") {
                        if model.saveNookStyle(style, group: groupID) { dismiss() }
                    }.buttonStyle(AmberButtonStyle())
                    if let groupID {
                        let kept = model.cooperation(groupID).nook?.keptPromises ?? 0
                        Text("\(kept) kept-promise contributions. Anyone at this private table can arrange the room. The latest accepted layout is shared; earned pieces never disappear. Offline layouts are saved here until accepted.")
                            .font(.footnote).foregroundStyle(Theme.inkSoft)
                    }
                    Button { showPostcard = true } label: { Label("Make a room postcard", systemImage: "square.and.arrow.up") }
                        .buttonStyle(QuietButtonStyle())
                    SectionLabel("Your keepsakes")
                    ForEach(NookReward.allCases, id: \.self) { reward in
                        VStack(alignment: .leading, spacing: Theme.Space.xs) {
                            Label(reward.label, systemImage: unlocked.contains(reward) ? "checkmark.circle" : "lock")
                                .font(Theme.headline).foregroundStyle(Theme.ink)
                            Text(reward.story).font(.subheadline).foregroundStyle(Theme.inkSoft)
                            if !unlocked.contains(reward) {
                                Text("\(reward.threshold) \(groupID == nil ? "finished goals" : "kept-promise contributions")").font(.caption).foregroundStyle(Theme.inkSoft)
                            }
                        }.accessibilityElement(children: .combine)
                    }
                }.padding(Theme.Space.xl)
            }
            .background(PaperBackground(lamp: 0.3))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .onAppear {
                if let groupID, let table = model.table(groupID) { style = model.nookStyle(for: table) }
                else { style = model.journal.state.nookStyle }
            }
            .sheet(isPresented: $showPostcard) {
                let week = FocusWeekSummary.make(history: model.history, at: model.now)
                NookPostcardView(style: style, personalWeek: groupID == nil ? PostcardWeek(finished: week.finished, minutes: week.minutes) : nil)
            }
            .withErrorBanner()
        }
    }
}
