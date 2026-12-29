import Foundation
import IronroadCore

/// How the traveller holds themself through a fight, beyond standing on guard
/// (`TravellerGuard.swift`). The outline carries nearly everything there
/// (decision 37), so each of these reads from its outline alone.
extension TravellerRig {
    // Each is laid over the breathing of `idle_stand`, as the guard is. Joint by joint, in
    // degrees: about their left-right axis, then the upright one, then the one ahead.

    /// The weapon back over the right shoulder, the weight on the back foot.
    private static let drawn: [String: SIMD3<Double>] = [
        "spine_01": SIMD3(-4, -8, 0), "spine_02": SIMD3(-4, -14, 0), "spine_03": SIMD3(-4, -14, 0),
        "head": SIMD3(4, 22, 0),
        "upper_leg_L": SIMD3(-22, 0, 17), "lower_leg_L": SIMD3(12, 0, 0), "foot_L": SIMD3(10, 0, -17),
        "upper_leg_R": SIMD3(-4, 0, -15), "lower_leg_R": SIMD3(32, 0, 0), "foot_R": SIMD3(-28, 0, 15),
        "upper_arm_L": SIMD3(-54, 0, -4), "lower_arm_L": SIMD3(-40, 0, 0),
        "shoulder_R": SIMD3(0, 0, -8), "upper_arm_R": SIMD3(-78, 0, -34),
        "lower_arm_R": SIMD3(-104, 0, 0), "hand_R": SIMD3(158, 0, 0),
    ]

    /// A long step in, the arm out straight and the weapon beyond it.
    private static let struck: [String: SIMD3<Double>] = [
        "spine_01": SIMD3(14, 0, 0), "spine_02": SIMD3(12, 2, 0), "spine_03": SIMD3(8, 4, 0),
        "head": SIMD3(-20, -12, 0),
        "upper_leg_L": SIMD3(-46, 0, 13), "lower_leg_L": SIMD3(46, 0, 0), "foot_L": SIMD3(0, 0, -13),
        "upper_leg_R": SIMD3(36, 0, -13), "lower_leg_R": SIMD3(6, 0, 0), "foot_R": SIMD3(-20, 0, 13),
        "upper_arm_L": SIMD3(34, 0, 0), "lower_arm_L": SIMD3(-40, 0, 0),
        "upper_arm_R": SIMD3(-84, 0, 8),
        "lower_arm_R": SIMD3(-8, 0, 0), "hand_R": SIMD3(150, 0, 0),
    ]

    /// Low, behind the left arm and whatever is on it.
    private static let braced: [String: SIMD3<Double>] = [
        "spine_01": SIMD3(12, 0, 0), "spine_02": SIMD3(10, -14, 0), "spine_03": SIMD3(4, -14, 0),
        "head": SIMD3(4, 10, 0),
        "upper_leg_L": SIMD3(-34, 0, 17), "lower_leg_L": SIMD3(44, 0, 0), "foot_L": SIMD3(-10, 0, -17),
        "upper_leg_R": SIMD3(-4, 0, -15), "lower_leg_R": SIMD3(38, 0, 0), "foot_R": SIMD3(-34, 0, 15),
        "upper_arm_L": SIMD3(-84, 0, -14), "lower_arm_L": SIMD3(-84, 0, 0),
        "upper_arm_R": SIMD3(-30, 0, 6),
        "lower_arm_R": SIMD3(-70, 0, 0), "hand_R": SIMD3(60, 0, 0),
    ]

    /// The chest thrown back and both arms out.
    private static let jolted: [String: SIMD3<Double>] = [
        "spine_01": SIMD3(-14, 0, 0), "spine_02": SIMD3(-12, 8, 0), "spine_03": SIMD3(-8, 8, 0),
        "head": SIMD3(-14, 0, 0),
        "upper_leg_L": SIMD3(-34, 0, 17), "lower_leg_L": SIMD3(14, 0, 0), "foot_L": SIMD3(20, 0, -17),
        "upper_leg_R": SIMD3(14, 0, -15), "lower_leg_R": SIMD3(24, 0, 0), "foot_R": SIMD3(-38, 0, 15),
        "upper_arm_L": SIMD3(-36, 0, 26), "lower_arm_L": SIMD3(-24, 0, 0),
        "upper_arm_R": SIMD3(-22, 0, -22),
        "lower_arm_R": SIMD3(-24, 0, 0), "hand_R": SIMD3(84, 0, 0),
    ]

    /// On both knees, the arms hanging.
    private static let kneeling: [String: SIMD3<Double>] = [
        "spine_01": SIMD3(14, 0, 0), "spine_02": SIMD3(16, 0, 0), "spine_03": SIMD3(12, 0, 0),
        "head": SIMD3(30, 0, 0),
        "upper_leg_L": SIMD3(-10, 0, 10), "lower_leg_L": SIMD3(98, 0, 0), "foot_L": SIMD3(82, 0, 0),
        "upper_leg_R": SIMD3(-6, 0, -10), "lower_leg_R": SIMD3(94, 0, 0), "foot_R": SIMD3(82, 0, 0),
        "upper_arm_L": SIMD3(-22, 0, -24), "lower_arm_L": SIMD3(-10, 0, 0),
        "upper_arm_R": SIMD3(-26, 0, 20),
        "lower_arm_R": SIMD3(-14, 0, 0), "hand_R": SIMD3(104, 0, 0),
    ]

    /// Turned about the hips, so that the body lies across its own mark: face down,
    /// the weapon flat on the ground past the hand that held it.
    private static let down: [String: SIMD3<Double>] = [
        "hips": SIMD3(90, -48, 0), "spine_01": SIMD3(-2, 0, 0), "spine_02": SIMD3(-2, 0, 4),
        "spine_03": SIMD3(-2, 0, 6), "head": SIMD3(-6, 50, 0),
        "upper_leg_L": SIMD3(-4, 0, 14), "lower_leg_L": SIMD3(6, 0, 0), "foot_L": SIMD3(70, 0, 0),
        "upper_leg_R": SIMD3(-6, 0, -16), "lower_leg_R": SIMD3(22, 0, 0), "foot_R": SIMD3(64, 0, 0),
        "upper_arm_L": SIMD3(4, 0, -10), "lower_arm_L": SIMD3(6, 0, 10),
        "upper_arm_R": SIMD3(-8, 0, -104),
        "lower_arm_R": SIMD3(-6, 0, -30), "hand_R": SIMD3(-180, 0, -30),
    ]

    /// Standing tall, the weapon straight up.
    private static let raised: [String: SIMD3<Double>] = [
        "spine_01": SIMD3(-4, 0, 0), "spine_02": SIMD3(-5, -4, 0), "spine_03": SIMD3(-5, -4, 0),
        "head": SIMD3(-16, -6, 0),
        "upper_leg_L": SIMD3(-6, 0, 17), "lower_leg_L": SIMD3(4, 0, 0), "foot_L": SIMD3(2, 0, -17),
        "upper_leg_R": SIMD3(0, 0, -17), "lower_leg_R": SIMD3(4, 0, 0), "foot_R": SIMD3(-4, 0, 17),
        "upper_arm_L": SIMD3(-6, 0, 4), "lower_arm_L": SIMD3(-60, 0, 0),
        "shoulder_R": SIMD3(0, 0, -16), "upper_arm_R": SIMD3(-160, 0, -18),
        "lower_arm_R": SIMD3(-10, 0, 0), "hand_R": SIMD3(176, 0, 0),
    ]

    /// Their back to the fight, in the middle of a stride.
    private static let fleeing: [String: SIMD3<Double>] = [
        "hips": SIMD3(16, -150, 0), "spine_01": SIMD3(8, 0, 0), "spine_02": SIMD3(6, 0, 0),
        "spine_03": SIMD3(4, 0, 0), "head": SIMD3(-12, 0, 0),
        "upper_leg_L": SIMD3(-58, 0, 4), "lower_leg_L": SIMD3(64, 0, 0), "foot_L": SIMD3(-6, 0, 0),
        "upper_leg_R": SIMD3(24, 0, -4), "lower_leg_R": SIMD3(40, 0, 0), "foot_R": SIMD3(10, 0, 0),
        "upper_arm_L": SIMD3(34, 0, 4), "lower_arm_L": SIMD3(-80, 0, 0),
        "upper_arm_R": SIMD3(-40, 0, -4),
        "lower_arm_R": SIMD3(-70, 0, 0), "hand_R": SIMD3(80, 0, 0),
    ]

    /// The traveller at one moment of a passage, so many seconds into the fight,
    /// or whoever has their body on the other side of it.
    func fighting(
        _ moment: FightMoment, as fighter: FightActor = .character, at seconds: Double, build: TravellerBuild
    ) throws -> TravellerPose {
        let isTraveller = fighter == .character
        let pose = try holding(isTraveller ? moment.bearing : moment.opponentBearing, at: seconds, build: build)
        guard let leaving = moment.leaving else { return pose }
        let left = try holding(isTraveller ? leaving.bearing : leaving.opponentBearing, at: seconds, build: build)
        return grounded(left.towards(pose, leaving.part))
    }

    /// On the way from one posture into another, or in it.
    func holding(_ bearing: FightMoment.Bearing, at seconds: Double, build: TravellerBuild) throws -> TravellerPose {
        let idle = try pose("idle_stand", frame: seconds * TravellerModel.Movement.framesPerSecond, loops: true, build: build)
        let guarding = try self.guarding(at: seconds, build: build)
        func held(_ posture: FightPosture) -> TravellerPose {
            switch posture {
            case .guarding: guarding
            case .readied: guarding.towards(laid(Self.drawn, over: idle), 0.5)
            case .drawn: laid(Self.drawn, over: idle)
            case .struck: laid(Self.struck, over: idle)
            case .braced: laid(Self.braced, over: idle)
            case .jolted: laid(Self.jolted, over: idle)
            case .kneeling: laid(Self.kneeling, over: idle)
            case .down: laid(Self.down, over: idle)
            case .raised: laid(Self.raised, over: idle)
            case .fleeing: laid(Self.fleeing, over: idle)
            case .fleeingOn: laid(Self.otherWayRound(Self.fleeing), over: idle)
            }
        }
        return grounded(bearing.from == bearing.to || bearing.part >= 1
            ? held(bearing.to) : held(bearing.from).towards(held(bearing.to), bearing.part))
    }

    /// The same with left and right changed over: the other stride of a run.
    private static func otherWayRound(_ posture: [String: SIMD3<Double>]) -> [String: SIMD3<Double>] {
        var other: [String: SIMD3<Double>] = [:]
        for (joint, turn) in posture {
            guard let side = joint.last, joint.hasSuffix("_L") || joint.hasSuffix("_R") else {
                other[joint] = turn
                continue
            }
            other[String(joint.dropLast()) + (side == "L" ? "R" : "L")] = SIMD3(turn.x, -turn.y, -turn.z)
        }
        return other
    }

    private func laid(_ posture: [String: SIMD3<Double>], over idle: TravellerPose) -> TravellerPose {
        var pose = idle
        for (name, degrees) in posture {
            guard let joint = number(of: name) else { continue }
            let across = TravellerTurn(about: SIMD3(1, 0, 0), degrees: degrees.x)
            let around = TravellerTurn(about: SIMD3(0, 1, 0), degrees: degrees.y)
            let aside = TravellerTurn(about: SIMD3(0, 0, 1), degrees: degrees.z)
            pose.turns[joint] = (aside * around * across * pose.turns[joint]).tidied
        }
        return pose
    }

    /// How far under the skin each joint is, for a body that lies on it.
    private static let depths: [String: Double] = [
        "hips": 0.11, "spine_01": 0.11, "spine_02": 0.12, "spine_03": 0.12, "neck": 0.06, "head": 0.10,
        "upper_arm_L": 0.05, "upper_arm_R": 0.05, "lower_arm_L": 0.04, "lower_arm_R": 0.04,
        "hand_L": 0.03, "hand_R": 0.03,
        "upper_leg_L": 0.08, "upper_leg_R": 0.08, "lower_leg_L": 0.055, "lower_leg_R": 0.055,
    ]

    /// Along each sole at rest, in metres ahead of the middle of the body: the
    /// heel, the ball of the foot and the end of the toes.
    private static let soles: [String: [Double]] = [
        "foot_L": [-0.05], "foot_R": [-0.05], "toes_L": [0.14, 0.26], "toes_R": [0.14, 0.26],
    ]

    /// The body moved up or down until the lowest of it is on the ground, be
    /// that a foot, a knee or the whole of their front.
    private func grounded(_ pose: TravellerPose) -> TravellerPose {
        var pose = pose
        pose.hips = .zero
        let stance = stance(pose)
        var lowest = Double.infinity
        for (joint, place) in zip(joints, stance.places) {
            if let depth = Self.depths[joint.name] { lowest = min(lowest, place.y - depth) }
            guard let index = number(of: joint.name), let sole = Self.soles[joint.name] else { continue }
            for along in sole {
                lowest = min(lowest, stance.carry(SIMD3<Double>(joint.rest.x, 0, along), with: index).y)
            }
        }
        if lowest.isFinite { pose.hips.y = -lowest }
        return pose
    }
}
