import IronroadCore
import SwiftUI

/// The chart of the region somebody is in, opened from the road: the places they can see, the ways between them, and what each way
/// costs. A touch on a place or a gate says what it is, and a place ahead can be walked to from here.
struct RouteChartScreen: View {
    let chart: RouteChart
    /// The Lowlands have a chart painted by hand. Every other region is on bare paper until there is one for its country.
    let isPainted: Bool
    /// The Move Points in hand, nil while nobody has said.
    let purse: Int?
    /// On the back of the chart.
    let finished: FinishedRegionsPresentation
    let close: () -> Void
    /// Nil while a walk or a fight is under way.
    let onWalk: ((RouteChart.Way) -> Void)?

    @State private var page: RouteChartPage?
    @State private var window: RouteChartWindow?
    @State private var showsFinished = false
    /// A place's id or a short cut's.
    @State private var asked: String?
    @State private var road = 0
    @State private var dragged: RouteChartWindow?
    @State private var pinched: Double?

    private var gate: RouteGraph.Leg? { chart.legs.first { $0.gate != nil && $0.id == asked } }
    /// At a fork, with nothing asked, the ways out of it are what there is to ask about.
    private var offers: [(offer: RouteChartOffer, by: String?)] {
        if gate != nil { return [] }
        return RouteChartOffer.all(to: chart.places.first { $0.id == asked }?.id, on: chart, purse: purse)
    }
    private var chosen: RouteChartOffer? { offers.isEmpty ? nil : offers[min(road, offers.count - 1)].offer }
    private var place: RouteGraph.Place? {
        gate == nil ? chart.places.first { $0.id == asked ?? chosen?.way.stops.last } ?? chart.here : nil
    }

    var body: some View {
        let (offers, chosen) = (offers, chosen)
        VStack(spacing: 8) {
            GeometryReader { proxy in paper(proxy.size, asked: chosen?.way) }
            strip(chosen)
            if let warning = chosen?.warning { stakes(warning, odds: offers.count > 1 ? [] : chosen?.odds ?? []) }
            if offers.count > 1 { choices(offers) }
            Button(action: close) {
                Text("Back to the road")
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.figure)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.route-map.close")
        }
        .padding(8)
        .background(IronroadStyle.background)
        .containerIdentifier("phone.route-map.screen")
        .onChange(of: chart.here?.id) { _, _ in
            ask(nil)
            if let spot = chart.here.flatMap({ page?.spots[$0.id] }) { window = window?.centred(on: spot) }
        }
    }

    // MARK: The page

    /// What the page has to be laid out again for.
    private struct Need: Equatable {
        let graph: RouteGraph
        let isPlaced: Bool
        let size: CGSize
    }

    private func paper(_ size: CGSize, asked way: RouteChart.Way?) -> some View {
        ZStack {
            RouteChartInk.sheet
            if let page, let window, chart.here != nil {
                RouteChartPicture(page: page, isPainted: isPainted, chart: chart, window: window, asked: way, gate: gate?.id)
                marks(page, window)
            } else {
                Text("Position unavailable").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(RouteChartInk.ink)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { touch in
            guard let page, let window else { return }
            let shown = page.spots.merging(page.locks) { $1 }.filter { spot in
                chart.places.contains { $0.id == spot.key } || chart.legs.contains { $0.id == spot.key }
            }
            if let found = window.place(at: MapPoint(x: touch.location.x, y: touch.location.y), of: shown) { ask(found) }
        })
        .simultaneousGesture(DragGesture(minimumDistance: 6)
            .onChanged { drag in
                let start = dragged ?? window
                if dragged == nil { dragged = start }
                window = start?.moved(across: drag.translation.width, down: drag.translation.height)
            }
            .onEnded { _ in dragged = nil })
        .simultaneousGesture(MagnifyGesture()
            .onChanged { pinch in
                let start = pinched ?? window?.zoom ?? 1
                if pinched == nil { pinched = start }
                window = window?.zoomed(to: start * pinch.magnification)
                // A finger that stays down goes on from the new size.
                dragged = nil
            }
            .onEnded { _ in pinched = nil })
        .overlay(alignment: .bottomTrailing) { controls.padding(8) }
        .overlay { if showsFinished, !finished.rows.isEmpty { FinishedRegionsView(page: finished) } }
        .overlay(alignment: .topTrailing) {
            if !finished.rows.isEmpty {
                FinishedRegionsTab(title: showsFinished ? FinishedRegionsPresentation.close : FinishedRegionsPresentation.open) {
                    showsFinished.toggle()
                }
                .padding(8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(IronroadStyle.muted.opacity(0.7)))
        .overlay(alignment: .topLeading) {
            // How close it is has no words of its own; UI tests read it from this marker.
            Color.clear.frame(width: 1, height: 1)
                .accessibilityIdentifier("phone.route-map.zoom-\(Int(((window?.zoom ?? 1) * 100).rounded()))")
        }
        .containerIdentifier("phone.route-map.chart")
        .onChange(of: Need(graph: chart.graph, isPlaced: chart.here != nil, size: size), initial: true) { _, need in lay(need.size) }
    }

    private func lay(_ size: CGSize) {
        guard size.width > 1, let here = chart.here else { return }
        let new = isPainted ? RouteChartPage.painted(chart.graph) : .laid(chart.graph)
        if let window, new == page { return self.window = window.resized(width: size.width, height: size.height) }
        page = new
        let opening = RouteChartWindow.opening(width: size.width, height: size.height, pageHeight: new.height, on: new.spots[here.id])
        // The painted chart is seen whole first, as a picture.
        window = isPainted ? opening.zoomed(to: 1) : opening
    }

    private func marks(_ page: RouteChartPage, _ window: RouteChartWindow) -> some View {
        // Never so large that two of them touch.
        let side = min(30, 0.9 * page.closest * window.unit)
        return ForEach(chart.places) { place in
            if let spot = page.spots[place.id].map(window.spot) {
                let isHere = place.id == chart.here?.id
                RouteChartMark(place: place, mark: chart.mark(of: place), isHere: isHere, isAsked: place.id == self.place?.id && !isHere,
                               isCamp: place.id == chart.trail.camp, hasPile: place.id == chart.trail.pile,
                               lost: chart.trail.scores[place.id]?.lost ?? 0, side: side)
                    .opacity(chart.isClosed(place) ? 0.5 : 1)
                    .containerIdentifier("phone.route-map.node.\(place.id)")
                    .position(x: spot.x, y: spot.y)
                    .zIndex(isHere ? 1 : 0)
            }
        }
    }

    private func ask(_ id: String?) { (asked, road) = (id, 0) }

    // MARK: Under it

    private func strip(_ offer: RouteChartOffer?) -> some View {
        HStack(spacing: 10) {
            if let place {
                RouteChartMark(place: place, mark: chart.mark(of: place), isHere: place.id == chart.here?.id, side: 32)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(gate?.gate?.verb ?? place?.name ?? chart.graph.name)
                    .font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.figure)
                Text(gate.flatMap { leg in leg.gate.map { chart.detail(of: $0, price: leg.price) } }
                    ?? place.map(chart.detail(of:)) ?? "Position unavailable")
                    .font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.cream)
                if let score = place.flatMap(chart.score(at:)) {
                    Text(score).font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.lagging)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("phone.route-map.score")
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            if let offer, let onWalk {
                Button { onWalk(offer.way) } label: {
                    VStack(spacing: 1) {
                        Text(JourneyWalkCopy.walk).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                        if let price = offer.price {
                            IronroadStyle.numberText(price, size: 13).foregroundStyle(IronroadStyle.cream)
                        }
                        if let shortfall = offer.shortfall {
                            IronroadStyle.numberText(shortfall, size: 13).foregroundStyle(IronroadStyle.lagging)
                        }
                    }
                    .fixedSize()
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .frame(minWidth: 88, minHeight: 44)
                    .stoneSurface(IronroadStyle.phoneSelectedTile, border: IronroadStyle.phoneBronze, cornerRadius: 5, seed: 9_117)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.route-map.walk")
            }
        }
        .frame(minHeight: 44)
        .containerIdentifier("phone.route-map.location")
    }

    /// Before a fork is decided: that it is for good, and the odds where there is no choice of ways below to write them on.
    private func stakes(_ warning: String, odds: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(odds.indices, id: \.self) { IronroadStyle.numberText(odds[$0], size: 14).foregroundStyle(IronroadStyle.cream) }
            Text(warning).font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.lagging)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("phone.route-map.stakes")
    }

    /// Where the road forks, or a short cut is open, there is more than one way to a place, at more than one price.
    private func choices(_ offers: [(offer: RouteChartOffer, by: String?)]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 6), count: offers.count == 3 ? 3 : 2), spacing: 6) {
            ForEach(offers.indices, id: \.self) { index in
                let isChosen = index == min(road, offers.count - 1)
                Button { road = index } label: {
                    VStack(spacing: 1) {
                        Text(offers[index].by ?? "").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                        if let price = offers[index].offer.price {
                            IronroadStyle.numberText(price, size: 13).foregroundStyle(IronroadStyle.muted)
                        }
                        ForEach(offers[index].offer.odds.indices, id: \.self) {
                            IronroadStyle.numberText(offers[index].offer.odds[$0], size: 13).foregroundStyle(IronroadStyle.cream)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .stoneSurface(isChosen ? IronroadStyle.phoneSelectedTile : IronroadStyle.phoneRail,
                                  border: isChosen ? IronroadStyle.phoneBronze : IronroadStyle.tileEdge, cornerRadius: 5, seed: 9_200 + UInt64(index))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.route-map.way.\(index)")
            }
        }
    }

    // MARK: Closer, and back

    private var controls: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                control("zoom-out", isOff: (window?.zoom ?? 1) <= 1) { window = window.map { $0.zoomed(to: $0.zoom - 0.5) } } label: { bar(14, 3) }
                control("zoom-in", isOff: (window?.zoom ?? 1) >= RouteChartWindow.closest) { window = window.map { $0.zoomed(to: $0.zoom + 0.5) } } label: {
                    ZStack { bar(14, 3); bar(3, 14) }
                }
            }
            HStack(spacing: 4) {
                control("fit", isOff: window?.zoom == 1) { window = window?.zoomed(to: 1) } label: { Text("Fit") }
                control("locate", isOff: chart.here == nil) {
                    ask(nil)
                    if let spot = chart.here.flatMap({ page?.spots[$0.id] }) { window = window?.zoomed(to: 2).centred(on: spot) }
                } label: { Text("You") }
            }
        }
    }

    private func bar(_ width: Double, _ height: Double) -> some View { Rectangle().fill(RouteChartInk.ink).frame(width: width, height: height) }

    private func control(_ id: String, isOff: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label()
                .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(RouteChartInk.ink)
                .opacity(isOff ? 0.5 : 1)
                .frame(width: 44, height: 44)
                .background(RouteChartInk.paper.opacity(0.95), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(RouteChartInk.ink.opacity(0.5)))
        }
        .buttonStyle(RouteChartButtonStyle())
        .disabled(isOff)
        .accessibilityIdentifier("phone.route-map.\(id)")
    }
}

private struct RouteChartButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? -0.06 : 0)
    }
}
