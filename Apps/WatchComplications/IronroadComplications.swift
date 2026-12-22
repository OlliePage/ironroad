import AppIntents
import Foundation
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
        let value: Int64 = switch metric { case .fitness: 24; case .energy: 83; case .kinetics: 12 }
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
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Stat"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .totalLevel: "Total level", .lowestSkill: "Lowest skill",
        .power: "Power", .energy: "Energy", .kinetics: "Kinetics", .hitpoints: "Hitpoints",
        .chest: "Chest", .back: "Back", .shoulders: "Shoulders", .biceps: "Biceps", .triceps: "Triceps",
        .forearms: "Forearms", .quads: "Quads", .hamstrings: "Hamstrings", .glutes: "Glutes",
        .calves: "Calves", .core: "Core", .endurance: "Endurance", .conditioning: "Conditioning",
        .flexibility: "Flexibility", .prayer: "Prayer"
    ]
}

struct IronroadSkillComplicationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Stat"
    static let description = IntentDescription("Choose Power, Hitpoints, Energy, Kinetics, Total level or a skill.")

    // Unchanged on purpose. The spec rejects a complication fixed to the lowest
    // skill, Power already has one of its own, and a slot placed before the
    // other stats arrived must keep showing what it showed. A literal, for the
    // same metadata reason.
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
    // From watchOS 26 an empty list turns on the face editor's own picker;
    // earlier versions need one preset per choice.
    func recommendations() -> [AppIntentRecommendation<IronroadSkillComplicationIntent>] {
        WatchSkillComplicationChoice.galleryRecommendationChoices(
            watchOSMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion).map {
            AppIntentRecommendation(intent: .init(choice: $0), description: $0.title)
        }
    }

    func placeholder(in context: Context) -> IronroadSkillComplicationEntry { sample(.totalLevel) }

    func snapshot(for configuration: IronroadSkillComplicationIntent, in context: Context) async -> IronroadSkillComplicationEntry {
        if context.isPreview { return sample(configuration.choice) }
        let reading = WatchComplicationStore().load()?.storedStatReading(for: configuration.choice)
        return .init(date: Date(), choice: configuration.choice, reading: reading)
    }

    func timeline(for configuration: IronroadSkillComplicationIntent, in context: Context) async -> Timeline<IronroadSkillComplicationEntry> {
        let now = Date()
        let reader = WatchComplicationReader(load: { WatchComplicationStore().load() })
        let reading = await reader.statReading(for: configuration.choice, at: now)
        var entries = [IronroadSkillComplicationEntry(date: now, choice: configuration.choice, reading: reading)]
        if let reading {
            let expires = reading.updatedAt.addingTimeInterval(configuration.choice.freshnessInterval)
            if expires > now { entries.append(.init(date: expires, choice: configuration.choice, reading: reading)) }
        }
        // As for the fixed complications: watchOS owns the schedule, and the
        // app asks WidgetCenter to reload when levels change.
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(1_800)))
    }

    private func sample(_ choice: WatchSkillComplicationChoice) -> IronroadSkillComplicationEntry {
        let skill = choice.skill ?? (choice == .lowestSkill ? .calves : nil)
        let value: Int64 = switch choice {
        case .power: 24
        case .energy: 83
        case .kinetics: 12
        case .hitpoints: 80
        case .totalLevel: 412
        default: 24
        }
        return .init(date: Date(), choice: choice, reading: .init(skill: skill, value: value,
            progress: choice == .totalLevel ? nil : 0.65, updatedAt: Date(), staleInterval: choice.freshnessInterval))
    }
}

struct IronroadSkillComplication: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WatchSkillComplicationChoice.kind, intent: IronroadSkillComplicationIntent.self,
                               provider: IronroadSkillComplicationProvider()) { entry in
            IronroadSkillComplicationContent(entry: entry)
        }
        .configurationDisplayName("Stats")
        .description("Power, Hitpoints, Energy, Kinetics, Total level or any skill.")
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
        IronroadEnergyComplication()
        IronroadKineticsComplication()
        IronroadSkillComplication()
    }
}
