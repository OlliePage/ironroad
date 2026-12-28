import Foundation
import Testing
@testable import IronroadCore

@Suite("Following a known route")
struct RouteFollowerTests {
    /// A square of 500 metres a side, from its corner.
    private static let square = walk([(0, 0), (500, 0), (500, 500), (0, 500), (0, 0)])

    /// A place every ten metres.
    private static func walk(_ corners: [(Double, Double)]) -> [(Double, Double)] {
        var line = [corners[0]]
        for (a, b) in zip(corners, corners.dropFirst()) {
            let parts = max(1, Int(hypot(b.0 - a.0, b.1 - a.1) / 10))
            for part in 1...parts {
                let share = Double(part) / Double(parts)
                line.append((a.0 + (b.0 - a.0) * share, a.1 + (b.1 - a.1) * share))
            }
        }
        return line
    }

    private static func follow(_ run: [(Double, Double)], along known: [(Double, Double)]) throws -> [RouteFollower.State] {
        let course = try #require(MapRoutes.course(MapRoutes.fixes(known)))
        var follower = RouteFollower(known: course)
        return MapRoutes.fixes(run).map { follower.take($0) }
    }

    private static func metres(_ state: RouteFollower.State?) -> Double? {
        guard case .following(let metres) = state else { return nil }
        return metres
    }

    @Test func followsAfterTwoHundredMetres() throws {
        let states = try Self.follow(Self.square.map { ($0.0, $0.1 + 8) }, along: Self.square)
        #expect(states[15] == .deciding)
        let along = try #require(Self.metres(states[60]))
        #expect(abs(along - 600) < 30)
    }

    @Test func reverseIsANewRoute() throws {
        #expect(try Self.follow(Self.square.reversed(), along: Self.square).last == .newRoute)
    }

    @Test func farStartIsANewRoute() throws {
        #expect(try Self.follow(Self.square.map { ($0.0, $0.1 - 150) }, along: Self.square)[0] == .newRoute)
    }

    /// 130 metres off and back at once: for under thirty seconds of it the route is more than a hundred metres away.
    @Test func aWrongTurnForTwentySecondsStillFollows() throws {
        let run = Self.walk([(0, 0), (300, 0), (300, -130), (300, 0), (500, 0), (500, 300)])
        let states = try Self.follow(run, along: Self.square)
        #expect(!states.contains(.newRoute))
        let along = try #require(Self.metres(states.last))
        #expect(abs(along - 800) < 30)
    }

    @Test func leavingIsForGood() throws {
        let run = Self.walk([(0, 0), (300, 0), (300, -400), (300, 0), (500, 0)])
        #expect(try Self.follow(run, along: Self.square).last == .newRoute)
    }

    @Test func outAndBackKeepsToItsLeg() throws {
        let known = Self.walk([(0, 0), (1_000, 0), (0, 0)])
        let states = try Self.follow(known, along: known)
        for (index, wanted) in [(80, 800.0), (120, 1_200.0), (170, 1_700.0)] {
            let along = try #require(Self.metres(states[index]))
            #expect(abs(along - wanted) < 30)
        }
    }
}
