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

@main
struct IronroadComplications: WidgetBundle {
    var body: some Widget {
        IronroadFitnessComplication()
        IronroadEnergyComplication()
        IronroadKineticsComplication()
    }
}
