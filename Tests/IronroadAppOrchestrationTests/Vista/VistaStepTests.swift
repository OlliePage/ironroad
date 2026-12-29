import Foundation
import Testing

@testable import IronroadAppOrchestration
@testable import IronroadCore

/// The marks on the road and what they claim (VS-03).
@Suite("Vista steps")
struct VistaStepTests {
    private static let world = Result { try VistaWorld(region: .lowlands) }
    private func route() throws -> VistaRoute { try Self.world.get().route }

    private func marks(at stop: Int, _ purse: VistaPurse?) throws -> [Int: VistaMark] {
        let route = try route()
        let steps = VistaSteps.around(alongMM: route.alongMM(stop: stop), on: route, purse)
        #expect(Set(steps.map(\.stop)).count == steps.count, "one mark to a leg")
        return Dictionary(uniqueKeysWithValues: steps.map { ($0.stop, $0.mark) })
    }

    @Test("With two Move Points at one a leg, two marks are lit and the third is not")
    func approvedPicture() throws {
        let marks = try marks(at: 4, VistaPurse(stop: 4, balance: 2, price: 1, reach: 2))
        #expect(marks == [2: .travelled, 3: .travelled, 4: .underfoot, 5: .affordable, 6: .affordable, 7: .beyond])
    }

    @Test("A dearer road lights fewer marks: the server's count is used, never the balance")
    func dearerRoad() throws {
        let purse = VistaPurse(JourneyStatePayload(
            balance: 5, position: 0, regionID: "lowlands", spendable: 1, movePointsPerLeg: 3), sentFor: nil)
        #expect(try marks(at: 0, purse) == [0: .underfoot, 1: .affordable, 2: .beyond, 3: .beyond])
        #expect(purse.priceTag == "3 MP" && purse.priceLine == "3 MP / STEP")
    }

    @Test("With nothing in hand, or less than nothing, no mark is lit", arguments: [0, -4])
    func nothingInHand(balance: Int) throws {
        let purse = VistaPurse(stop: 2, balance: balance, price: 1, reach: balance)
        #expect(try marks(at: 2, purse).filter { $0.key > 2 }.allSatisfy { $0.value == .beyond })
    }

    @Test("Before the server has been heard from, nothing is said about the road ahead")
    func noWord() throws {
        #expect(try marks(at: 3, nil) == [1: .travelled, 2: .travelled, 3: .underfoot])
        #expect(VistaPurse(stop: 0, balance: 3, price: nil, reach: 3).priceTag == nil)
    }

    @Test("A walk asked for and not answered is neither walked nor to be had, and has no price")
    func pending() throws {
        let purse = VistaPurse(stop: 3, balance: 3, price: 1, reach: 3, sentFor: 5)
        #expect(try marks(at: 3, purse).filter { $0.key > 3 } == [4: .pending, 5: .pending, 6: .affordable])
        let route = try route()
        #expect(VistaSteps.priced(VistaSteps.around(alongMM: route.alongMM(stop: 3), on: route, purse)) == nil)
        // Paid for and still being walked: the server is ahead of the picture.
        let paid = VistaPurse(stop: 5, balance: 1, price: 1, reach: 1)
        #expect(try marks(at: 3, paid).filter { $0.key > 3 } == [4: .pending, 5: .pending, 6: .affordable])
    }

    /// `wd-shortcuts`: at 4 Move Points a leg, three legs for 5.
    @Test("An open short cut lights the stop at its end, though not those it goes round", arguments: [54, 60])
    func byAShortcut(best: Int) throws {
        let gate = JourneyRegionPayload.Shortcut(
            id: "rope", fromLeg: 2, toLeg: 5, cost: 5, skill: .back, level: 60, bestLevel: best)
        let purse = VistaPurse(stop: 2, balance: 6, price: 4, reach: 1, shortcuts: [gate])
        #expect(try marks(at: 2, purse).filter { $0.key > 2 }
            == [3: .affordable, 4: .beyond, 5: best == 60 ? .affordable : .beyond])
    }

    @Test("No mark is laid past a fork until a way has been chosen", arguments: [(2, [3]), (3, [])] as [(Int, [Int])])
    func atAFork(stop: Int, ahead: [Int]) throws {
        let purse = VistaPurse(stop: stop, balance: 90, price: 1, reach: 90, fork: 3)
        #expect(try marks(at: stop, purse).keys.filter { $0 > stop }.sorted() == ahead)
        #expect(VistaPurse(try JourneyWalkTests.journeyAtAFork(at: stop).0, sentFor: nil).fork == 3)
        #expect(VistaPurse(try JourneyWalkTests.journeyAtAFork(at: 4).0, sentFor: nil).fork == 7)
    }

    @Test("Every lit mark can be walked to, and there is none past the boss")
    func ends() throws {
        let last = try route().lastStop
        let rich = VistaPurse(stop: last, balance: 90, price: 1, reach: 90)
        #expect(try marks(at: last, rich).keys.max() == last)
        for stop in 0..<last {
            let purse = VistaPurse(stop: stop, balance: 90, price: 1, reach: 90)
            let state = JourneyStatePayload(balance: 90, position: stop, regionID: "lowlands", spendable: 90, movePointsPerLeg: 1)
            for (marked, mark) in try marks(at: stop, purse) where marked > stop {
                #expect(mark == .affordable)
                let node = try #require(WorldMapRegion.lowlands.node(atLegIndex: marked))
                guard case .walk = JourneyWalkPlanner.decide(tapped: node, state: state, region: .lowlands) else {
                    Issue.record("\(marked) is lit at \(stop) and cannot be walked to")
                    continue
                }
            }
        }
    }

    @Test("The marks are on the road, clear of each other, and all in the picture at every stop")
    func places() throws {
        let world = try Self.world.get()
        let aspect = Float(WorldViewport.approved.width) / Float(WorldViewport.approved.height)
        for stop in 0...world.route.lastStop {
            let place = world.route.place(alongMM: world.route.alongMM(stop: stop))
            let camera = try world.composer.camera(leg: place.leg, sMM: place.sMM)
            let lens = VistaLens(
                eye: camera.eye.metres, aim: camera.aim.metres, verticalFOVDegrees: Float(camera.verticalFOVMDeg) / 1000)
            let steps = VistaSteps.around(
                alongMM: world.route.alongMM(stop: stop), on: world.route,
                VistaPurse(stop: stop, balance: 1, price: 1, reach: 1)).sorted { $0.stop < $1.stop }
            for (near, far) in zip(steps, steps.dropFirst()) { #expect(far.alongMM - near.alongMM >= 1_500) }
            for step in steps {
                let lie = try #require(try world.lie(alongMM: step.alongMM))
                #expect(lie.up.y > 0.9, "a road too steep to stand on at \(step.alongMM)")
                let spot = lens.spot(of: lie.position, aspect: aspect)
                #expect(spot?.isInPicture == true, "\(step.mark) for \(step.stop) is out of sight from \(stop)")
            }
        }
    }

    @Test("No mark is drawn past the stop it stands for, however short the legs")
    func shortLeg() throws {
        let region = try WorldGenerator.road(
            id: "short", name: "Short", seed: 5, biome: "lowland_moor", boss: "anvil", legMetres: 60,
            stops: [("a", "waypoint", "A"), ("b", "campfire", "B"), ("c", "boss", "C")])
        let route = try #require(VistaRoute(region: region))
        let steps = VistaSteps.around(
            alongMM: route.alongMM(stop: 1), on: route, VistaPurse(stop: 1, balance: 1, price: 1, reach: 1))
        #expect(steps.count == 3)
        for step in steps where step.stop > 1 { #expect(step.alongMM <= route.alongMM(stop: step.stop)) }
        for step in steps where step.stop < 1 { #expect(step.alongMM >= route.alongMM(stop: step.stop)) }
    }

    @Test("A touch means the nearest mark ahead, and one far from any means none")
    func touch() {
        let steps = [
            VistaStep(stop: 3, mark: .travelled, alongMM: 0), VistaStep(stop: 4, mark: .underfoot, alongMM: 1),
            VistaStep(stop: 5, mark: .affordable, alongMM: 2), VistaStep(stop: 6, mark: .beyond, alongMM: 3),
            VistaStep(stop: 7, mark: .affordable, alongMM: 4),
        ]
        func touched(_ x: Float, _ y: Float) -> Int? {
            VistaSteps.touched(SIMD2(x, y), steps) { $0.stop == 7 ? nil : SIMD2(200, Float(700 - 100 * $0.stop)) }
        }
        #expect(touched(200, 200) == 5)
        #expect(touched(210, 118) == 6)
        #expect(touched(200, 390) == nil, "the marks behind and underfoot are not walked to")
        #expect(touched(20, 200) == nil)
    }

    @Test("Every mark has a shape of its own, faces out all round, sits in the ground and is cheap")
    func shapes() throws {
        var outlines: [Set<SIMD3<Float>>] = []
        for mark in VistaMark.allCases {
            let mesh = VistaMeshData.mark(mark)
            for corners in stride(from: 0, to: mesh.indices.count, by: 3) {
                let corner = (0..<3).map { mesh.vertices[Int(mesh.indices[corners + $0])] }
                let (a, b) = (corner[1].position - corner[0].position, corner[2].position - corner[0].position)
                let out = SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
                #expect((out * corner[0].normal).sum() > 0 && out.y >= -1e-6, "\(mark) has a face turned in or down")
            }
            let bounds = try #require(mesh.bounds)
            #expect(bounds.low.y < -0.05 && bounds.high.y > 0 && bounds.high.y <= Float(VistaMark.heightMM) / 1000)
            let limit = try #require(VistaMeshRegister.triangleLimit(asset: mark.asset))
            #expect(mesh.triangles <= limit, "\(mark): \(mesh.triangles)")
            outlines.append(Set(mesh.vertices.map(\.position)))
        }
        #expect(Set(outlines).count == VistaMark.allCases.count)
    }
}

/// A walk that is paid for once is walked once (VS-04): the journey's own
/// answers, carried through to where the traveller is shown.
@Suite("Vista spends")
struct VistaSpendTests {
    private final class Store: JourneyPendingSpendStore {
        var pendingSpend: JourneyPendingSpend?
        var untoldWalk: JourneyUntoldWalk?
        var toldLostFight: Int64?
    }
    private struct Unreachable: Error {}

    private let before = JourneyStatePayload(
        balance: 3, position: 2, regionID: "lowlands", spendable: 3, lastSpendOrdinal: 4, movePointsPerLeg: 1)

    private func spend(
        to stop: Int, _ store: Store, _ send: (JourneySpendRequest) async throws -> JourneySpendReply
    ) async throws -> JourneySpendOutcome {
        let node = try #require(WorldMapRegion.lowlands.node(atLegIndex: stop))
        return await JourneySpender.walk(
            JourneyWalkPlan(fromLeg: 2, destination: node, cost: stop - 2), state: before, region: .lowlands,
            store: store, send: send, read: { throw Unreachable() })
    }

    /// Shows each stop the outcome walks through, as the phone does, and
    /// answers how many walks were begun and where the traveller ends.
    private func shown(_ outcome: JourneySpendOutcome) throws -> (walks: Int, endsAtMM: Int) {
        let route = try VistaWorld(region: .lowlands).route
        var travel = VistaTravel(standingAtMM: route.alongMM(stop: 2))
        var walks = 0
        let steps: [JourneyArrivalStep] = switch outcome {
        case .walked(_, let steps), .alreadySettled(_, _, let steps): steps
        default: []
        }
        for step in steps {
            let wasStill = travel.walk == nil
            travel.go(toMM: route.alongMM(stop: step.leg))
            if wasStill, travel.walk != nil { walks += 1 }
            for _ in 0..<36 { travel.advance(seconds: 1.0 / 60, farEndIsReady: true) }
        }
        for _ in 0..<1_200 { travel.advance(seconds: 1.0 / 60, farEndIsReady: true) }
        return (walks, travel.moment.alongMM)
    }

    @Test("Three legs paid for together are one walk to the last of them")
    func oneWalk() async throws {
        let outcome = try await spend(to: 5, Store()) { request in
            .spent(JourneySpendResponsePayload(
                balance: 0, position: request.toLeg, regionID: "lowlands", spendable: 0,
                respawnLeg: nil, nodeKind: "waypoint",
                arrivals: (3...5).map { JourneyArrivalPayload(leg: $0, kind: "waypoint") }))
        }
        let shown = try shown(outcome)
        let end = try VistaWorld(region: .lowlands).route.alongMM(stop: 5)
        #expect(shown.walks == 1 && shown.endsAtMM == end)
    }

    @Test("A walk refused, or not answered, moves nobody")
    func nobodyMoves() async throws {
        let stood = try VistaWorld(region: .lowlands).route.alongMM(stop: 2)
        for reply in [JourneySpendReply.refused, .insufficientMovePoints] {
            let shown = try shown(await spend(to: 3, Store()) { _ in reply })
            #expect(shown.walks == 0 && shown.endsAtMM == stood)
        }
        let store = Store()
        let shown = try shown(await spend(to: 4, store) { _ in throw Unreachable() })
        #expect(shown.walks == 0 && shown.endsAtMM == stood)
        // Its marks stay waiting until a read settles it, then go one way or the other.
        #expect(JourneySpendOrdinal.awaited(store.pendingSpend, in: before) == 4)
        let landed = JourneyStatePayload(
            balance: 1, position: 4, regionID: "lowlands", spendable: 1, lastSpendOrdinal: 5, movePointsPerLeg: 1)
        #expect(JourneySpendOrdinal.awaited(store.pendingSpend, in: landed) == nil)
        #expect(JourneySpendOrdinal.awaited(nil, in: before) == nil)
    }
}
