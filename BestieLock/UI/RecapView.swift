import SwiftUI

/// The weekly note from the table. Worked out on this phone from the week's sessions, so it needs no server.
struct RecapView: View {
    let tableId: String
    @Environment(AppModel.self) private var model
    @State private var recap: Recap?
    @State private var failed = false

    private func summary(_ r: Recap) -> String {
        if r.sessions == 0 { return "A quiet week. The lamp's still warm." }
        let top = r.rows.first.map { $0.name == model.me?.displayName ? "You" : $0.name } ?? "Someone"
        return "\(r.sessions) session\(r.sessions == 1 ? "" : "s"), \(TimeLabel.minutes(r.minutes)) between you. \(top) put in the most."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("This week").font(Theme.display).foregroundStyle(Theme.ink)
                Text("\(model.table(tableId)?.name ?? "Your table") · since \(recap?.weekStart.formatted(.dateTime.weekday(.wide).day().month()) ?? "Monday")")
                    .foregroundStyle(Theme.inkSoft)
                if let r = recap {
                    GoalCard(text: summary(r), seed: "recap" + tableId)
                    ForEach(r.rows) { row in
                        HStack(alignment: .top) {
                            Initials(name: row.name)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.name).font(Theme.headline).foregroundStyle(Theme.ink)
                                Text("\(row.sessions) session\(row.sessions == 1 ? "" : "s") · \(TimeLabel.minutes(row.minutes))").font(.footnote).foregroundStyle(Theme.inkSoft)
                                Text(row.sessions == 0 ? "" : "finished \(row.finished), part way \(row.partly)").font(Theme.hand(22)).foregroundStyle(Theme.ink)
                            }
                            Spacer()
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Text("Minutes are what each session planned. Outcomes are what people said about themselves.").font(.footnote).foregroundStyle(Theme.inkSoft)
                } else if failed {
                    Text("Couldn't load the week. Check your connection.").foregroundStyle(Theme.inkSoft)
                    Button("Try again") { Task { await load() } }.buttonStyle(QuietButtonStyle())
                } else {
                    ProgressView()
                }
            }
            .padding(Theme.Space.xl)
        }
        .background(PaperBackground(lamp: 0.4))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        failed = false
        do { recap = try await model.backend.recap(tableId: tableId) } catch { failed = true }
    }
}
