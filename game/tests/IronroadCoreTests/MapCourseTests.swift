import Foundation
import Testing
@testable import IronroadCore

@Suite("Where a run goes on the map")
struct MapCourseTests {
    /// This far either way, and the same every time.
    private static func wander(_ index: Int, _ metres: Double) -> Double { metres * sin(Double(index) * 12.9898) }

    private static func length(_ course: MapCourse) -> Double {
        zip(course.points, course.points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    @Test func cleaningDropsNoise() throws {
        let line = (0..<60).map { (Double($0) * 1_000 / 59, Self.wander($0, 4)) }
        let course = try #require(MapRoutes.course(MapRoutes.fixes(line)))
        #expect(abs(Self.length(course) - 1_000) < 20)
    }

    @Test func aFirstFixAStreetAwayGoes() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var fixes = [RouteFix(at: start, east: 0, north: 400, accuracy: 20, speed: nil)]
        fixes += (1...40).map { RouteFix(at: start + Double($0) * 4, east: Double($0) * 12, north: 0, accuracy: 5, speed: 3) }
        let course = try #require(MapRoutes.course(fixes))
        #expect(course.points[0] == GroundPoint(east: 12, north: 0))
    }

    @Test func aTunnelIsOneStraightPiece() throws {
        let before: [(Double, Double)] = (0...10).map { (Double($0) * 20, 0.0) }
        let after: [(Double, Double)] = (0...10).map { (1_100 + Double($0) * 20, 0.0) }
        let line = before + after
        let course = try #require(MapRoutes.course(MapRoutes.fixes(line)))
        #expect(zip(course.points, course.points.dropFirst()).contains { $0.distance(to: $1) == 900 })
    }

    @Test func aBicycleMayGoFasterThanARun() throws {
        let fixes = MapRoutes.fixes((0...50).map { (Double($0) * 36, 0.0) }, speed: 18)
        let ride = try #require(MapCourse.route(fixes, runMetres: 1_800, activity: .cycling, isWhole: true))
        #expect(ride.points.count == 51)
        #expect((MapCourse.route(fixes, runMetres: 1_800, activity: .running, isWhole: true)?.points.count ?? 0) < 51)
    }

    /// Whatever GPS adds up to, the line ends where the run does.
    @Test func theRunsOwnMetresAreKept() throws {
        let course = try #require(MapCourse.route(MapRoutes.fixes("ring"), runMetres: 5_000, activity: .running, isWhole: true))
        #expect(course.metres.last == 5_000)
        #expect(zip(course.metres, course.metres.dropFirst()).allSatisfy { $0 <= $1 })
    }

    /// One place, however often it was heard, divides nothing by nothing.
    @Test(arguments: [1, 2, 50]) func aRunThatNeverMovedIsAPlace(count: Int) throws {
        let fixes = MapRoutes.fixes(Array(repeating: (3.0, 4.0), count: count))
        #expect(MapRoutes.course(fixes) == nil)
        let course = try #require(MapRoutes.course(fixes, isWhole: false))
        let map = InkedMapLayout.make(course: course, height: 791, seed: 1)
        #expect(map.point(atMetres: 0) == map.point(atMetres: 300))
        #expect(map.point(atMetres: 0).x.isFinite && map.point(atMetres: 0).y.isFinite)
        #expect(map.way.pieces(upTo: 300).isEmpty)
        #expect(MapRules.breaches(map).isEmpty)
        #expect(MapCourse.route([], runMetres: 0, activity: .running, isWhole: false) == nil)
    }
}

@Suite("How far round the map")
struct MapProgressTests {
    @Test func progressPastTheEnd() {
        let planned = MapCourse.paintedRoad(lapMetres: 5_000, repeats: false).progress(metres: 5_300)
        #expect(planned == MapProgress(marker: 5_000, inked: 0...5_000, lap: 1))
        let laps = MapCourse.paintedRoad(lapMetres: 5_000, repeats: true)
        #expect(laps.progress(metres: 5_000) == MapProgress(marker: 5_000, inked: 0...5_000, lap: 1))
        #expect(laps.progress(metres: 5_300) == MapProgress(marker: 300, inked: 0...300, lap: 2))
        #expect(laps.progress(metres: -1) == MapProgress(marker: 0, inked: 0...0, lap: 1))
    }

    @Test func aLapIsThePlanOrTheUsual() {
        #expect(MapLap.metres(activity: .running, planned: 6_000) == 6_000)
        #expect(MapLap.metres(activity: .running, planned: nil) == 5_000)
        #expect(MapLap.metres(activity: .rowing, planned: nil) == 2_000)
        #expect(MapLap.metres(activity: .cycling, planned: 0) == 20_000)
    }
}
