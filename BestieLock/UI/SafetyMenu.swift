import SwiftUI

/// Report and Block for one person (or one of their messages or goals). Used on members, notes and friends.
struct SafetyMenu<Label: View>: View {
    @Environment(AppModel.self) private var model
    let userId: String
    let name: String
    var kind: ReportKind = .member
    var groupId: String? = nil
    var excerpt: String? = nil
    @ViewBuilder var label: () -> Label
    @State private var reporting = false
    @State private var blocking = false

    private static var reasons: [String] { ["Harassment or bullying", "Spam", "Inappropriate", "Pretending to be someone", "Something else"] }

    var body: some View {
        Menu {
            Button(kind == .member ? "Report \(name)…" : "Report this \(kind == .goal ? "goal" : "message")…") { reporting = true }
            Button("Block \(name)…", role: .destructive) { blocking = true }
        } label: { label() }
        .confirmationDialog("Why are you reporting this?", isPresented: $reporting, titleVisibility: .visible) {
            ForEach(Self.reasons, id: \.self) { r in
                Button(r) { model.report(userId, reason: r, kind: kind, groupId: groupId, excerpt: excerpt) }
            }
        } message: { Text("We'll look at it. \(name) won't be told it was you.") }
        .confirmationDialog("Block \(name)?", isPresented: $blocking, titleVisibility: .visible) {
            Button("Block", role: .destructive) { model.block(userId) }
        } message: { Text("You'll stop seeing their name, goals and messages, and they can't message you or ask to be friends. If you share a table they can still see the table, so you may want to leave it.") }
    }
}
