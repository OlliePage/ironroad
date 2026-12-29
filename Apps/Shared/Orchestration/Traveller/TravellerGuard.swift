import Foundation

/// How the traveller stands in a fight. The outline carries nearly everything
/// there (decision 37), so the arms are clear of the body, the legs are apart
/// and the weapon is held away: every shoulder and calf shows.
extension TravellerRig {
    /// Laid over the breathing of `idle_stand`. Joint by joint, in degrees:
    /// about their left-right axis, then the upright one, then the one ahead.
    private static let onGuard: [String: SIMD3<Double>] = [
        "spine_01": SIMD3(5, 0, 0), "spine_02": SIMD3(5, -6, 0), "spine_03": SIMD3(0, -8, 0), "head": SIMD3(-8, -14, 0),
        "upper_leg_L": SIMD3(-16, 0, 17), "lower_leg_L": SIMD3(20, 0, 0), "foot_L": SIMD3(-4, 0, -17),
        "upper_leg_R": SIMD3(6, 0, -15), "lower_leg_R": SIMD3(16, 0, 0), "foot_R": SIMD3(-22, 0, 15),
        "upper_arm_L": SIMD3(-6, 0, -14), "lower_arm_L": SIMD3(-34, 0, 0),
        "upper_arm_R": SIMD3(-10, 0, 10), "lower_arm_R": SIMD3(-44, 0, 0), "hand_R": SIMD3(84, 0, 0),
    ]

    /// On guard, so many seconds into a fight.
    func guarding(at seconds: Double, build: TravellerBuild) throws -> TravellerPose {
        var pose = try pose("idle_stand", frame: seconds * TravellerModel.Movement.framesPerSecond, loops: true, build: build)
        for (name, degrees) in Self.onGuard {
            guard let joint = number(of: name) else { continue }
            let across = TravellerTurn(about: SIMD3(1, 0, 0), degrees: degrees.x)
            let around = TravellerTurn(about: SIMD3(0, 1, 0), degrees: degrees.y)
            let aside = TravellerTurn(about: SIMD3(0, 0, 1), degrees: degrees.z)
            pose.turns[joint] = (aside * around * across * pose.turns[joint]).tidied
        }
        // Knees bend and feet part, so the hips come down until they stand on the ground again.
        let toes = ["toes_L", "toes_R"].compactMap { number(of: $0) }
        let stance = stance(pose)
        let above = toes.map { stance.places[$0].y - joints[$0].rest.y }.min() ?? 0
        pose.hips.y -= above
        return pose
    }
}
