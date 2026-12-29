import IronroadCore
import SwiftUI

/// The map of the open world: the chart of the region the journey is in. A walk begun here is walked on the road, so the chart
/// folds away first.
struct JourneyChartPage: View {
    @ObservedObject var journey: PhoneJourneyStore
    /// Nobody sets out in the middle of a fight.
    let canWalk: Bool
    let close: () -> Void

    var body: some View {
        #if DEBUG
            if let chart = RouteChartReview.chart {
                RouteChartScreen(chart: chart, isPainted: false, purse: 40, onWalk: { _ in close() })
            } else {
                chart
            }
        #else
            chart
        #endif
    }

    private var chart: some View {
        RouteChartScreen(
            chart: RouteChart(of: journey.region, at: journey.displayedLeg, state: journey.state, pile: journey.pile?.leg),
            isPainted: journey.region.id == WorldMapRegion.lowlands.id,
            purse: journey.state?.balance,
            onWalk: canWalk && journey.phase == .idle ? { way in
                close()
                Task { await journey.walk(way) }
            } : nil)
    }
}

extension PhoneJourneyStore {
    /// The price stood beside Walk, so it is not asked again. It is where the server has moved them on, or a leg costs something
    /// else by now.
    func walk(_ way: RouteChart.Way) async {
        guard let end = way.legs.last?.to, let place = region.nodes.first(where: { $0.id == end }) else { return }
        await tap(place)
        guard case .confirming(let plan) = phase, plan.legs == way.legs.count, plan.cost == way.price else { return }
        await confirm()
    }
}

#if DEBUG
    /// `--ironroad-route-map=<seed>` beside `--ironroad-journey-view` shows the chart of a region made from that seed, five legs
    /// in, to look at forks and short cuts, which no road that the journey can walk has yet.
    @MainActor
    enum RouteChartReview {
        static let chart: RouteChart? = {
            let name = "--ironroad-route-map="
            // In the order of the registry: chest first, prayer last.
            let levels = [Int](repeating: 20, count: 10) + [30, 90, 90, 40, 20]
            guard let seed = CommandLine.arguments.first(where: { $0.hasPrefix(name) }).flatMap({ UInt64($0.dropFirst(name.count)) }),
                  let region = try? WorldGenerator.generate(seed: seed, levels: levels), let graph = RouteGraph(region) else { return nil }
            var stood: [String] = [], next = graph.places.first { $0.depth == 0 }?.id
            while let stand = next, stood.count < 6 {
                stood.append(stand)
                next = graph.legs.first { $0.from == stand && $0.gate == nil }?.to
            }
            let open = graph.legs.filter { leg in
                leg.gate.map { gate in WorldRegistry.skillIDs.firstIndex(of: gate.skill).map { levels[$0] >= gate.level } ?? false } ?? false
            }
            return RouteChart(graph: graph, trail: RouteTrail(stood: stood, camp: stood.first, open: Set(open.map(\.id))),
                              sight: graph.places.count)
        }()
    }
#endif
