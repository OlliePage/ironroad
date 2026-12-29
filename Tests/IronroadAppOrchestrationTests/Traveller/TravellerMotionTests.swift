import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("What the traveller does on the road")
struct TravellerMotionTests {
    private let build = TravellerBuild(
        AvatarChannels(massUpper: 400, massLower: 300, lean: 300, bearing: 500, weathering: 0, prayer: 0))

    /// Runs a motion on, sixty frames to the second.
    private func run(
        _ motion: inout TravellerMotion, seconds: Double, rig: TravellerRig, speed: Double = 0, from stepped: Double = 0,
        camp: CampState = .standing, wind: SIMD2<Double> = .zero, each: (TravellerPose) -> Void = { _ in }
    ) throws {
        for frame in 1...Int(seconds * 60) {
            let moment = TravellerMotion.Moment(
                seconds: 1.0 / 60, stepped: stepped + speed * Double(frame) / 60, speed: speed, camp: camp, wind: wind)
            each(try motion.advance(moment, rig: rig, build: build))
        }
    }

    @Test("Camp is made and broken as the bake shows it, frame by frame")
    func camp() throws {
        let bake = try TravellerModels.bake.get()
        #expect(bake.camp.count == 17)
        for (movement, seen) in bake.camp {
            let frames = try #require(bake.movements[movement])
            for frame in 0..<frames {
                let theirs = try #require(seen.last { $0.from <= frame }).seen
                #expect(TravellerCamp.shows(movement, frame: frame, of: frames) == Set(theirs), "\(movement) \(frame)")
            }
        }
    }

    @Test("The steps are read off the road: one stride of it is one turn of the walk, at any pace")
    func steps() throws {
        let rig = try TravellerModels.wardrobe.get().rig
        let metresToAStride = rig.stride(build)
        for speed in [0.6, 1.2, 1.8] {
            var motion = TravellerMotion()
            for metres in stride(from: 0.0, to: metresToAStride * 3, by: 0.1) {
                _ = try motion.advance(.init(seconds: 1.0 / 60, stepped: metres, speed: speed), rig: rig, build: build)
                #expect(motion.movement == "walk")
                let turns = motion.frame / 32
                #expect(abs(turns - (metres / metresToAStride).truncatingRemainder(dividingBy: 1)) < 1e-6)
            }
        }
        // Stopped, they stand; and the next step goes on from where the last one was.
        var motion = TravellerMotion()
        try run(&motion, seconds: 1, rig: rig, speed: 1.2)
        let step = motion.frame
        try run(&motion, seconds: 1, rig: rig)
        #expect(motion.movement == "idle_stand")
        try run(&motion, seconds: 1.0 / 60, rig: rig, speed: 1.2, from: 1.2)
        #expect(motion.frame > step && motion.frame < step + 1)
    }

    @Test("A standing foot keeps its place on the road, whatever the build")
    func plantedFeet() throws {
        let rig = try TravellerModels.wardrobe.get().rig
        for (upper, lower, lean) in [(0, 0, 0), (1000, 1000, 0), (0, 0, 1000), (400, 300, 300)] {
            let build = TravellerBuild(
                AvatarChannels(massUpper: upper, massLower: lower, lean: lean, bearing: 500, weathering: 0, prayer: 0))
            for (foot, contact) in [("foot_L", 0), ("foot_R", 16)] {
                let joint = try #require(rig.number(of: foot))
                // Half the walk, frame by frame and between the frames.
                let onRoad = try stride(from: 0.0, through: 16, by: 0.5).map { passed in
                    let pose = try rig.pose("walk", frame: Double(contact) + passed, loops: true, build: build)
                    return rig.stance(pose).places[joint].z + rig.stride(build) * passed / 32
                }
                #expect(try #require(onRoad.max()) - #require(onRoad.min()) < 0.005, "\(foot) \(upper) \(lower) \(lean)")
            }
        }
    }

    @Test("Arms swing against the legs and the head looks down the road; a spear is carried upright")
    func upperBody() throws {
        let rig = try TravellerModels.wardrobe.get().rig
        for (upper, lower, lean) in [(0, 0, 0), (1000, 1000, 0), (0, 0, 1000), (400, 300, 300)] {
            let build = TravellerBuild(
                AvatarChannels(massUpper: upper, massLower: lower, lean: lean, bearing: 1000, weathering: 0, prayer: 0))
            func place(_ joint: String, _ frame: Double, carrying: Bool = false) throws -> SIMD3<Double> {
                let pose = try rig.pose("walk", frame: frame, loops: true, build: build, carrying: carrying)
                return rig.stance(pose).places[try #require(rig.number(of: joint))]
            }
            for (side, contact) in [("L", 0.0), ("R", 16.0)] {
                // Behind as their own foot comes down ahead, and in front half a walk later.
                let swing = try place("hand_\(side)", contact + 16).z - place("hand_\(side)", contact).z
                #expect(swing > 0.08 && swing < 0.45, "\(side) \(upper) \(lower) \(lean)")
            }
            let carried = try place("hand_R", 0, carrying: true).z - place("hand_R", 16, carrying: true).z
            #expect(abs(carried) < 0.08)
            let head = try #require(rig.number(of: "head")), hand = try #require(rig.number(of: "hand_R"))
            for frame in stride(from: 0.0, to: 32, by: 4) {
                let stance = rig.stance(try rig.pose("walk", frame: frame, loops: true, build: build, carrying: true))
                #expect(stance.turns[head].turning(SIMD3(0, 0, 1)).z > 0.999)
                #expect(stance.turns[hand].turning(SIMD3(0, 1, 0)).y > 0.97)
            }
        }
    }

    @Test("Nothing jumps between one movement and the next")
    func smooth() throws {
        let rig = try TravellerModels.wardrobe.get().rig
        let hand = try #require(rig.number(of: "hand_R"))
        var motion = TravellerMotion()
        var last: SIMD3<Double>?
        var jump = 0.0
        let watch: (TravellerPose) -> Void = { pose in
            let place = rig.stance(pose).places[hand]
            if let last { jump = max(jump, place.apart(from: last)) }
            last = place
        }
        try run(&motion, seconds: 1, rig: rig, each: watch)
        try run(&motion, seconds: 2, rig: rig, speed: 1.2, each: watch)
        #expect(motion.movement == "walk")
        try run(&motion, seconds: 25, rig: rig, each: watch)
        try run(&motion, seconds: 12, rig: rig, camp: .fire, each: watch)
        #expect(motion.movement == "idle_fire")
        try run(&motion, seconds: 5, rig: rig, camp: .standing, each: watch)
        #expect(motion.movement == "idle_stand")
        #expect(jump < 0.1)
    }

    @Test("Kept waiting they shift about, then stand again")
    func fidget() throws {
        let rig = try TravellerModels.wardrobe.get().rig
        var motion = TravellerMotion()
        var seen: [String] = []
        for _ in 0..<60 {
            try run(&motion, seconds: 1, rig: rig)
            if seen.last != motion.movement { seen.append(motion.movement) }
        }
        #expect(seen == ["idle_stand", "idle_restless", "idle_stand", "idle_restless", "idle_stand"])
    }

    @Test("Camp is made in order, one thing at a time, and the way back up is one movement")
    func making() throws {
        let rig = try TravellerModels.wardrobe.get().rig
        var motion = TravellerMotion()
        func movements(to camp: CampState) throws -> [String] {
            var seen = [motion.movement]
            for _ in 0..<(20 * 60) {
                try run(&motion, seconds: 1.0 / 60, rig: rig, camp: camp)
                if seen.last != motion.movement { seen.append(motion.movement) }
            }
            return seen
        }
        #expect(try movements(to: .camped).prefix(6) == ["idle_stand", "sit_down", "unpack", "light_fire", "make_camp", "idle_camped"])
        #expect(try motion.shows(rig) == ["pack_ground", "fire", "bedroll"])
        #expect(!motion.isUp)
        #expect(try movements(to: .standing).prefix(3) == ["idle_camped", "rise_camped", "idle_stand"])
        #expect(try motion.shows(rig) == ["pack_worn", "weapon", "shield"])
        #expect(motion.isUp)
        #expect(try movements(to: .restless).last == "idle_restless")
    }

    @Test("On guard they stand on the ground with their arms and legs clear of the body, whatever their build")
    func onGuard() throws {
        let rig = try TravellerModels.wardrobe.get().rig
        for (mass, lean) in [(0, 0), (1000, 0), (0, 1000), (500, 500)] {
            let build = TravellerBuild(
                AvatarChannels(massUpper: mass, massLower: mass, lean: lean, bearing: mass, weathering: 0, prayer: 0))
            var heads: [Double] = []
            for seconds in stride(from: 0.0, to: 4, by: 0.37) {
                let stance = rig.stance(try rig.guarding(at: seconds, build: build))
                func place(_ joint: String) throws -> SIMD3<Double> { stance.places[try #require(rig.number(of: joint))] }
                let toes = try [place("toes_L"), place("toes_R")]
                let resting = rig.joints[try #require(rig.number(of: "toes_L"))].rest.y
                #expect(abs(min(toes[0].y, toes[1].y) - resting) < 1e-9)
                // Neither foot floats.
                #expect(abs(toes[0].y - toes[1].y) < 0.02)
                #expect(toes[0].x - toes[1].x > 0.6)
                #expect(try place("hand_L").x > 0.4)
                #expect(try place("hand_R").x < -0.5)
                heads.append(try place("head").y)
            }
            // They breathe, and do not bob.
            #expect(try #require(heads.max()) - #require(heads.min()) < 0.02)
        }
    }

    @Test("A cape hangs still in still air, trails a walk, leans with the wind, and bears any gale")
    func cape() throws {
        func hang(speed: Double, wind: SIMD2<Double>, seconds: Double = 6) -> [TravellerCape] {
            var cape = TravellerCape()
            return (1...Int(seconds * 60)).map { frame in
                cape.advance(.init(seconds: 1.0 / 60, speed: speed, wind: wind), cycle: (Double(frame) / 64).truncatingRemainder(dividingBy: 1))
                return cape
            }
        }
        let still = try #require(hang(speed: 0, wind: .zero).last)
        #expect(abs(still.swing) < 0.01 && abs(still.sway) < 0.01)
        let walking = hang(speed: 1.2, wind: .zero).suffix(120).map(\.swing)
        #expect(walking.reduce(0, +) / 120 > 6)
        #expect(try #require(walking.max()) - #require(walking.min()) > 1)
        #expect(try #require(hang(speed: 0, wind: SIMD2(4, 0)).last).sway > 3)
        // Seen from behind, a wind in the face lifts it.
        #expect(try #require(hang(speed: 0, wind: SIMD2(0, -4)).last).swing > 3)
        for wind in [SIMD2(40.0, 0), SIMD2(-40, 0), SIMD2(0, 40), SIMD2(0, -40)] {
            for cape in hang(speed: 1.8, wind: wind) {
                #expect(TravellerCape.swings.contains(cape.swing) && TravellerCape.sways.contains(cape.sway))
            }
        }
        // The first link swings away behind, not into the legs.
        let link = try #require(hang(speed: 1.2, wind: .zero).last).link
        #expect(link.turning(SIMD3(0, -1, 0)).z < 0)
    }
}
