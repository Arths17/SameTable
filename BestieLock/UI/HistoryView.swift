import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model

    private struct Entry: Identifiable { let id: String; let date: Date; let text: String }

    private var entries: [Entry] {
        guard let me = model.me else { return [] }
        let blocks = model.snapshot.blocks.map { b -> Entry in
            let mine = b.fromId == me.id
            let other = model.name(of: mine ? b.toId : b.fromId)
            let what = mine ? "You locked \(other)" : "\(other) locked you"
            var tail = b.duration.label
            if b.status == .ended, let r = b.endReason { tail += ", \(r.label)" }
            else if b.status == .active, b.isRunning(at: model.now) { tail += ", still on" }
            return Entry(id: b.id, date: b.startedAt, text: "\(what) · \(tail)")
        }
        let acts = model.snapshot.activity.filter { $0.toId == me.id }.map { a -> Entry in
            let who = model.name(of: a.actorId)
            let t: String
            switch a.kind {
            case .emergencyUnblock: t = "\(who) used an emergency unblock"
            case .blockingTurnedOff: t = "\(who) turned blocking off"
            case .blockingTurnedOn: t = "\(who) turned blocking back on"
            case .screenTimeRevoked: t = "\(who)'s Screen Time access looks off"
            case .withdrew: t = "\(who) took back permission"
            }
            return Entry(id: a.id, date: a.at, text: t)
        }
        return (blocks + acts).sorted { $0.date > $1.date }
    }

    var body: some View {
        List {
            if entries.isEmpty {
                Text("Nothing yet. Go lock someone.").foregroundStyle(Theme.slate)
            }
            ForEach(entries) { e in
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.text).foregroundStyle(Theme.ink)
                    Text(e.date, format: .dateTime.weekday().hour().minute()).font(.footnote).foregroundStyle(Theme.slate)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle("History")
    }
}
