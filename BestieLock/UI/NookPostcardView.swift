import SwiftUI

/// An original drawing rendered from an explicit public snapshot, never from a screen capture.
struct NookPostcardArt: View {
    let postcard: NookPostcard
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("SameTable").font(.system(size: 30, weight: .bold, design: .serif))
            Text("A little room for what matters.").font(.custom("Caveat", size: 25))
            NookScene(level: 0, seats: [NookSeatInfo(id: "postcard-nib", name: "Nib", mood: .happy, cover: 0, present: true)],
                      label: "An illustrated study nook with Nib", style: postcard.style, staticArtwork: true)
                .frame(height: 275)
            if let week = postcard.week {
                Text("This week, little by little.").font(.system(size: 19, weight: .semibold, design: .serif))
                Text("\(week.finished) goals finished · \(TimeLabel.minutes(week.minutes)) made for what matters")
                    .font(.system(size: 16)).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Built little by little.").font(.custom("Caveat", size: 28))
            }
            PencilLine(seed: "postcard").stroke(Theme.rule, lineWidth: 1).frame(height: 4)
            Text("Lock in together. At your own pace.").font(.system(size: 14, weight: .medium, design: .serif))
        }
        .padding(24).frame(width: 360, alignment: .leading)
        .foregroundStyle(Theme.ink).background(Theme.paper)
        .environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .large)
    }
}

struct NookPostcardView: View {
    let style: NookStyle
    var personalWeek: PostcardWeek?
    @Environment(\.dismiss) private var dismiss
    @State private var includePersonalProgress = false
    @State private var preview: Image?
    @State private var failed = false
    private var snapshot: NookPostcard { .make(style: style, personalWeek: personalWeek, includePersonalProgress: includePersonalProgress) }
    private var previewDescription: String {
        let pieces = NookReward.allCases.filter { style.rewards.contains($0) }.map(\.label).joined(separator: ", ")
        let room = "SameTable postcard. \(style.theme.label). \(pieces). "
        if let week = snapshot.week { return room + "Your own week: \(week.finished) goals finished, \(TimeLabel.minutes(week.minutes)) focused." }
        return room + "Room art only. No activity totals."
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Text("A postcard from your nook").font(Theme.display).foregroundStyle(Theme.ink)
                    Text("Just Nib, your room and a little SameTable signature. Goals, names, notes, table codes and friends' activity never leave with this postcard.")
                        .font(.subheadline).foregroundStyle(Theme.inkSoft)
                    if personalWeek != nil {
                        Toggle("Include my own week in numbers", isOn: $includePersonalProgress)
                        Text("Off by default. Only your finished goals and focus minutes from this phone; no group totals.")
                            .font(.footnote).foregroundStyle(Theme.inkSoft)
                    }
                    if let preview {
                        preview.resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel(previewDescription)
                        ShareLink(item: preview, preview: SharePreview("A little room for what matters", image: preview)) {
                            Label("Share this postcard", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }.buttonStyle(AmberButtonStyle())
                    } else if failed {
                        Text("Couldn't prepare the postcard. Your room and saved work are safe.").foregroundStyle(Theme.inkSoft)
                        Button("Try again") { render() }.buttonStyle(QuietButtonStyle())
                    } else { ProgressView("Preparing your postcard") }
                    Text("You choose the destination in the share sheet. Nothing is posted automatically. A preview of an unsaved room look doesn't change the shared room.")
                        .font(.footnote).foregroundStyle(Theme.inkSoft)
                }.padding(Theme.Space.xl)
            }.background(PaperBackground()).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
                .task(id: snapshot) { render() }
        }
    }
    @MainActor private func render() {
        preview = nil; failed = false
        let renderer = ImageRenderer(content: NookPostcardArt(postcard: snapshot))
        renderer.scale = 3
        if let image = renderer.uiImage { preview = Image(uiImage: image) }
        else { failed = true }
    }
}
