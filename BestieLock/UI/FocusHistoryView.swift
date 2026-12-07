import SwiftUI

struct FocusHistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showPostcard = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    let week = FocusWeekSummary.make(history: model.history, at: model.now)
                    SectionLabel("Your week, little by little")
                    Text("\(week.finished) goals finished · \(week.partly) partway there").font(Theme.headline).foregroundStyle(Theme.ink)
                    Text("You made room for \(TimeLabel.minutes(week.minutes)) across \(week.sessions) sessions this week. Every honest check-out counts as showing up.")
                        .font(.subheadline).foregroundStyle(Theme.inkSoft)
                    Button { showPostcard = true } label: { Label("Make a weekly postcard", systemImage: "square.and.arrow.up") }
                        .buttonStyle(QuietButtonStyle())
                    PencilLine(seed: "personalweek").stroke(Theme.rule, lineWidth: 1).frame(height: 5)
                    Text("Real work, little by little.").font(Theme.hand(30, relativeTo: .title)).foregroundStyle(Theme.ink)
                    Text("\(model.journal.state.completedGoals) goals finished · \(model.history.reduce(0) { $0 + $1.minutes }) minutes focused")
                        .font(Theme.headline).foregroundStyle(Theme.ink)
                    Text("Finished goals bring new pieces for your nook. Keep what you earn and arrange it your way.")
                        .font(.footnote).foregroundStyle(Theme.inkSoft)
                    if model.history.isEmpty {
                        Text("Your first page is waiting. Pick something small to finish.").foregroundStyle(Theme.inkSoft)
                    }
                    ForEach(model.history) { record in
                        VStack(alignment: .leading, spacing: Theme.Space.s) {
                            Text(record.session.goal).font(Theme.hand(26, relativeTo: .title2)).foregroundStyle(Theme.ink)
                            Text("\(record.outcome.label.capitalized) · \(TimeLabel.minutes(record.minutes))").font(.subheadline).foregroundStyle(Theme.ink)
                            Text(record.completedAt, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(Theme.inkSoft)
                            Text(record.session.isSolo ? (record.session.activity?.rawValue ?? "Solo focus") : record.session.tableName).font(.caption).foregroundStyle(Theme.inkSoft)
                            if !record.note.isEmpty { Text(record.note).font(.subheadline).foregroundStyle(Theme.inkSoft) }
                            if record.pendingUpload {
                                Text((record.uploadAttempts ?? 0) >= 3 ? "Saved here · sharing paused. Retry from Home when connected." : "Saved here · waiting to share with your table")
                                    .font(.caption).foregroundStyle(Theme.inkSoft)
                            }
                            PencilLine(seed: record.id).stroke(Theme.rule, lineWidth: 1).frame(height: 5)
                        }.accessibilityElement(children: .combine)
                    }
                }.padding(Theme.Space.xl)
            }
            .background(PaperBackground(lamp: 0.2))
            .navigationTitle("Your focus history").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $showPostcard) {
                let week = FocusWeekSummary.make(history: model.history, at: model.now)
                NookPostcardView(style: model.journal.state.nookStyle, personalWeek: PostcardWeek(finished: week.finished, minutes: week.minutes))
            }
        }
    }
}
