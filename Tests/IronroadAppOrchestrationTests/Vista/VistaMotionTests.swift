import Foundation
import Testing

@testable import IronroadAppOrchestration
@testable import IronroadCore

/// The walk as it is shown (wd-journey-view): the feet keep a true pace, the
/// traveller stops exactly where the server put them, and nothing here can
/// take them anywhere else.
@Suite("Vista walk")
struct VistaWalkTests {
    private func walk(_ metres: Double) throws -> VistaWalk {
        try #require(VistaWalk(fromMM: 5_000, toMM: 5_000 + Int(metres * 1000)))
    }

    @Test("A walk begins and ends on the millimetre", arguments: [0.2, 0.6, 3, 12, 12.001, 96, 180])
    func walkKeepsItsEnds(metres: Double) throws {
        let walk = try walk(metres)
        #expect(walk.moment(at: 0).alongMM == walk.fromMM)
        #expect(walk.moment(at: walk.seconds).alongMM == walk.toMM)
        #expect(walk.moment(at: walk.seconds + 9).alongMM == walk.toMM)
        #expect(walk.moment(at: walk.seconds).metresPerSecond == 0)
        #expect(walk.moment(at: walk.seconds).veil == 0)
    }

    @Test("The feet cover the ground they are seen to cover, never faster than a walk", arguments: [0.4, 3, 12, 96])
    func feetNeverSlide(metres: Double) throws {
        let walk = try walk(metres)
        let frame = 1.0 / 60
        var before = walk.moment(at: 0)
        for tick in 1...Int(walk.seconds / frame) {
            let now = walk.moment(at: Double(tick) * frame)
            #expect(now.alongMM >= before.alongMM)
            let stepped = now.steppedMetres - before.steppedMetres
            #expect(stepped >= 0 && stepped <= VistaWalk.pace * frame + 1e-9)
            // The one jump happens in the dark; at every other moment road and feet agree.
            let moved = Double(now.alongMM - before.alongMM) / 1000
            #expect(abs(moved - stepped) < 0.002 || now.veil > 0.98)
            before = now
        }
    }

    @Test("A leg of any length is over in under ten seconds")
    func longLegIsShort() throws {
        #expect(try walk(180).seconds < 10)
        #expect(try walk(180).seconds == walk(96).seconds)
        #expect(try walk(180).resumesAtMM == 5_000 + 180_000 - 5_000)
    }

    @Test("Nobody walks backwards or on the spot")
    func noWalkBack() {
        #expect(VistaWalk(fromMM: 10, toMM: 10) == nil)
        #expect(VistaWalk(fromMM: 10, toMM: 9) == nil)
    }

    private func settle(_ travel: inout VistaTravel, ready: Bool = true, seconds: Double = 30) {
        for _ in 0..<Int(seconds * 30) { travel.advance(seconds: 1.0 / 30, farEndIsReady: ready) }
    }

    @Test("Hearing the same place again does not walk there again")
    func samePlaceTwice() {
        var travel = VistaTravel(standingAtMM: 0)
        #expect(travel.go(toMM: 0) == false && travel.walk == nil)
        travel.go(toMM: 100_000)
        settle(&travel, seconds: 2)
        let halfway = travel
        travel.go(toMM: 100_000)
        #expect(travel == halfway)
        settle(&travel)
        travel.go(toMM: 100_000)
        #expect(travel.walk == nil && travel.moment.alongMM == 100_000)
    }

    @Test("A place confirmed further on while the first steps are shown only lengthens the walk")
    func walkGoesFurther() {
        var travel = VistaTravel(standingAtMM: 0)
        travel.go(toMM: 100_000)
        settle(&travel, seconds: 1)
        let before = travel.moment
        #expect(travel.go(toMM: 200_000) == false)
        #expect(travel.moment == before)
        settle(&travel)
        #expect(travel.moment.alongMM == 200_000)
    }

    @Test("A fall is not walked: the traveller is simply back at the fire")
    func fallIsACut() {
        var travel = VistaTravel(standingAtMM: 300_000)
        #expect(travel.go(toMM: 100_000) == true)
        #expect(travel.walk == nil && travel.moment.alongMM == 100_000 && travel.moment.veil == 0)
    }

    @Test("The picture waits in the dark until the far end can be drawn")
    func waitsForTheFarEnd() {
        var travel = VistaTravel(standingAtMM: 0)
        travel.go(toMM: 150_000)
        settle(&travel, ready: false)
        #expect(travel.moment.veil > 0.99)
        #expect(travel.moment.alongMM <= 4_001)
        #expect(travel.advance(seconds: 1.0 / 30, farEndIsReady: true) == true)
        #expect(travel.moment.alongMM >= 145_000)
        settle(&travel)
        #expect(travel.walk == nil && travel.moment.alongMM == 150_000)
    }

    @Test("Hurrying lands in the same place, and the next walk's feet go on from there")
    func hurry() {
        var (slow, quick) = (VistaTravel(standingAtMM: 0), VistaTravel(standingAtMM: 0))
        slow.go(toMM: 90_000)
        quick.go(toMM: 90_000)
        settle(&slow)
        #expect(quick.hurry() == true)
        #expect(quick == slow)
        #expect(quick.hurry() == false)
        #expect(abs(quick.moment.steppedMetres - 9) < 1e-9)
    }

    @Test("A long pause between frames cannot overshoot")
    func longFrame() {
        var travel = VistaTravel(standingAtMM: 0)
        travel.go(toMM: 90_000)
        travel.advance(seconds: 4_000, farEndIsReady: true)
        #expect(travel.walk == nil && travel.moment.alongMM == 90_000)
    }
}

@Suite("Vista camera")
struct VistaCameraTests {
    private func camera(_ x: Int, _ z: Int) -> WorldCamera {
        WorldCamera(eye: WorldPoint(x, 6_500, z - 10_000), aim: WorldPoint(x, 1_000, z), verticalFOVMDeg: 45_000)
    }

    @Test("The camera comes to the same place at any frame rate")
    func frameRateDoesNotMatter() {
        func after(frames: Int) -> VistaFollow {
            var follow = VistaFollow(at: camera(0, 0))
            for _ in 0..<frames { follow.advance(to: camera(400, 300), seconds: 0.5 / Float(frames)) }
            return follow
        }
        let (slow, quick) = (after(frames: 15), after(frames: 60))
        let gap = slow.eye - quick.eye
        #expect((gap * gap).sum().squareRoot() < 0.001)
        #expect(slow.eye.x > 0.3 && slow.eye.x < 0.4)
    }

    @Test("It never passes the traveller and never falls far behind")
    func neverOvershoots() {
        var follow = VistaFollow(at: camera(0, 0))
        var before = follow.eye.z
        for tick in 1...300 {
            // A walk of 1.2 m a second, then a stand.
            let z = Int(min(Double(tick) / 60, 3) * 1_200)
            follow.advance(to: camera(0, z), seconds: 1.0 / 60)
            let target = Float(z - 10_000) / 1000
            #expect(follow.eye.z <= target + 0.001 && follow.eye.z >= target - VistaFollow.slack - 0.001)
            #expect(follow.eye.z >= before - 0.0001)
            before = follow.eye.z
        }
        #expect(abs(follow.eye.z - (3.6 - 10)) < 0.01)
    }

    @Test("What the camera looks at is the middle of the picture, and left is left")
    func lens() throws {
        let lens = VistaLens(eye: SIMD3(0, 6, -10), aim: SIMD3(0, 0, 0), verticalFOVDegrees: 45)
        let middle = try #require(lens.spot(of: .zero, aspect: 0.6))
        #expect(abs(middle.across - 0.5) < 0.0001 && abs(middle.down - 0.5) < 0.0001)
        #expect(abs(middle.depth - Float(136).squareRoot()) < 0.001)
        // The contract's +X is the traveller's left, and so is the picture's.
        #expect(try #require(lens.spot(of: SIMD3(1, 0, 0), aspect: 0.6)).across < 0.5)
        #expect(try #require(lens.spot(of: SIMD3(0, 1, 0), aspect: 0.6)).down < 0.5)
        #expect(lens.spot(of: SIMD3(0, 6, -20), aspect: 0.6) == nil)
    }
}

/// A stop of the journey is a place in the generated world.
@Suite("Vista route")
struct VistaRouteTests {
    @Test("The journey's own region: a road for each of its legs, and its stops in the journey's order")
    func lowlands() throws {
        let route = try #require(VistaRoute(region: .lowlands))
        #expect(route.lastStop == WorldMapRegion.lowlands.legCount - 1)
        for stop in 1...route.lastStop {
            let leg = route.place(alongMM: route.alongMM(stop: stop)).leg
            #expect(WorldRegion.lowlands.legs.first { $0.id == leg }?.to == WorldMapRegion.lowlands.node(atLegIndex: stop)?.id)
        }
    }

    private func route(seed: UInt64) throws -> (WorldRegion, VistaRoute) {
        let region = try WorldGenerator.generate(seed: seed, levels: Array(repeating: 40, count: 15))
        return (region, try #require(VistaRoute(region: region)))
    }

    @Test("Every stop is the end of the road that led to it", arguments: [1, 7, 42, 99] as [UInt64])
    func stopsAreRoadEnds(seed: UInt64) throws {
        let (region, route) = try route(seed: seed)
        #expect(route.alongMM(stop: 0) == 0)
        #expect(route.place(alongMM: 0).sMM == 0)
        for stop in 1...route.lastStop {
            let place = route.place(alongMM: route.alongMM(stop: stop))
            let leg = try #require(region.legs.first { $0.id == place.leg })
            #expect(place.sMM == leg.arcMM)
            #expect(route.alongMM(stop: stop) > route.alongMM(stop: stop - 1))
        }
        let end = route.place(alongMM: route.lengthMM)
        #expect(region.legs.first { $0.id == end.leg }?.to == region.boss?.node)
    }

    @Test("A place just past a stop is on the road that leaves it, and nowhere is off the road")
    func placesBetween() throws {
        let (region, route) = try route(seed: 42)
        let first = route.place(alongMM: route.alongMM(stop: 1))
        let next = route.place(alongMM: route.alongMM(stop: 1) + 1)
        let from = region.legs.first { $0.id == next.leg }?.from
        #expect(from == region.legs.first { $0.id == first.leg }?.to && next.sMM == 1)
        #expect(route.place(alongMM: -5) == route.place(alongMM: 0))
        #expect(route.place(alongMM: .max) == route.place(alongMM: route.lengthMM))
        #expect(route.alongMM(stop: 900) == route.lengthMM && route.alongMM(stop: -1) == 0)
    }

    @Test("Where the road forks it goes by the way that was taken, and by the main road until one is")
    func forks() throws {
        var seen = 0
        for seed in 1...12 as ClosedRange<UInt64> {
            let (region, main) = try route(seed: seed)
            for fork in region.legs.filter({ leg in leg.kind == "road" && region.nodes.contains { $0.id == leg.to && $0.lane != 0 && $0.lane != region.nodes.first { $0.id == leg.from }?.lane } }) {
                seen += 1
                let at = try #require(region.nodes.first { $0.id == fork.from }).depth
                let taken = try #require(VistaRoute(region: region, by: [fork.to]))
                #expect(taken.lastStop == main.lastStop && taken.alongMM(stop: at) == main.alongMM(stop: at))
                // The ground behind is the same, and the look ahead from the fork is down the way taken.
                let (here, was) = (taken.place(alongMM: taken.alongMM(stop: at)), main.place(alongMM: main.alongMM(stop: at)))
                #expect(here.leg == was.leg && here.onward == fork.id && was.onward != fork.id)
                #expect(taken.place(alongMM: taken.alongMM(stop: at) + 1).leg == fork.id)
                let states = taken.states(VistaStops(reached: at + 1)).map(\.node)
                #expect(states[at + 1] == fork.to && states.last == region.boss?.node)
            }
        }
        #expect(seen > 0)
    }
}
