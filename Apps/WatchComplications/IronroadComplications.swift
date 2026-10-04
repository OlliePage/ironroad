import AppIntents
import SwiftUI
import WidgetKit

struct IronroadComplicationEntry: TimelineEntry {
    let date: Date
    let reading: WatchComplicationReading?
}

struct IronroadComplicationProvider: TimelineProvider {
    let metric: WatchComplicationMetric

    func placeholder(in context: Context) -> IronroadComplicationEntry { sample() }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (IronroadComplicationEntry) -> Void) {
        if context.isPreview { completion(sample()) }
        else { completion(.init(date: Date(), reading: WatchComplicationStore().load()?.readings[metric])) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<IronroadComplicationEntry>) -> Void) {
        Task {
            let now = Date()
            let reader = WatchComplicationReader(load: { WatchComplicationStore().load() })
            let reading = await reader.reading(for: metric, at: now)
            var entries = [IronroadComplicationEntry(date: now, reading: reading)]
            if let reading {
                let expires = reading.updatedAt.addingTimeInterval(metric.staleInterval)
                if expires > now { entries.append(.init(date: expires, reading: reading)) }
            }
            // watchOS owns the actual schedule. Fresh app/sync facts also ask
            // WidgetCenter to reload; these entries never promise live polling.
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(1_800))))
        }
    }

    private func sample() -> IronroadComplicationEntry {
        let value: Int64 = switch metric { case .fitness: 24; case .total: 412; case .energy: 83; case .kinetics: 12 }
        return .init(date: Date(), reading: .init(value: value, progress: 0.65, updatedAt: Date()))
    }
}

@MainActor
private func configuration(for metric: WatchComplicationMetric) -> some WidgetConfiguration {
        StaticConfiguration(kind: metric.kind, provider: IronroadComplicationProvider(metric: metric)) { entry in
            IronroadComplicationContent(metric: metric, entry: entry)
        }
        .configurationDisplayName(metric.title)
        .description(metric.description)
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
}

struct IronroadFitnessComplication: Widget {
    var body: some WidgetConfiguration { configuration(for: .fitness) }
}

struct IronroadTotalComplication: Widget {
    var body: some WidgetConfiguration { configuration(for: .total) }
}

struct IronroadEnergyComplication: Widget {
    var body: some WidgetConfiguration { configuration(for: .energy) }
}

struct IronroadKineticsComplication: Widget {
    var body: some WidgetConfiguration { configuration(for: .kinetics) }
}

private struct IronroadComplicationContent: View {
    let metric: WatchComplicationMetric
    let entry: IronroadComplicationEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        WatchComplicationView(metric: metric, reading: entry.reading, date: entry.date, family: family)
    }
}

// App Intents metadata is extracted at build time, so these names must be
// literals rather than derived from `title`.
extension WatchSkillComplicationChoice: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Skill"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .totalLevel: "Total level", .lowestSkill: "Lowest skill",
        .chest: "Chest", .back: "Back", .shoulders: "Shoulders", .biceps: "Biceps", .triceps: "Triceps",
        .forearms: "Forearms", .quads: "Quads", .hamstrings: "Hamstrings", .glutes: "Glutes",
        .calves: "Calves", .core: "Core", .endurance: "Endurance", .conditioning: "Conditioning",
        .flexibility: "Flexibility", .prayer: "Prayer"
    ]
}

struct IronroadSkillComplicationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Skill"
    static let description = IntentDescription("Show one skill's level, your total level or your lowest skill.")

    // The spec rejects a complication fixed to the lowest skill, so a newly
    // added one starts on the total. A literal, for the same metadata reason.
    @Parameter(title: "Show", default: .totalLevel)
    var choice: WatchSkillComplicationChoice

    init() {}
    init(choice: WatchSkillComplicationChoice) { self.choice = choice }
}

struct IronroadSkillComplicationEntry: TimelineEntry {
    let date: Date
    let choice: WatchSkillComplicationChoice
    let reading: WatchSkillComplicationReading?
}

struct IronroadSkillComplicationProvider: AppIntentTimelineProvider {
    // watchOS has no widget configuration screen: each recommendation is one
    // entry in the face editor, so every choice must be listed.
    func recommendations() -> [AppIntentRecommendation<IronroadSkillComplicationIntent>] {
        WatchSkillComplicationChoice.allCases.map {
            AppIntentRecommendation(intent: .init(choice: $0), description: $0.title)
        }
    }

    func placeholder(in context: Context) -> IronroadSkillComplicationEntry { sample(.totalLevel) }

    func snapshot(for configuration: IronroadSkillComplicationIntent, in context: Context) async -> IronroadSkillComplicationEntry {
        if context.isPreview { return sample(configuration.choice) }
        let levels = WatchComplicationStore().load()?.skillLevels
        return .init(date: Date(), choice: configuration.choice, reading: levels?.reading(for: configuration.choice))
    }

    func timeline(for configuration: IronroadSkillComplicationIntent, in context: Context) async -> Timeline<IronroadSkillComplicationEntry> {
        let now = Date()
        let reader = WatchComplicationReader(load: { WatchComplicationStore().load() })
        let reading = await reader.skillLevels(at: now)?.reading(for: configuration.choice)
        var entries = [IronroadSkillComplicationEntry(date: now, choice: configuration.choice, reading: reading)]
        if let reading {
            let expires = reading.updatedAt.addingTimeInterval(WatchSkillComplicationChoice.staleInterval)
            if expires > now { entries.append(.init(date: expires, choice: configuration.choice, reading: reading)) }
        }
        // As for the fixed complications: watchOS owns the schedule, and the
        // app asks WidgetCenter to reload when levels change.
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(1_800)))
    }

    private func sample(_ choice: WatchSkillComplicationChoice) -> IronroadSkillComplicationEntry {
        let skill = choice.skill ?? (choice == .lowestSkill ? .calves : nil)
        return .init(date: Date(), choice: choice, reading: .init(skill: skill, value: skill == nil ? 412 : 24,
            progress: skill == nil ? nil : 0.65, updatedAt: Date()))
    }
}

struct IronroadSkillComplication: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WatchSkillComplicationChoice.kind, intent: IronroadSkillComplicationIntent.self,
                               provider: IronroadSkillComplicationProvider()) { entry in
            IronroadSkillComplicationContent(entry: entry)
        }
        .configurationDisplayName("Skills")
        .description("A chosen skill's level, your total level or your lowest skill.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

private struct IronroadSkillComplicationContent: View {
    let entry: IronroadSkillComplicationEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        WatchSkillComplicationView(choice: entry.choice, reading: entry.reading, date: entry.date, family: family)
    }
}

@main
struct IronroadComplications: WidgetBundle {
    var body: some Widget {
        IronroadFitnessComplication()
        IronroadTotalComplication()
        IronroadEnergyComplication()
        IronroadKineticsComplication()
        IronroadSkillComplication()
    }
}
