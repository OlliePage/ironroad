import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("How the traveller holds themself through a fight")
struct TravellerPosturesTests {
    /// Slight and grown, lean and not.
    private static let builds = [(0, 0), (1000, 0), (0, 1000), (500, 500)].map { mass, lean in
        TravellerBuild(AvatarChannels(massUpper: mass, massLower: mass, lean: lean, bearing: mass, weathering: 0, prayer: 0))
    }

    private static func moment(
        _ from: FightPosture, _ to: FightPosture, _ part: Double, leaving: FightMoment.Leaving? = nil
    ) -> FightMoment {
        FightMoment(
            seconds: 0, traveller: FightPlace(), bearing: FightMoment.Bearing(from: from, to: to, part: part), leaving: leaving,
            opponent: FightPlace(), nudge: .zero, closeness: 1, splashes: [])
    }

    /// Where every joint is, by name, with somebody holding still.
    private func held(_ posture: FightPosture, _ build: TravellerBuild) throws -> [String: SIMD3<Double>] {
        try places(Self.moment(posture, posture, 1), build)
    }

    private func places(_ moment: FightMoment, _ build: TravellerBuild, at seconds: Double = 0.7) throws -> [String: SIMD3<Double>] {
        let rig = try TravellerModels.wardrobe.get().rig
        let stance = rig.stance(try rig.fighting(moment, at: seconds, build: build))
        return Dictionary(uniqueKeysWithValues: zip(rig.joints.map(\.name), stance.places))
    }

    @Test("On guard in a fight is on guard as it always was")
    func onGuard() throws {
        let rig = try TravellerModels.wardrobe.get().rig
        for build in Self.builds {
            let was = rig.stance(try rig.guarding(at: 1.1, build: build)).places
            let now = rig.stance(try rig.fighting(Self.moment(.guarding, .guarding, 1), at: 1.1, build: build)).places
            for (one, other) in zip(was, now) { #expect(one.apart(from: other) < 0.02) }
        }
    }

    @Test("Some part of them is always on the ground, and none of them is under it", arguments: FightPosture.allCases)
    func onTheGround(_ to: FightPosture) throws {
        let body = ["hips", "spine_01", "spine_02", "spine_03", "head", "hand_L", "hand_R", "lower_leg_L", "lower_leg_R",
                    "foot_L", "foot_R", "toes_L", "toes_R", "lower_arm_L", "lower_arm_R"]
        for build in Self.builds {
            for from in [FightPosture.guarding, .jolted, .kneeling, .fleeing] {
                for part in stride(from: 0.0, through: 1, by: 0.25) {
                    let places = try places(Self.moment(from, to, part), build)
                    let heights = body.compactMap { places[$0]?.y }
                    let lowest = try #require(heights.min())
                    #expect(lowest > 0 && lowest < 0.16, "\(from) to \(to), \(part)")
                }
            }
        }
    }

    @Test("Each reads for what it is")
    func reads() throws {
        for build in Self.builds {
            func place(_ joint: String, _ posture: FightPosture) throws -> SIMD3<Double> {
                try #require(try held(posture, build)[joint])
            }
            // The weapon goes back over the shoulder, and then well out ahead of them.
            #expect(try place("hand_R", .drawn).y > place("head", .drawn).y)
            #expect(try place("hand_R", .drawn).z < 0)
            // On its way there, a lighter blow is told from the heavy one.
            #expect(try place("hand_R", .readied).y > place("hand_R", .guarding).y + 0.1)
            #expect(try place("hand_R", .readied).y < place("hand_R", .drawn).y - 0.1)
            #expect(try place("hand_R", .struck).z > 0.3)
            #expect(try place("toes_L", .struck).z - place("toes_R", .struck).z > 0.6)
            // The left arm is up in front of them.
            #expect(try place("hand_L", .braced).z > 0.4)
            #expect(try place("head", .jolted).z < 0)
            // On their knees, and then flat, at full length, with the head on the ground.
            #expect(try place("lower_leg_L", .kneeling).y < 0.15 && place("lower_leg_R", .kneeling).y < 0.15)
            #expect(try place("head", .kneeling).y < 1.3)
            #expect(try place("head", .down).y < 0.3 && place("hips", .down).y < 0.3)
            #expect(try place("head", .down).apart(from: place("toes_L", .down)) > 1.2)
            // Higher than anything else there is.
            #expect(try place("hand_R", .raised).y > place("head", .raised).y + 0.3)
            // Away, one foot and then the other in front.
            let one = try place("toes_L", .fleeing).z - place("toes_R", .fleeing).z
            let other = try place("toes_L", .fleeingOn).z - place("toes_R", .fleeingOn).z
            #expect(one * other < 0)
        }
    }

    @Test("Whoever has the body on the other side does what the opponent does, and is cut short as the opponent was")
    func opposite() throws {
        let build = Self.builds[3]
        let rig = try TravellerModels.wardrobe.get().rig
        var moment = Self.moment(
            .guarding, .down, 1,
            leaving: FightMoment.Leaving(bearing: .guarding, part: 0, opponentBearing: FightMoment.Bearing(from: .guarding, to: .raised, part: 1)))
        moment.opponentBearing = FightMoment.Bearing(from: .guarding, to: .struck, part: 1)
        func places(_ moment: FightMoment) throws -> [SIMD3<Double>] {
            rig.stance(try rig.fighting(moment, as: .enemy, at: 0.7, build: build)).places
        }
        func same(_ posture: FightPosture, _ places: [SIMD3<Double>]) throws -> Bool {
            let held = FightMoment.Bearing(from: posture, to: posture, part: 1)
            let alone = rig.stance(try rig.holding(held, at: 0.7, build: build)).places
            return zip(places, alone).allSatisfy { $0.apart(from: $1) < 1e-6 }
        }
        #expect(try same(.raised, places(moment)))
        var after = Self.moment(.guarding, .down, 1)
        after.opponentBearing = moment.opponentBearing
        #expect(try same(.struck, places(after)))
    }

    @Test("Cut short, they go on from the posture they were in")
    func cut() throws {
        let build = Self.builds[0]
        let striking = FightMoment.Bearing(from: .drawn, to: .struck, part: 0.5)
        let before = try places(Self.moment(.drawn, .struck, 0.5), build)
        let after = try places(Self.moment(.guarding, .drawn, 0, leaving: FightMoment.Leaving(bearing: striking, part: 0)), build)
        for (joint, place) in before { #expect(try #require(after[joint]).apart(from: place) < 1e-6) }
        let gone = try places(Self.moment(.guarding, .drawn, 0, leaving: FightMoment.Leaving(bearing: striking, part: 1)), build)
        let guarding = try held(.guarding, build)
        for (joint, place) in guarding { #expect(try #require(gone[joint]).apart(from: place) < 1e-6) }
    }
}
