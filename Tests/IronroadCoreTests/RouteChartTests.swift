import Testing

@testable import IronroadCore

@Suite("The chart of a region")
struct RouteChartTests {
    /// A gate, a fork by the mill or the ford that joins again at the inn, a short cut from the gate to the inn, and the end.
    private static func graph(isOpen: Bool) -> RouteGraph {
        func place(_ id: String, _ kind: JourneyNodeKind, _ depth: Int, lane: Int = 0) -> RouteGraph.Place {
            .init(id: id, kind: kind, name: id.capitalized, depth: depth, lane: lane, spot: PagePoint(x: 200 + 60 * Double(lane), y: 900 - 200 * Double(depth)))
        }
        func leg(_ from: String, _ to: String, _ price: Int, gate: RouteGraph.Leg.Gate? = nil) -> RouteGraph.Leg {
            .init(id: "\(from)-\(to)", from: from, to: to, price: price, gate: gate)
        }
        return RouteGraph(
            id: "test", name: "Test", width: 400, height: 1_000,
            places: [place("gate", .campfire, 0), place("mill", .treasure, 1), place("ford", .waypoint, 1, lane: 1), place("inn", .campfire, 2), place("end", .boss, 3)],
            legs: [leg("gate", "mill", 2), leg("gate", "ford", 1), leg("mill", "inn", 2), leg("ford", "inn", 4), leg("inn", "end", 2),
                   leg("gate", "inn", 1, gate: .init(verb: "Haul", asks: "Back 40", lack: isOpen ? nil : "you have 12"))])
    }

    private func chart(_ stood: String..., isOpen: Bool = false, camp: String? = nil, used: Set<String> = [], sight: Int = 1) -> RouteChart {
        RouteChart(graph: Self.graph(isOpen: isOpen), trail: RouteTrail(stood: stood, camp: camp, used: used), sight: sight)
    }

    @Test("A fork shows both its roads until one is taken, and then the other is gone")
    func forks() {
        #expect(chart("gate").places.map(\.id) == ["gate", "mill", "ford", "inn"], "a short cut can be seen along, though not walked")
        let taken = chart("gate", "mill")
        #expect(taken.places.map(\.id) == ["gate", "mill", "inn"] && !taken.legs.contains { $0.id == "gate-ford" })
        #expect(taken.walked.map(\.id) == ["gate-mill"])
        // Carried back to the gate, the way they chose is still the way.
        let back = chart("gate", "mill", "gate")
        #expect(back.walked.isEmpty && back.ways(to: "mill").count == 1 && !back.places.contains { $0.id == "ford" })
    }

    @Test("Each way to a place has its price, the cheapest first, and a short cut is one only with the level for it")
    func ways() {
        let two = chart("gate", sight: 2).ways(to: "inn")
        #expect(two.map(\.price) == [4, 5])
        #expect(two.map { chart("gate", sight: 2).landmark(of: $0, among: two)?.name } == ["Mill", "Ford"])
        let open = chart("gate", isOpen: true, sight: 2), three = open.ways(to: "inn")
        #expect(three.map(\.price) == [1, 4, 5] && open.landmark(of: three[0], among: three) == nil)
        #expect(chart("gate", "mill").ways(to: "gate").isEmpty)
    }

    @Test("A place is only seen, or reached, or has nothing left, and a beaten boss stays beaten")
    func marks() {
        let far = chart("gate", "mill", used: ["end"], sight: 3)
        let marks = Dictionary(uniqueKeysWithValues: far.places.map { ($0.id, far.mark(of: $0)) })
        #expect(marks == ["gate": .reached, "mill": .used, "inn": .seen, "end": .used])
    }

    @Test("The road short of the campfire is closed, and the road from it is not, wherever they stand past it")
    func closed() {
        func closed(_ chart: RouteChart) -> [String] { chart.places.filter(chart.isClosed).map(\.id) }
        #expect(closed(chart("gate", "mill", "inn", camp: "inn")) == ["gate", "mill"])
        #expect(closed(chart("gate", "mill", "inn", "end", camp: "inn")) == ["gate", "mill"])
        #expect(closed(chart("gate", "mill")).isEmpty, "nobody has rested")
    }

    /// Five has a short cut that asks for flexibility and six one for the quads. Forty-two has none.
    @Test("The page of a made region is always the same, its roads meet its places, and no name covers anything", arguments: [5, 6, 10, 42] as [UInt64])
    func pages(seed: UInt64) throws {
        let region = try WorldGenerator.generate(seed: seed, levels: [Int](repeating: 20, count: 10) + [30, 90, 90, 40, 20])
        let graph = try #require(RouteGraph(region)), page = RouteChartPage.laid(graph)
        #expect(page == RouteChartPage.laid(graph))
        for leg in graph.legs {
            let line = try #require(page.lines[leg.id]), start = try #require(page.spots[leg.from]), end = try #require(page.spots[leg.to])
            #expect((line.first?.distance(to: start) ?? 99) < 1 && (line.last?.distance(to: end) ?? 99) < 1)
            #expect(line.allSatisfy { (0...1_000).contains($0.x) })
        }
        #expect(graph.places.allSatisfy { page.names[$0.id] != nil })
        #expect(graph.legs.allSatisfy { ($0.gate == nil) == (page.locks[$0.id] == nil) && ($0.gate == nil) == (page.names[$0.id] == nil) })
        let boxes = page.names.values.map { $0 }, road = page.entry + page.lines.values.joined()
        for (index, box) in boxes.enumerated() {
            #expect(box.left >= 0 && box.right <= 1_000 && !road.contains { box.holds($0) })
            #expect(boxes[..<index].allSatisfy { box.isApart(from: $0) })
        }
    }
}
