import Foundation

/// The traveller's joints, and every movement they know.
struct TravellerRig: Sendable {
    let joints: [TravellerModel.Joint]
    let sockets: [String: TravellerModel.Socket]
    /// Where each joint is from its parent at rest.
    let reach: [SIMD3<Double>]
    private let numbers: [String: Int]
    private let hips: Int
    private let movements: [String: TravellerModel.Movement]

    enum Fault: Error, Equatable { case differentBody, noMovement(String) }

    init(body: TravellerModel, movements: TravellerModel) throws {
        guard body.joints.map(\.name) == movements.joints.map(\.name),
              let hips = body.joints.firstIndex(where: { $0.name == "hips" })
        else { throw Fault.differentBody }
        for name in ["walk", "walk_heavy", "walk_light"] {
            guard let frames = movements.movements[name]?.frames, frames == movements.movements["walk"]?.frames else {
                throw Fault.noMovement(name)
            }
        }
        joints = body.joints
        reach = joints.map { joint in joint.rest - (joint.parent.map { body.joints[$0].rest } ?? .zero) }
        sockets = Dictionary(uniqueKeysWithValues: body.sockets.map { ($0.name, $0) })
        numbers = Dictionary(uniqueKeysWithValues: body.joints.enumerated().map { ($1.name, $0) })
        self.hips = hips
        self.movements = movements.movements
    }

    func number(of joint: String) -> Int? { numbers[joint] }

    /// How long a movement lasts, in frames.
    func frames(in movement: String) throws -> Int {
        guard let movement = movements[movement] else { throw Fault.noMovement(movement) }
        return movement.frames
    }

    /// How far two steps take a body of this build along the road, in metres.
    /// The feet slide if the walk is played at any other rate.
    func stride(_ build: TravellerBuild) -> Double {
        func metres(_ name: String) -> Double { movements[name]?.stride ?? 0 }
        let (heavy, light) = build.gait
        return metres("walk") + heavy * (metres("walk_heavy") - metres("walk")) + light * (metres("walk_light") - metres("walk"))
    }

    // MARK: A moment of a movement

    /// How a body of this build holds itself at a moment of a movement, on the
    /// spot: the road goes by underneath it. A movement that comes round
    /// (`loops`) runs on past its last frame into its first; any other holds it.
    /// Someone `carrying` a weapon does not swing it as they walk.
    func pose(
        _ name: String, frame: Double, loops: Bool, build: TravellerBuild, carrying: Bool = false
    ) throws -> TravellerPose {
        let count = try frames(in: name)
        let last = Double(count)
        let at = loops ? frame - (frame / last).rounded(.down) * last : min(max(frame, 0), last - 1)
        let first = min(Int(at), count - 1)
        let part = at - Double(first)
        let pose = self.pose(name, first, build, carrying)
        guard part > 0 else { return pose }
        return pose.towards(self.pose(name, loops ? (first + 1) % count : min(first + 1, count - 1), build, carrying), part)
    }

    /// The arm that holds a weapon on the walk (§8.3): the forearm ahead and
    /// down, and the weapon nearly upright. In degrees about the traveller's
    /// left-right axis, then the upright one, then the one ahead.
    private static let carrying: [String: TravellerTurn] = [
        "upper_arm_R": SIMD3<Double>(0, 0, 12), "lower_arm_R": SIMD3<Double>(-3, 62, 17), "hand_R": SIMD3<Double>(29, 26, 7),
    ].mapValues { degrees in
        let across = TravellerTurn(about: SIMD3(1, 0, 0), degrees: degrees.x)
        let around = TravellerTurn(about: SIMD3(0, 1, 0), degrees: degrees.y)
        let aside = TravellerTurn(about: SIMD3(0, 0, 1), degrees: degrees.z)
        return aside * around * across
    }

    private func pose(_ name: String, _ frame: Int, _ build: TravellerBuild, _ carrying: Bool) -> TravellerPose {
        let (heavy, light) = build.gait
        let turns = joints.map { joint -> TravellerTurn in
            if name == "walk", carrying, let held = Self.carrying[joint.name] {
                return (held * build.carriage(of: joint.name)).tidied
            }
            let plain = self.turn(name, joint.name, frame)
            var turn = plain
            if name == "walk" {
                // The one walk is three, mixed by what the body weighs.
                for (variant, share) in [("walk_heavy", heavy), ("walk_light", light)] {
                    let change = (plain.inverse * self.turn(variant, joint.name, frame)).tidied
                    turn = turn * TravellerTurn.straight.towards(change, share)
                }
            }
            return (turn * build.carriage(of: joint.name)).tidied
        }
        var hips = moved(name, frame)
        if name == "walk" {
            hips += (moved("walk_heavy", frame) - moved("walk", frame)) * heavy
            hips += (moved("walk_light", frame) - moved("walk", frame)) * light
        }
        return TravellerPose(turns: turns, hips: hips)
    }

    private func moved(_ movement: String, _ frame: Int) -> SIMD3<Double> {
        let hips = movements[movement]?.hips ?? []
        return hips.isEmpty ? .zero : hips[frame]
    }

    private func turn(_ movement: String, _ joint: String, _ frame: Int) -> TravellerTurn {
        movements[movement]?.turns[joint]?[frame] ?? .straight
    }

    // MARK: Where that puts everything

    /// How far each joint is from its parent in a pose, in the parent's own frame.
    func offsets(in pose: TravellerPose) -> [SIMD3<Double>] {
        var offsets = reach
        offsets[hips] += pose.hips
        return offsets
    }

    /// Where every joint is, from the ground between the traveller's feet.
    func stance(_ pose: TravellerPose) -> TravellerStance {
        let offsets = self.offsets(in: pose)
        var turns: [TravellerTurn] = []
        var places: [SIMD3<Double>] = []
        for (index, joint) in joints.enumerated() {
            guard let parent = joint.parent else {
                turns.append(pose.turns[index].tidied)
                places.append(offsets[index])
                continue
            }
            turns.append(turns[parent] * pose.turns[index].tidied)
            places.append(places[parent] + turns[parent].turning(offsets[index]))
        }
        return TravellerStance(turns: turns, places: places, rest: joints.map(\.rest))
    }

    /// Where a socket is in a stance.
    func place(of socket: String, in stance: TravellerStance) -> SIMD3<Double>? {
        guard let socket = sockets[socket], let joint = numbers[socket.joint] else { return nil }
        return stance.carry(socket.rest, with: joint)
    }
}

/// How the traveller holds themself: a turn for each joint, and how far the hips
/// are from where they rest.
struct TravellerPose: Sendable, Equatable {
    var turns: [TravellerTurn]
    var hips: SIMD3<Double>

    /// Part of the way into another pose.
    func towards(_ other: TravellerPose, _ part: Double) -> TravellerPose {
        TravellerPose(
            turns: zip(turns, other.turns).map { $0.towards($1, part) }, hips: hips + (other.hips - hips) * part)
    }
}

/// Where a pose puts every joint, in metres.
struct TravellerStance: Sendable, Equatable {
    let turns: [TravellerTurn]
    let places: [SIMD3<Double>]
    let rest: [SIMD3<Double>]

    /// Where a point that rests somewhere goes when it moves with one joint.
    func carry(_ point: SIMD3<Double>, with joint: Int) -> SIMD3<Double> {
        places[joint] + turns[joint].turning(point - rest[joint])
    }

    /// Where a corner of a mesh goes when it moves with four of them. The screen
    /// does this for itself; it is here for the tests and for single points.
    func carry(_ point: SIMD3<Float>, joints: SIMD4<UInt16>, weights: SIMD4<Float>) -> SIMD3<Double> {
        (0..<4).reduce(into: SIMD3<Double>.zero) { sum, at in
            if weights[at] != 0 { sum += carry(SIMD3<Double>(point), with: Int(joints[at])) * Double(weights[at]) }
        }
    }
}
