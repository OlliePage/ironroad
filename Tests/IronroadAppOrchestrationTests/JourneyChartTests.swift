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

    @Test("After a knock-out the chart keeps the road already reached, and closes what lies short of the campfire")
    func afterAKnockOut() throws {
        func chart(at leg: Int) -> RouteChart {
            RouteChart(of: Self.region, at: leg, state: JourneyStatePayload(
                balance: 9, position: leg, regionID: Self.region.id, spendable: 9, respawnLeg: 2, movePointsPerLeg: 1, furthestLeg: 8))
        }
        let woken = chart(at: 2), onward = chart(at: 5)
        #expect(woken.places.map(\.depth) == Array(0...8) && woken.here?.depth == 2 && woken.walked.count == 2)
        #expect(woken.places.allSatisfy { woken.mark(of: $0) != .seen })
        #expect(woken.detail(of: woken.places[1]) == "Waypoint · behind you for good")
        #expect(woken.detail(of: woken.places[3]) == "Merchant · 1 leg ahead")
        // Past the campfire the ground can still be lost, so it is not closed.
        #expect(onward.detail(of: onward.places[3]) == "Merchant · 2 legs behind")
        #expect(onward.places.filter(onward.isClosed).map(\.depth) == [0, 1])
    }

    @Test("A den says how often it has beaten them, whether or not they have ever beaten it")
    func scores() throws {
        func score(lost: Int, won: Int) throws -> String? {
            let chart = RouteChart(of: Self.region, at: 9, state: JourneyStatePayload(
                balance: 9, position: 9, regionID: Self.region.id, spendable: 9, stopRecords: [.init(leg: 8, lost: lost, won: won)]))
            #expect(chart.score(at: chart.places[7]) == nil)
            return chart.score(at: chart.places[8])
        }
        #expect(try score(lost: 3, won: 0) == "It has beaten you 3 times. You have never beaten it.")
        #expect(try score(lost: 1, won: 2) == "It has beaten you once. You have beaten it twice.")
        #expect(try score(lost: 0, won: 1) == "You have beaten it once.")
        for line in [try score(lost: 3, won: 0), try score(lost: 1, won: 2)].compactMap({ $0 }) {
            #expect(DisplayCopyPolicy.violations(in: line).isEmpty && FightSurfaceStyle.violations(in: line).isEmpty, "\(line)")
        }
    }

    // MARK: Short cuts

    /// Nine stops up the middle of the page at 4 Move Points a leg, with a short cut from the third to the sixth for 5, and the
    /// campfire that no road is drawn without.
    private func moor(best: Int, at leg: Int = 0, furthest: Int? = nil, goneRound: [Int]? = nil) throws -> RouteChart {
        let stops = (0..<9).map { leg in
            JourneyRegionPayload.Stop(id: "stop\(leg)", name: "Stop \(leg)", kind: leg == 8 ? "boss" : leg == 1 ? "campfire" : "waypoint",
                                      x: 50, y: 190 - leg * 20, speciesID: leg == 8 ? "moss_witch" : nil)
        }
        let rope = JourneyRegionPayload.Shortcut(id: "rope", fromLeg: 2, toLeg: 5, cost: 5, skill: .back, level: 60, bestLevel: best)
        let state = JourneyStatePayload(
            balance: 40, position: leg, regionID: "moor", spendable: 10, movePointsPerLeg: 4, bossDefeated: false,
            region: JourneyRegionPayload(index: 1, name: "The Moor", width: 100, height: 200, stops: stops, shortcuts: [rope]),
            furthestLeg: furthest ?? leg, goneRoundLegs: goneRound)
        return RouteChart(of: try #require(WorldMapRegion(opened: state)), at: leg, state: state)
    }

    @Test("A shut short cut says what it asks and what they have, and is no way there; an open one is, at its own price")
    func shortCuts() throws {
        let shut = try moor(best: 54), open = try moor(best: 60)
        let gate = try #require(shut.legs.first { $0.id == "rope" }), opened = try #require(open.legs.first { $0.id == "rope" })
        #expect(shut.mark(of: gate) == .locked && gate.gate?.lines == ["Haul", "Back 60", "you have 54"])
        let asks = try #require(gate.gate), costs = try #require(opened.gate)
        #expect(shut.detail(of: asks, price: gate.price) == "Short cut · Back 60, you have 54")
        #expect(open.mark(of: opened) == .open && open.detail(of: costs, price: opened.price) == "Short cut · open · 5 Move Points")
        #expect(RouteChartOffer.all(to: "stop5", on: shut, purse: 40).map(\.offer.price) == ["20 Move Points"])
        let ways = RouteChartOffer.all(to: "stop5", on: open, purse: 14)
        #expect(ways.map(\.offer.price) == ["13 Move Points", "20 Move Points"])
        #expect(ways.map(\.by) == ["Haul", "By Stop 3"] && ways.map(\.offer.shortfall) == [nil, "You have 14"])
        // Its words and its lock have room on the page, and matter until it is behind them.
        let page = RouteChartPage.laid(shut.graph)
        #expect(page.names["rope"] != nil && page.locks["rope"] != nil && shut.isAhead(gate))
        #expect(try moor(best: 54, at: 3).isAhead(gate) == false)
    }

    @Test("Gone by the short cut, the way behind is the short cut, and what it went round is not marked as reached")
    func goneRound() throws {
        let chart = try moor(best: 60, at: 6, goneRound: [3, 4])
        #expect(chart.walked.map(\.to) == ["stop1", "stop2", "stop5", "stop6"])
        #expect(chart.places.filter { chart.mark(of: $0) == .seen }.map(\.depth) == [3, 4, 7, 8])
        // By the road past an open one, the way behind is the road.
        #expect(try moor(best: 60, at: 6, goneRound: []).walked.count == 6)
    }

    // MARK: Forks

    @Test("Before a fork is decided the chart has both ways, each with its odds, and says that one closes the other")
    func aFork() throws {
        let (journey, road) = try JourneyWalkTests.journeyAtAFork()
        let chart = RouteChart(of: road, at: 3, state: journey)
        #expect(chart.places.map(\.id) == ["gate", "stile", "lane", "hearth", "mill", "bridge", "ford", "cave", "garden"])
        #expect(chart.graph.places.filter { $0.lane != 0 }.map { "\($0.id) \($0.lane)" } == ["cave 1", "garden 1", "well -1"])

        // At the fork itself, before anything is asked.
        let ways = RouteChartOffer.all(to: nil, on: chart, purse: 1)
        #expect(ways.map(\.by) == ["By The Mill", "By The Cave"] && ways.map(\.offer.way.stops) == [["mill"], ["cave"]])
        #expect(ways.map(\.offer.odds) == [["Encounter 27% · Spoils ×1"], ["Encounter 51% · Spoils ×3"]])
        #expect(ways.map(\.offer.warning) == [
            "Walk it and the other closes for good.", "The harder way. Walk it and the other closes for good."])
        #expect(ways.map(\.offer.price) == ["2 Move Points", "2 Move Points"] && ways[1].offer.shortfall == "You have 1")

        // Both come to the ford, and a place on one of them has only its own way there.
        let ford = RouteChartOffer.all(to: "ford", on: chart, purse: 40)
        #expect(ford.map(\.by) == ["By The Mill", "By The Cave"] && ford.map { $0.offer.way.legs.count } == [3, 3])
        let garden = RouteChartOffer.all(to: "garden", on: chart, purse: 40)
        #expect(garden.count == 1 && garden[0].offer.way.signs.map(\.id) == ["cave"] && garden[0].offer.odds.count == 1)
        for line in ways.flatMap({ $0.offer.odds + [$0.offer.warning ?? ""] }) + JourneyWalkCopy.staticCopy {
            #expect(DisplayCopyPolicy.violations(in: line).isEmpty && FightSurfaceStyle.violations(in: line).isEmpty, "\(line)")
        }
    }

    @Test("Once a way is taken the chart has that one alone, with nothing more to say of it")
    func aForkDecided() throws {
        let (journey, road) = try JourneyWalkTests.journeyAtAFork(at: 4)
        let chart = RouteChart(of: try #require(road.taking(["cave"], to: 4)), at: 4, state: journey)
        #expect(chart.places.map(\.id) == ["gate", "stile", "lane", "hearth", "cave", "garden", "ford", "toll"])
        #expect(!chart.graph.places.contains { ["mill", "bridge"].contains($0.id) } && chart.choices.isEmpty)
        let ford = RouteChartOffer.all(to: "ford", on: chart, purse: 40)
        #expect(ford.count == 1 && ford[0].offer.odds.isEmpty && ford[0].offer.warning == nil)
        #expect(RouteChartOffer.all(to: nil, on: chart, purse: 40).isEmpty)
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
