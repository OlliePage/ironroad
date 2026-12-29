import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// Where the pets are in the approved picture of the road, all the way through
/// the first region. `WorldSceneTests` holds the same rule for what stands by it.
@Suite("The pet in the picture")
struct PetPictureTests {
    enum Animal: String, CaseIterable { case fox, deer, tortoise }

    /// A pet, and the outermost of its body in everything it does.
    private struct Seen {
        let rig: PetRig
        /// The points of it that can be the highest in the picture, in its own frame.
        let top: [SIMD3<Double>]
        /// Those that can be the lowest.
        let bottom: [SIMD3<Double>]
    }

    private static let world = Result { try VistaWorld(region: .lowlands) }
    private static let pets = Result {
        try Dictionary(uniqueKeysWithValues: Animal.allCases.map { ($0, try seen($0)) })
    }
    private static let feet = Result { try traveller() }

    // MARK: The rules

    @Test("Nothing of a pet is between the camera and the traveller, on any leg", arguments: Animal.allCases)
    func neverInTheWay(_ animal: Animal) throws {
        let (world, pet, feet) = (try Self.world.get(), try #require(try Self.pets.get()[animal]), try Self.feet.get())
        var least = (points: Double.infinity, alongMM: 0)
        for alongMM in Self.places(world.route) {
            let view = try Self.view(world, alongMM)
            let theirs = try #require(try world.lie(alongMM: alongMM))
            let behind = try world.petsDistance(pet.rig, behindMM: alongMM)
            let lie = try #require(try world.petsPlace(atMM: alongMM - Int((behind * 1_000).rounded())))
            let lowest = try #require(feet.map { view.down(theirs.point($0)) }.max())
            let highest = try #require(pet.top.map { view.down(lie.point($0)) }.min())
            let points = (highest - lowest) * PetPicture.points
            if points < least.points { least = (points, alongMM) }
        }
        #expect(least.points >= 6, "\(least.points) points at \(least.alongMM)")
    }

    @Test("A pet never jumps or turns back, and sets no foot in what stands at a stop", arguments: Animal.allCases)
    func theWayItGoes(_ animal: Animal) throws {
        let (world, rig) = (try Self.world.get(), try #require(try Self.pets.get()[animal]).rig)
        for stop in 0...world.route.lastStop {
            let middle = world.route.alongMM(stop: stop)
            let things = try Self.things(world, stop)
            var last: SIMD3<Double>?
            for alongMM in stride(from: max(0, middle - 6_000), through: min(world.route.lengthMM, middle + 7_000), by: 100) {
                let behind = try world.petsDistance(rig, behindMM: alongMM)
                let lie = try #require(try world.petsPlace(atMM: alongMM - Int((behind * 1_000).rounded())))
                let here = SIMD3<Double>(lie.position)
                if let last {
                    let step = here - last
                    #expect(step.dot(lie.way) > 0, "at \(alongMM)")
                    #expect(step.long < 0.2, "at \(alongMM)")
                }
                last = here
                for thing in things {
                    let at = lie.local(SIMD3<Double>(thing.position.metres))
                    for leg in rig.legs {
                        let ahead = max(0, abs(at.z - leg.paw.z - leg.middle) - rig.halfStep)
                        let apart = SIMD2(at.x - leg.paw.x, ahead)
                        let long = (apart * apart).sum().squareRoot()
                        // The tortoise just fits between a camp's fire and its bedroll.
                        #expect(long > Double(thing.radiusMM) / 1_000 - 0.01, "\(thing.id) at \(alongMM)")
                    }
                }
            }
        }
    }

    @Test("On a walk the tortoise falls behind, at one stride and a half a second. It is never out of the picture, and it arrives")
    func tortoise() throws {
        let (world, pet) = (try Self.world.get(), try #require(try Self.pets.get()[.tortoise]))
        let pace = try #require(pet.rig.pace)
        #expect(abs(pace / pet.rig.stride - 1.5) < 0.001)
        for stop in 1...world.route.lastStop {
            let walk = try #require(VistaWalk(
                fromMM: world.route.alongMM(stop: stop - 1), toMM: world.route.alongMM(stop: stop)))
            var trail = PetTrail()
            var (furthest, arrived) = (0.0, false)
            var last: SIMD3<Double>?
            for frame in 0...Int((walk.seconds + 6) * 20) {
                let time = Double(frame) / 20
                if let cut = walk.cutSeconds, time >= cut, time - 0.05 < cut { (trail, last) = (PetTrail(), nil) }
                let alongMM = walk.moment(at: time).alongMM
                let place = try trail.advance(behindMM: alongMM, seconds: 0.05, in: world, rig: pet.rig)
                let lie = try #require(place)
                let here = SIMD3<Double>(lie.position)
                if let last { #expect((here - last).long < pace * 0.05 * 1.2, "it runs") }
                last = here
                let view = try Self.view(world, alongMM)
                let lowest = try #require(pet.bottom.map { view.down(lie.point($0)) }.max())
                #expect(lowest * PetPicture.points < 609 / 2, "\(stop), \(time) s")
                furthest = max(furthest, trail.late)
                arrived = trail.late == 0
            }
            #expect(furthest > 1.5 && arrived, "\(stop): \(furthest) m")
        }
    }

    // MARK: Places and views

    /// Every two metres of the road, and every quarter of one round a stop.
    private static func places(_ route: VistaRoute) -> [Int] {
        let stops = (0...route.lastStop).flatMap { stop -> [Int] in
            let middle = route.alongMM(stop: stop)
            return Array(stride(from: middle - 8_000, through: middle + 8_000, by: 250))
        }
        let all = Array(stride(from: 0, through: route.lengthMM, by: 2_000)) + stops
        return all.filter { (0...route.lengthMM).contains($0) }
    }

    private static func view(_ world: VistaWorld, _ alongMM: Int) throws -> PetPicture {
        let place = world.route.place(alongMM: alongMM)
        return PetPicture(try world.composer.camera(leg: place.leg, sMM: place.sMM))
    }

    /// What stands at a stop when it can be walked past: no monster, and no boss.
    private static func things(_ world: VistaWorld, _ stop: Int) throws -> [WorldThing] {
        let place = world.route.place(alongMM: world.route.alongMM(stop: stop))
        let leg = try #require(world.composer.region.legs.first { $0.id == place.leg })
        let scene = try world.composer.scene(leg: place.leg, sMM: place.sMM, day: 20_000, hour: 12)
        let name = (stop == 0 ? leg.from : leg.to) + "/"
        let shut: Set<WorldThing.Kind> = [.monster, .boss, .sentry]
        return scene.things.filter { $0.id.hasPrefix(name) && !shut.contains($0.kind) }
    }

    // MARK: Outlines

    /// The corners that can be outermost, whichever way each joint is turned.
    private static func corners(
        _ parts: [TravellerFigureMesh.Part]
    ) -> [(at: SIMD3<Float>, joints: SIMD4<UInt16>, weights: SIMD4<Float>)] {
        let steps: [Float] = [-1, 0, 1]
        var ways: [SIMD3<Float>] = []
        for x in steps { for y in steps { for z in steps { ways.append(SIMD3(x, y, z)) } } }
        return parts.flatMap { part -> [(at: SIMD3<Float>, joints: SIMD4<UInt16>, weights: SIMD4<Float>)] in
            let owned = Dictionary(grouping: part.positions.indices) { corner -> UInt16 in
                let weights = part.weights[corner]
                let most = (0..<4).max { weights[$0] < weights[$1] } ?? 0
                return part.joints[corner][most]
            }
            let outer = owned.values.flatMap { own in
                ways.compactMap { way in own.max { (part.positions[$0] * way).sum() < (part.positions[$1] * way).sum() } }
            }
            return Set(outer).map { (part.positions[$0], part.joints[$0], part.weights[$0]) }
        }
    }

    /// Those of a cloud of points that are highest (or lowest) in a picture taken
    /// from up to forty degrees to either side, on any slope of the road.
    private static func outermost(_ points: [SIMD3<Double>], isHighest: Bool) -> [SIMD3<Double>] {
        [25.0, 30, 35, 40, 45].flatMap { tilt -> [SIMD3<Double>] in
            [-40.0, -20, 0, 20, 40].compactMap { aside -> SIMD3<Double>? in
                let (e, a) = (tilt * .pi / 180, aside * .pi / 180)
                let up = SIMD3<Double>(sin(a) * sin(e), cos(e), cos(a) * sin(e))
                return isHighest ? points.max { $0.dot(up) < $1.dot(up) } : points.min { $0.dot(up) < $1.dot(up) }
            }
        }
    }

    /// A pet through a walk at its longest steps, a stand, and every camp and rise.
    private static func seen(_ animal: Animal) throws -> Seen {
        let file = TravellerModels.root.appendingPathComponent("assets/pets/\(animal.rawValue).glb")
        let pet = try PetBody(Data(contentsOf: file), manner: PetModels.manners[animal.rawValue] ?? PetManner())
        let outer = corners(pet.parts), world = try Self.world.get()
        let walk = try #require(VistaWalk(fromMM: 50_000, toMM: 56_000))
        var (motion, points) = (PetMotion(), [SIMD3<Double>]())
        // It lives through this once: seconds, and the camp it is in.
        let days: [(seconds: Double, camp: CampState)] = [
            (walk.seconds + 9, .standing), (3, .seated), (6, .standing), (3, .camped), (6, .standing),
        ]
        var time = 0.0
        for day in days {
            for frame in 0..<Int(day.seconds * 30) {
                time += 1.0 / 30
                let lie = try #require(try world.petsPlace(atMM: walk.moment(at: time).alongMM))
                let pose = motion.advance(.init(seconds: 1.0 / 30, place: lie, camp: day.camp), rig: pet.rig)
                guard frame % 3 == 0 else { continue }
                let stance = pet.rig.stance(pose)
                points += outer.map { stance.carry($0.at, joints: $0.joints, weights: $0.weights) }
            }
        }
        return Seen(rig: pet.rig, top: outermost(points, isHighest: true), bottom: outermost(points, isHighest: false))
    }

    /// The lowest of the traveller, light and heavy, in and out of iron, with
    /// what they carry: walking, standing about, and in every camp.
    private static func traveller() throws -> [SIMD3<Double>] {
        let wardrobe = try TravellerModels.wardrobe.get()
        let rig = wardrobe.rig
        var points: [SIMD3<Double>] = []
        for (level, body) in [(1, "tunic_linen"), (99, "cuirass_iron")] {
            let channels = AvatarChannels(levels: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) }))
            let dress = TravellerDress(channels: channels, worn: ["body": body, "weapon": "spear_ash"])
            let figure = try wardrobe.figure(dress)
            let outer = corners(figure.soft)
            for movement in ["walk"] + CampState.allCases.map(\.idleClip) {
                let shown = TravellerCamp.shows(movement, frame: 0, of: try rig.frames(in: movement))
                // The camp's own things lie on the ground round them.
                let held = figure.carried.filter { shown.contains($0.key) || $0.key == "weapon" && movement == "walk" }
                    .filter { !["fire", "bedroll", "pack_ground"].contains($0.key) }
                for frame in stride(from: 0, to: try rig.frames(in: movement), by: movement == "walk" ? 1 : 6) {
                    let stance = rig.stance(try rig.pose(movement, frame: Double(frame), loops: true, build: dress.build))
                    points += outer.map { stance.carry($0.at, joints: $0.joints, weights: $0.weights) }
                    for thing in held.values {
                        points += thing.parts.flatMap(\.positions).map { stance.carry(SIMD3<Double>($0), with: thing.joint) }
                    }
                }
            }
        }
        return outermost(points, isHighest: false)
    }
}
