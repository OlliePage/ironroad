import SwiftUI
import WidgetKit

struct SkillsWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: SkillsWidgetSnapshot?
}

struct SkillsWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> SkillsWidgetEntry { .init(date: Date(), snapshot: nil) }

    func getSnapshot(in context: Context, completion: @escaping (SkillsWidgetEntry) -> Void) {
        let now = Date()
        completion(.init(date: now, snapshot: context.isPreview ? nil : SkillsWidgetStore.shared()?.load(at: now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SkillsWidgetEntry>) -> Void) {
        let now = Date()
        let snapshot = SkillsWidgetStore.shared()?.load(at: now)
        var dates = [now]
        if let savedAt = snapshot?.updatedAt {
            let expires = savedAt.addingTimeInterval(SkillsWidgetContract.staleInterval)
            if expires > now { dates.append(expires) }
        }
        let entries = Set(dates).sorted().map { SkillsWidgetEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(900))))
    }
}

struct SkillsWidgetEntryView: View {
    let entry: SkillsWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        SkillsWidgetView(snapshot: entry.snapshot, date: entry.date, isLarge: family == .systemLarge)
            // The widget runs outside the app, so the app root's text cap does
            // not reach it. Pinned to exactly large, neither growing nor
            // shrinking, so the fixed layouts look as they were drawn.
            .dynamicTypeSize(.large)
            .containerBackground(IronroadStyle.background, for: .widget)
            .widgetURL(SkillsWidgetContract.url)
    }
}

@main
struct IronroadSkillsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SkillsWidgetContract.kind, provider: SkillsWidgetProvider()) { entry in
            SkillsWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Character & skills")
        .description("Your character and skills, or Power level and Total level with your five lowest skills.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
