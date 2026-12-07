import SwiftUI

/// Shared language for the personal nook, group nook and wardrobe. No countdowns or lost progress.
struct NookJourneyView: View {
    let contributions: Int
    let unlocked: Set<NookReward>
    var shared = false
    private var journey: NookJourney { NookJourney(contributions: contributions, unlocked: unlocked) }
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let next = journey.next.first {
                Label("Next for your \(shared ? "table" : "nook"): \(next.label.lowercased())", systemImage: "leaf")
                    .font(Theme.headline).foregroundStyle(Theme.ink)
                Text(next.story).font(.subheadline).foregroundStyle(Theme.inkSoft)
                Text("\(journey.remaining) more \(shared ? "kept-promise contributions" : "finished goals"). No deadline. Every piece stays.")
                    .font(.footnote).foregroundStyle(Theme.inkSoft)
                if journey.next.count > 1 {
                    Text("Also on the way: " + journey.next.dropFirst().map(\.label).joined(separator: ", ") + ".")
                        .font(.footnote).foregroundStyle(Theme.inkSoft)
                }
            } else {
                Label("A nook full of little accomplishments", systemImage: "books.vertical")
                    .font(Theme.headline).foregroundStyle(Theme.ink)
                Text("Everything on this shelf is yours. Make room for the work you want to remember.")
                    .font(.subheadline).foregroundStyle(Theme.inkSoft)
            }
        }.accessibilityElement(children: .combine)
    }
}

struct FocusReflectionView: View {
    let reflection: FocusReflection
    var arrange: () -> Void
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Theme.Space.m) { nib; heading }
                VStack(alignment: .leading, spacing: Theme.Space.s) { nib; heading }
            }
            Text(reflection.message).font(.subheadline).foregroundStyle(Theme.inkSoft)
            if !reflection.arrivals.isEmpty {
                SectionLabel("New on your shelf")
                ForEach(NookReward.allCases.filter { reflection.arrivals.contains($0) }, id: \.self) { reward in
                    Label(reward.label, systemImage: "sparkle").font(Theme.headline).foregroundStyle(Theme.ink)
                }
                Button("Find a place for it") { arrange() }.buttonStyle(OutlineButtonStyle())
            }
            Button("Keep going") {
                do { try model.journal.update { $0.reflection = nil } }
                catch { model.errorText = "Couldn't put this page away. Your work is still saved." }
            }.buttonStyle(QuietButtonStyle()).accessibilityLabel("Dismiss saved session reflection")
            PencilLine(seed: "reflection").stroke(Theme.rule, lineWidth: 1).frame(height: 5)
        }
        .accessibilityElement(children: .contain)
        .onAppear {
            UIAccessibility.post(notification: .announcement, argument: reflection.title + (reflection.arrivals.isEmpty ? "" : " New pieces have arrived in your nook."))
        }
    }
    private var nib: some View { NibView(mood: reflection.outcome == .done ? .happy : .idle, size: 54) }
    private var heading: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(reflection.title).font(Theme.title).foregroundStyle(Theme.ink)
            Text("Saved on this phone · \(TimeLabel.minutes(reflection.minutes)) made for yourself")
                .font(.footnote).foregroundStyle(Theme.inkSoft)
        }
    }
}
