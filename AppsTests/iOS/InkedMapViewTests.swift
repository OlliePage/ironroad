import Foundation
import IronroadCore
import Observation
import Testing

@testable import Ironroad

/// A run on its map, from the route's own file. Every route here is invented, about a place at sea.
@Suite("The run's map", .serialized)
@MainActor
struct InkedMapViewTests {
    private struct Written: SavedRouteReading {
        var fixes: [RouteFix]?
        func route(of run: RunHistoryItem, from origin: RoutePlace) async -> [RouteFix]? { fixes }
    }

    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let size = CGSize(width: 201, height: 159)
    private let file = FileManager.default.temporaryDirectory.appending(path: "map-\(UUID().uuidString).jsonl")

    /// Round a circle of a kilometre at 3 m/s, a fix every four seconds.
    private func circle(_ metres: Double) -> [RouteFix] {
        stride(from: 0.0, through: metres, by: 12).map { along in
            let turn = along / 1_000 * 2 * Double.pi, radius = 1_000 / (2 * Double.pi)
            return RouteFix(at: start.addingTimeInterval(along / 3), east: radius * sin(turn), north: radius * (1 - cos(turn)), accuracy: 5, speed: 3)
        }
    }

    private func body(_ metres: Double, isOver: Bool = false, id: UUID = UUID(), source: ActivityDistanceSource = .gps) -> RunBody {
        var body = RunBody(runID: id, activity: .running, isIndoor: false, plannedMetres: nil, startedAt: start, distanceSource: source)
        let now = start.addingTimeInterval(max(1, metres / 3))
        body.reach(metres, at: now)
        if isOver { body.finishPressedAt = now }
        return body
    }

    private func write(_ fixes: [RouteFix]) throws {
        let route = RouteFile(url: file)
        try route.begin(RoutePlace(latitude: 56, longitude: 3))
        for fix in fixes { try route.add(fix) }
    }

    private let past = RunHistoryItem(id: "past", recordID: nil, title: "Run", startedAt: Date(timeIntervalSince1970: 1_700_000_000), activeSeconds: 333,
                                      raceSeconds: 333, distanceMetres: 1_000, hasTrack: true, source: "ironroad")

    /// A dot under a coin would be somebody else.
    @Test func whoeverHoldsAMedalIsItsCoinAndNoSecondMark() {
        var runners = MapRunners(you: 1_000)
        runners.medals = [.init(medal: .gold, metres: 1_075, gap: -75)]
        runners.ghost = 993
        #expect(runners.coins.map(\.medal) == [.gold])
        runners.ghostMedal = .bronze
        #expect(runners.coins == [.init(medal: .gold, metres: 1_075, gap: -75), .init(medal: .bronze, metres: 993, gap: 7)])
    }

    @Test(.notBeforeARelease("waits for a line to be drawn on a map"))
    func aNewRouteGrowsAndIsWholeAtTheEnd() async throws {
        defer { try? FileManager.default.removeItem(at: file) }
        try write(circle(480))
        let map = RunMap(routes: Written(), painter: InkedMapPainter()), id = UUID()
        await map.update(body(480, id: id), at: start, routeFile: file, ghostRun: nil, size: size, scale: 1)
        let going = try #require(map.page)
        #expect(going.course.ground == .route && !going.course.isWhole)
        #expect(going.pictures.ink == nil)
        #expect(going.progress(metres: 480).marker == 480)

        await map.update(body(480, isOver: true, id: id), at: start, routeFile: file, ghostRun: nil, size: size, scale: 1)
        let over = try #require(map.page)
        #expect(over.isOver && over.course.isWhole && over.pictures.ink != nil)

        // Sent, the file is gone, and what was read of it is still here.
        try FileManager.default.removeItem(at: file)
        await map.update(body(480, isOver: true, id: id), at: start, routeFile: file, ghostRun: nil, size: CGSize(width: 220, height: 159), scale: 1)
        #expect(map.page?.course == over.course)
    }

    /// What `RunDoneRun` and `RunDoneWalk` are photographed with.
    @Test func aBoardsFinishHasARouteToDraw() async throws {
        for (metres, lap) in [(6_000.0, 6_000.0), (4_400, 6_200)] {
            let route = try #require(RunBoards.route(metres, lap: lap, seconds: metres / 3, from: start))
            defer { try? FileManager.default.removeItem(at: route) }
            let map = RunMap(routes: Written(), painter: InkedMapPainter())
            await map.update(body(metres, isOver: true), at: start, routeFile: route, ghostRun: nil, size: size, scale: 1)
            let course = try #require(map.page).course
            #expect(course.ground == .route && course.isWhole)
        }
    }

    @Test func aShortRunOnAKnownRoadLeavesTheRestPale() async throws {
        defer { try? FileManager.default.removeItem(at: file) }
        try write(circle(420))
        let map = RunMap(routes: Written(fixes: circle(1_000)), painter: InkedMapPainter())
        await map.update(body(420, isOver: true), at: start, routeFile: file, ghostRun: past, size: size, scale: 1)
        let page = try #require(map.page)
        #expect(page.course.isWhole && page.course.lapMetres == 1_000)
        let progress = page.progress(metres: 420)
        #expect(abs(progress.marker - 420) < 25)
        #expect(progress.inked.upperBound < 500)
    }

    @Test func withoutARouteItIsThePaintedCountry() async throws {
        // A route that Health will not give, and a file that was never made.
        let map = RunMap(routes: Written(), painter: InkedMapPainter())
        await map.update(body(5_400, source: .machine), at: start, routeFile: file, ghostRun: past, size: size, scale: 1)
        let page = try #require(map.page)
        #expect(page.course.ground == .paintedRoad)
        #expect(page.progress(metres: 5_400).lap == 2)
        #expect(abs(page.progress(metres: 5_400).marker - 400) < 0.001)
    }

    /// Every change of `shown` is a picture drawn, and a map that is open for an hour may not draw many.
    @Test func itIsDrawnOnlyWhenSomebodyHasMoved() async throws {
        let map = RunMap(routes: Written(), painter: InkedMapPainter()), id = UUID()
        let here = body(4_980, id: id, source: .machine)
        await map.update(here, at: start, routeFile: nil, ghostRun: nil, size: size, scale: 1)
        let page = try #require(map.page)
        #expect(map.shown?.you == 4_980)
        await confirmation(expectedCount: 0) { drawn in
            withObservationTracking { _ = map.shown } onChange: { drawn() }
            await map.show(here, at: start, width: 402, isStill: false)
        }
        // Three metres are less than a point of the screen, and a kilometre is no more than eight pictures.
        #expect(RunMap.steps(MapRunners(you: 1_000), MapRunners(you: 1_003), on: page, width: 402) == 1)
        #expect(RunMap.steps(MapRunners(you: 1_000), MapRunners(you: 2_000), on: page, width: 402) == 8)

        // On to the second lap nobody goes back over the first.
        await map.update(body(5_020, id: id, source: .machine), at: start, routeFile: nil, ghostRun: nil, size: size, scale: 1)
        #expect(map.shown?.you == 5_020)
    }

    @Test func aHalfWrittenLineIsReadWhenItIsWhole() async throws {
        defer { try? FileManager.default.removeItem(at: file) }
        try write(circle(120))
        let reader = RunRouteReader(file), before = await reader.read().fixes.count
        let line = try JSONEncoder().encode(circle(132).last) + Data("\n".utf8)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line.prefix(20))
        #expect(await reader.read().fixes.count == before)
        try handle.write(contentsOf: line.dropFirst(20))
        #expect(await reader.read().fixes.count == before + 1)
    }

    @Test func theViewUsedLastIsKept() throws {
        let name = "run-view-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(RunView.kept(in: defaults) == .road)
        // As an older app left it.
        defaults.set(false, forKey: "ironroad.train.run-shows-road")
        #expect(RunView.kept(in: defaults) == .figures)
        RunView.map.keep(in: defaults)
        #expect(RunView.kept(in: defaults) == .map)
        // Where there is no map the road is shown, and the choice stays.
        let desk = RunDesk(), before = desk.view
        defer { desk.view = before }
        desk.view = .map
        #expect(desk.showsRoad)
        #expect(desk.view == .map)
    }
}
