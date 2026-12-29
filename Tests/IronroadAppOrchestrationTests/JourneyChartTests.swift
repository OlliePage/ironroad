import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("The chart of the journey")
struct JourneyChartTests {
    private static let region = WorldMapRegion.lowlands

    private func state(at leg: Int, balance: Int = 10, price: Int? = 2, bossDefeated: Bool? = nil, region: String = region.id) -> JourneyStatePayload {
        JourneyStatePayload(balance: balance, position: leg, regionID: region, spendable: balance, lastSpendOrdinal: 0, movePointsPerLeg: price,
                            bossDefeated: bossDefeated)
    }

    @Test("It shows what the road shows: every stop behind, and three legs ahead", arguments: [0, 3, 8, 11])
    func sharesTheRoad(_ leg: Int) throws {
        let chart = RouteChart(of: Self.region, at: leg, state: state(at: leg))
        #expect(chart.places.map(\.id) == WorldMapReveal.revealedNodes(in: Self.region, atLegIndex: leg).map(\.id))
        let here = try #require(chart.here)
        #expect(here.depth == leg && chart.walked.count == leg && chart.detail(of: here) == "You are here · The Lowlands")
        // The painted page has a spot for each, one above the other as the road climbs.
        let page = RouteChartPage.painted(chart.graph), heights = chart.graph.places.compactMap { page.spots[$0.id]?.y }
        #expect(heights.count == 12 && heights == heights.sorted(by: >) && page.lines.count == 11)
        #expect(chart.graph.places.allSatisfy { page.names[$0.id] != nil })
    }

    @Test("A place says what it is and how far off, and a beaten boss stays beaten from further back")
    func words() throws {
        func detail(_ leg: Int, from: Int, beaten: Bool? = nil) throws -> String {
            let chart = RouteChart(of: Self.region, at: from, state: state(at: from, bossDefeated: beaten))
            return chart.detail(of: try #require(chart.graph.places.first { $0.depth == leg }))
        }
        #expect(try detail(2, from: 0) == "Campfire · 2 legs ahead")
        #expect(try detail(2, from: 3) == "Campfire · 1 leg behind")
        #expect(try detail(11, from: 10) == "Boss · 1 leg ahead")
        #expect(try detail(11, from: 10, beaten: true) == "Boss beaten · 1 leg ahead")
        #expect(try detail(11, from: 11, beaten: true) == "You are here · Boss beaten")
    }

    @Test("Nothing is shown of a place the server has not said, or of another region")
    func nowhere() {
        for leg in [-1, 12, Int.max] { #expect(RouteChart(of: Self.region, at: leg, state: nil).places.isEmpty) }
        #expect(RouteChart(of: Self.region, at: 3, state: state(at: 3, region: "elsewhere")).here == nil)
    }

    @Test("A walk has its price beside it, and says so when there are too few Move Points")
    func prices() throws {
        let chart = RouteChart(of: Self.region, at: 1, state: state(at: 1)), place = try #require(chart.places.last)
        let all = RouteChartOffer.all(to: place.id, on: chart, purse: 5), offer = try #require(all.first?.offer)
        #expect(all.count == 1 && all[0].by == nil && offer.way.legs.count == 3)
        #expect(offer.price == "6 Move Points" && offer.shortfall == "You have 5")
        #expect(RouteChartOffer(offer.way, purse: 6).shortfall == nil)
        // Nothing behind can be walked to, and an older server names no price.
        #expect(RouteChartOffer.all(to: chart.graph.places[0].id, on: chart, purse: 5).isEmpty)
        let unpriced = RouteChart(of: Self.region, at: 1, state: state(at: 1, price: nil))
        #expect(RouteChartOffer.all(to: place.id, on: unpriced, purse: 5).first?.offer.price == nil)
    }

    @Test("Closer or further, the page leaves no gap at an edge, and a touch finds the place it was meant for")
    func window() throws {
        let place = PagePoint(x: 40, y: 2_900)
        let opening = RouteChartWindow.opening(width: 370, height: 520, pageHeight: 3_000, on: place)
        #expect(abs(opening.unit * 1_000 - 370) < 0.01, "a tall page is as wide as the screen")
        for window in [opening, opening.zoomed(to: 9), opening.moved(across: 900, down: -900)] {
            #expect(window.zoom <= RouteChartWindow.closest)
            #expect(window.spot(PagePoint(x: 0, y: 0)).x < 0.01 && window.spot(PagePoint(x: 1_000, y: 3_000)).x > 369.99)
            #expect(window.spot(PagePoint(x: 0, y: 3_000)).y > 519.99)
        }
        let spot = opening.spot(place), spots = ["a": place, "b": PagePoint(x: 400, y: 2_900)]
        #expect(opening.place(at: MapPoint(x: spot.x + 20, y: spot.y), of: spots) == "a")
        #expect(opening.place(at: MapPoint(x: spot.x, y: spot.y - 90), of: spots) == nil)
    }
}
