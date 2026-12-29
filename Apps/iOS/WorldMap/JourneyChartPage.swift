import IronroadCore
import SwiftUI

/// The chart, folded, at the edge of the 3D road. A touch opens it, and there is no other way to it: it is a thing the traveller
/// carries, not a second view of the world.
struct JourneyChartFolded: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Text("Chart")
                .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(RouteChartInk.ink)
                .frame(width: 58, height: 52)
                .background { Image(InkedMapArt.parchment).resizable().scaledToFill() }
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(RouteChartInk.ink, lineWidth: 1.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.vista.chart")
    }
}

/// The chart of the region the journey is in, open over the road. A walk begun here is walked on the road, so the chart folds
/// away first. Closed without one, they stand where they stood.
struct JourneyChartPage: View {
    @ObservedObject var journey: PhoneJourneyStore
    /// Nobody sets out in the middle of a fight.
    let canWalk: Bool
    let close: () -> Void

    var body: some View {
        #if DEBUG
            if let chart = RouteChartReview.chart {
                RouteChartScreen(chart: chart, isPainted: false, purse: 40, finished: finished, close: close, onWalk: { _ in close() })
            } else {
                chart
            }
        #else
            chart
        #endif
    }

    private var finished: FinishedRegionsPresentation { FinishedRegionsPresentation(archive: journey.state?.archive ?? []) }

    private var chart: some View {
        RouteChartScreen(
            chart: RouteChart(of: journey.region, at: journey.displayedLeg, state: journey.state, pile: journey.pile?.leg),
            isPainted: journey.region.id == WorldMapRegion.lowlands.id,
            purse: journey.state?.balance, finished: finished, close: close,
            onWalk: canWalk && journey.phase == .idle ? { way in
                close()
                Task { await journey.walk(way) }
            } : nil)
    }
}

extension PhoneJourneyStore {
    /// The price stood beside Walk, so it is not asked again. It is where the server has moved them on, or the way costs something
    /// else by now.
    func walk(_ way: RouteChart.Way) async {
        guard let place = way.legs.last.flatMap({ region.stop($0.to) }) else { return }
        await tap(place, taking: Set(way.legs.filter { $0.gate != nil }.map(\.id)), through: way.signs.map(\.id))
        guard case .confirming(let plan) = phase, plan.legs == way.legs.count, plan.cost == way.price else { return }
        await confirm()
    }
}

#if DEBUG
    /// `--ironroad-route-map=<name>` beside `--ironroad-journey-view` shows the chart of the region a player of that name would
    /// open, from the leg before its first fork.
    @MainActor
    enum RouteChartReview {
        static let chart: RouteChart? = {
            let argument = "--ironroad-route-map="
            // In the order of the registry: chest first, prayer last.
            let levels = [Int](repeating: 20, count: 10) + [30, 90, 90, 40, 20]
            let bySkill = Dictionary(uniqueKeysWithValues: zip(WorldRegistry.skillIDs, levels).compactMap { id, level in
                Skill(rawValue: id).map { ($0, level) }
            })
            guard let name = CommandLine.arguments.first(where: { $0.hasPrefix(argument) })?.dropFirst(argument.count),
                  let user = try? UserID(String(name)),
                  let made = try? WorldRegionOpening.region(index: 2, for: user, levels: bySkill),
                  let opened = try? OpenedRegion(document: made.document).opened(by: bySkill)
            else { return nil }
            let leg = max(0, (opened.payload.forks?.first?.fromLeg ?? 1) - 1)
            let state = JourneyStatePayload(
                balance: 40, position: leg, regionID: opened.id, spendable: 40 / opened.movePointsPerLeg, respawnLeg: 0,
                movePointsPerLeg: opened.movePointsPerLeg, region: opened.payload, furthestLeg: leg)
            return WorldMapRegion(opened: state).map { RouteChart(of: $0, at: leg, state: state) }
        }()
    }
#endif
