import Foundation
import Testing
@testable import IronroadCore

@Suite("The drawn map of a run")
struct InkedMapLayoutTests {
    private static let height = 791.0

    private static func whole(_ name: String) throws -> MapCourse { try #require(MapRoutes.course(MapRoutes.fixes(name))) }

    private static func peaks(at metres: Double...) -> [MapPeak] {
        metres.enumerated().map { MapPeak(id: "level \($0.offset)", atMetres: $0.element, tall: 110, nameWidth: 150) }
    }

    private static func metresDrawn(_ map: InkedMapLayout) -> Double {
        map.way.lines.reduce(0) { $0 + MapGeometry.length($1) } / map.page.scale
    }

    /// A first ever run, as Ollie was shown it: 25 levels in five skills.
    private static func firstRun(_ end: Double) -> [MapPeak] {
        let gains: [(Skill, Int, Double)] = [(.endurance, 11, 0.62), (.calves, 6, 0.2), (.quads, 5, 0.8), (.conditioning, 4, 0.42), (.hamstrings, 4, 0.95)]
        let passed = gains.map { LevelPassed(skill: $0.0, level: $0.1, atMetres: end * $0.2) }
        return LevelMountain.all(start: Dictionary(uniqueKeysWithValues: gains.map { ($0.0, 1) }), passed: passed).map(\.peak)
    }

    /// The twenty routes of the approved sheet, with a mountain for each of five skills.
    @Test(arguments: MapRoutes.names) func theRoadIsNeverCovered(name: String) throws {
        let course = try Self.whole(name)
        let end = try #require(course.metres.last)
        let seed = UInt64(MapRoutes.names.firstIndex(of: name) ?? 0) + 1
        let map = InkedMapLayout.make(course: course, height: Self.height, peaks: Self.firstRun(end), seed: seed)
        #expect(MapRules.breaches(map) == [])
        #expect(MapRules.blanks(map) == [])
        #expect(map.country.peaks.count == 5)
        let tall = map.country.peaks.map(\.tall)
        #expect(zip(tall, tall.dropFirst()).allSatisfy { $0 + 0.5 >= $1 })
        // Nothing jumps: the mark can glide along all of it.
        let steps = zip(map.way.points, map.way.points.dropFirst()).map { $0.distance(to: $1) }
        #expect((steps.max() ?? 0) < 12)
    }

    @Test func secondPassReusesTheRoad() throws {
        let line = (0...100).map { (Double($0) * 10, 0.0) }
        let course = try #require(MapRoutes.course(MapRoutes.fixes(line + line.dropLast().reversed())))
        let map = InkedMapLayout.make(course: course, height: Self.height, seed: 1)
        let pieces = map.way.pieces(upTo: 2_000)
        var first = 0.0
        for piece in pieces where piece.pass == 1 {
            let from = piece.metres.first ?? 0, to = piece.metres.last ?? 0
            first += to - from
        }
        #expect(abs(first - 1_000) < 50)
        #expect(pieces.last?.pass == 2)
        #expect(abs(Self.metresDrawn(map) - 1_000) < 50)
    }

    @Test(arguments: [1.0, 2, 3]) func aNoisyTrackIsOneRoad(luck: Double) throws {
        let round = (0..<(12 * 40)).map { step -> (Double, Double) in
            let angle = Double(step) / 20 * Double.pi, radius = 200 / Double.pi
            let out = radius + 8 * sin(Double(step) * 12.9898 + luck)
            return (out * cos(angle), out * sin(angle))
        }
        let course = try #require(MapRoutes.course(MapRoutes.fixes(round)))
        let map = InkedMapLayout.make(course: course, height: Self.height, seed: 1)
        #expect(Self.metresDrawn(map) < 600)
    }

    /// While a new route grows, what stands on its page stays put. A piece may go, and nothing comes but a bridge.
    @Test func growingOnlyRemoves() throws {
        var last: InkedMapLayout?
        var pages = 0
        for part in 1...25 {
            let fixes = MapRoutes.fixes("ring", share: Double(part) / 25)
            let course = try #require(MapRoutes.course(fixes, isWhole: false))
            let map = InkedMapLayout.make(course: course, height: Self.height, peaks: Self.peaks(at: 500), seed: 3, previous: last)
            #expect(map.country.peaks.isEmpty)
            #expect(MapRules.breaches(map) == [])
            if let last, last.page == map.page {
                #expect(Set(map.country.standing).isSubset(of: Set(last.country.standing)))
                #expect(Set(map.country.heather).isSubset(of: Set(last.country.heather)))
                let newWater = map.country.water.filter { !last.country.water.contains($0) }
                #expect(newWater.isEmpty)
            } else {
                pages += 1
            }
            last = map
        }
        #expect(2...6 ~= pages)
    }

    @Test func sameSeedSameLand() throws {
        let course = try Self.whole("lollipop")
        let map = InkedMapLayout.make(course: course, height: Self.height, seed: 7)
        #expect(map == InkedMapLayout.make(course: course, height: Self.height, seed: 7))
        #expect(map.country != InkedMapLayout.make(course: course, height: Self.height, seed: 8).country)
    }

    @Test func levelsStandBesideTheirDistance() throws {
        let map = InkedMapLayout.make(course: .paintedRoad(lapMetres: 6_000, repeats: false), height: Self.height,
                                      peaks: Self.peaks(at: 2_500, 5_000), seed: 1)
        #expect(MapRules.breaches(map) == [])
        #expect(map.country.peaks.map(\.id) == ["level 0", "level 1"])
        for (peak, metres) in zip(map.country.peaks, [2_500.0, 5_000]) {
            let here = map.point(atMetres: metres)
            #expect(peak.rock.outline.contains { $0.distance(to: here) <= 180 })
        }
    }

    /// At the finish a medal and its words come to rest in the lower left corner. No level stands under them, and none is lost for it.
    @Test(arguments: MapRoutes.names) func levelsStandClearOfTheMedal(name: String) throws {
        let course = try Self.whole(name), end = course.lapMetres, peaks = Self.peaks(at: end * 0.35, end * 0.6, end * 0.95)
        let written = PageBox(left: 0, top: 597, right: 697, bottom: Self.height)
        let plain = InkedMapLayout.make(course: course, height: Self.height, peaks: peaks, seed: 1)
        let map = InkedMapLayout.make(course: course, height: Self.height, peaks: peaks, written: written, seed: 1)
        #expect(MapRules.breaches(map) == [])
        #expect(map.country.peaks.count >= plain.country.peaks.count)
        for peak in map.country.peaks {
            #expect(peak.name.isApart(from: written) && PageBox(peak.rock.outline).isApart(from: written), "\(peak.id)")
        }
    }

    /// Somebody speeds up, and the level is now thought to come later. Its mountain does not walk.
    @Test func aMovedLevelKeepsItsMountain() throws {
        let road = MapCourse.paintedRoad(lapMetres: 6_000, repeats: false)
        let before = InkedMapLayout.make(course: road, height: Self.height, peaks: Self.peaks(at: 2_500), seed: 1)
        let after = InkedMapLayout.make(course: road, height: Self.height, peaks: Self.peaks(at: 2_900), seed: 1, previous: before)
        #expect(!after.country.peaks.isEmpty)
        #expect(after.country.peaks == before.country.peaks)
        // A second level comes into reach: it finds a place, and the first keeps its own.
        let more = InkedMapLayout.make(course: road, height: Self.height, peaks: Self.peaks(at: 2_900, 5_000), seed: 1, previous: after)
        #expect(more.country.peaks.count == 2)
        #expect(more.country.peaks.first == before.country.peaks.first)
        #expect(MapRules.breaches(more) == [])
    }

    @Test func waterCourseStaysOnWater() throws {
        let map = InkedMapLayout.make(course: .water(lapMetres: 2_000, repeats: true), height: Self.height, peaks: Self.peaks(at: 900), seed: 1)
        let lake = try #require(map.country.water.first { $0.kind == .lake })
        #expect(map.way.points.allSatisfy { lake.holds($0) })
        #expect(MapRules.breaches(map) == [])
        let road = InkedMapLayout.make(course: .paintedRoad(lapMetres: 5_000, repeats: true), height: Self.height, seed: 9)
        #expect(map.roads == road.roads)
    }
}
