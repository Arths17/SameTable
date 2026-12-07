import SwiftUI
import WidgetKit
import ActivityKit

@main
struct SameTableWidgetBundle: WidgetBundle {
    var body: some Widget { SameTableFocusWidget(); SameTableFocusActivity() }
}

struct FocusEntry: TimelineEntry { let date: Date; var state: FocusSurfaceState }
struct FocusTimeline: TimelineProvider {
    func placeholder(in context: Context) -> FocusEntry { FocusEntry(date: .now, state: .privateDefault) }
    func getSnapshot(in context: Context, completion: @escaping (FocusEntry) -> Void) { completion(FocusEntry(date: .now, state: context.isPreview ? .privateDefault : FocusSurfaceStore.read())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FocusEntry>) -> Void) {
        let state = FocusSurfaceStore.read()
        var entries = [FocusEntry(date: .now, state: state)]
        if let end = state.end { entries.append(FocusEntry(date: end, state: .privateDefault)) }
        completion(Timeline(entries: entries, policy: .after(Date.now.addingTimeInterval(900))))
    }
}
struct SameTableFocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FocusSurfaceStore.widgetKind, provider: FocusTimeline()) { entry in
            FocusWidgetView(entry: entry).containerBackground(for: .widget) { Theme.paper }
        }
        .configurationDisplayName("A seat for what matters")
        .description("Open your nook or see your own optional focus countdown. Never shows goals or friends.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
struct FocusWidgetView: View {
    let entry: FocusEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        Group {
            if family == .accessoryInline {
                Label("SameTable · make a little room", systemImage: "book.closed")
            } else if family == .accessoryCircular {
                if let start = entry.state.start, let end = entry.state.end, end > entry.date {
                    Text(timerInterval: start...end, countsDown: true).font(.caption.monospacedDigit()).privacySensitive()
                } else { Image(systemName: "book.closed").accessibilityLabel("Open your SameTable nook") }
            } else {
                HStack(spacing: 10) {
                    if family == .systemSmall || family == .systemMedium { NibView(size: family == .systemMedium ? 68 : 46, staticArtwork: true) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("SameTable").font(.system(.headline, design: .serif))
                        if let start = entry.state.start, let end = entry.state.end, end > entry.date {
                            Text(timerInterval: start...end, countsDown: true).font(.title3.monospacedDigit()).privacySensitive()
                            Text("A little time for what matters.").font(.caption)
                        } else { Text("Your nook is waiting.").font(.caption) }
                        if family == .systemMedium { Link("Choose one thing", destination: URL(string: "sametable://focus?minutes=25")!).font(.caption.weight(.semibold)) }
                    }
                }.foregroundStyle(Theme.ink)
            }
        }.widgetURL(URL(string: "sametable://resume")!)
    }
}
struct SameTableFocusActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            HStack {
                NibView(mood: .focused, size: 44, pencil: true, staticArtwork: true)
                VStack(alignment: .leading) {
                    Text(context.isStale ? "Ready to reflect" : "A little room to focus").font(.system(.headline, design: .serif))
                    Text(timerInterval: context.state.start...context.state.end, countsDown: true).monospacedDigit().privacySensitive()
                }
                Spacer()
            }.padding().activityBackgroundTint(Theme.paper).activitySystemActionForegroundColor(.brown)
                .widgetURL(URL(string: "sametable://resume")!)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "book.closed") }
                DynamicIslandExpandedRegion(.trailing) { Text(timerInterval: context.state.start...context.state.end, countsDown: true).monospacedDigit().privacySensitive() }
                DynamicIslandExpandedRegion(.bottom) { Text(context.isStale ? "Reflect when you're ready." : "One thing at a time.") }
            } compactLeading: { Image(systemName: "book.closed") }
            compactTrailing: { Text(timerInterval: context.state.start...context.state.end, countsDown: true).monospacedDigit().frame(maxWidth: 48).privacySensitive() }
            minimal: { Image(systemName: "book.closed") }
            .widgetURL(URL(string: "sametable://resume")!)
        }
    }
}
