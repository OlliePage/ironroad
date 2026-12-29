import Foundation
import IronroadCore

/// Where on the road a pet has got to. Its own place is behind the traveller,
/// and most pets are always in it. One with a pace of its own falls behind on a
/// walk, and comes on after them when they stop.
struct PetTrail: Sendable {
    /// How far along the road it is, in metres. Nil before the first picture.
    private var reached: Double?
    /// How far it is behind its own place, in metres.
    private(set) var late = 0.0
    /// Where the traveller was in the last picture, and how far behind them its own place.
    private var last: (alongMM: Int, metres: Double)?

    /// Metres a second, every second: how it slows down as it arrives.
    private static let easing = 1.0

    /// The next picture has nothing to do with the last: it has caught up unseen.
    mutating func startAfresh() { (reached, late, last) = (nil, 0, nil) }

    /// Where it is while the traveller is at a place on the road, or on the way
    /// through the region that they took.
    mutating func advance(
        behindMM alongMM: Int, on way: VistaRoute? = nil, seconds: Double, in world: VistaWorld, rig: PetRig
    ) throws -> VistaLie? {
        // While they stand it is not worked out again: a millimetre either way
        // would set the pet trotting on the spot.
        if last?.alongMM != alongMM {
            last = (alongMM, try world.petsDistance(rig, behindMM: alongMM, on: way, before: last?.metres))
        }
        let place = Double(alongMM) / 1_000 - (last?.metres ?? 0)
        late = 0
        if let reached, let pace = rig.pace, place > reached {
            let left = place - reached
            let step = min(pace, (2 * Self.easing * left).squareRoot()) * max(0, seconds)
            late = max(0, left - step)
        }
        reached = place - late
        return try world.petsPlace(atMM: Int(((place - late) * 1_000).rounded()), on: way)
    }
}

/// The approved picture of the road (AD-025), as far as a pet's place in it
/// goes: how high up in it a point is.
struct PetPicture: Sendable {
    private let eye: SIMD3<Double>
    private let into: SIMD3<Double>
    private let up: SIMD3<Double>

    init(_ camera: WorldCamera) {
        eye = SIMD3<Double>(camera.eye.metres)
        into = (SIMD3<Double>(camera.aim.metres) - eye).unit
        up = (SIMD3<Double>(0, 1, 0) - into * into.y).unit
    }

    /// How far below the middle of the picture a point is, for each metre it is
    /// away from the camera. The approved picture has 836.6 points to one.
    func down(_ point: SIMD3<Double>) -> Double {
        let off = point - eye
        return -off.dot(up) / off.dot(into)
    }

    static let points = 836.6

    /// How far behind the middle of the traveller the ground is to be kept clear,
    /// in metres. The toes that push off are 0.09 behind it on the longest step.
    /// The rest is for boots, and for the camera, which trails a little on a walk.
    static let toes = 0.45
    /// The road that is to be seen between those and the pet: six points.
    static let gap = 6 / points
}

extension VistaWorld {
    /// The nearest that a pet comes behind the traveller (§8.8).
    private static let nearest = 0.90

    /// How far along the road behind the traveller a pet's own place is, in
    /// metres. Nothing may stand between the camera and the traveller, and the
    /// camera looks down on the road from behind them. So a pet is as far back
    /// as it takes for the whole of it to be lower in the picture than their
    /// feet: the taller it is, the further, and further on a road that falls.
    /// Whichever way the road bends, it is then clear of them.
    ///
    /// `before` is what it was a moment ago, which is most of the work done.
    nonisolated func petsDistance(
        _ rig: PetRig, behindMM alongMM: Int, on way: VistaRoute? = nil, before: Double? = nil
    ) throws -> Double {
        let place = (way ?? route).place(alongMM: alongMM)
        let picture = PetPicture(try composer.camera(leg: place.leg, sMM: place.sMM, onward: place.onward))
        guard let theirs = try lie(alongMM: alongMM, on: way) else { return Self.nearest }
        let least = picture.down(theirs.point(SIMD3(0, 0, -PetPicture.toes))) + PetPicture.gap
        var metres = before ?? 2.0
        // A metre along the road is about six hundredths of `down`, so each
        // round leaves less than a fifth of what was wrong.
        for _ in 0..<(before == nil ? 4 : 2) {
            guard let lie = try petsPlace(atMM: alongMM - Int((metres * 1_000).rounded()), on: way) else { break }
            let short = least - picture.down(lie.point(rig.crown))
            metres = max(Self.nearest, metres + short / 0.06)
        }
        return metres
    }

    /// A pet's lie when it has got so far along the road, on the ground as drawn
    /// there. It faces the way it goes, 0.35 m to the left of the middle (§8.8).
    ///
    /// At a stop things stand nearer than that on both sides, by the road that
    /// came in, and the road may bend towards one of them. So there it goes
    /// straight on past them, whatever the road does, and back out afterwards.
    nonisolated func petsPlace(atMM alongMM: Int, on way: VistaRoute? = nil) throws -> VistaLie? {
        let way = way ?? route
        let steps = [alongMM - 300, alongMM, alongMM + 300]
        let road = try steps.map { try point(alongMM: $0, on: way) }
        // Before the road begins the ground goes straight on.
        let after = alongMM < 0 ? try point(alongMM: 300, on: way) : road[2]
        guard let lane = VistaLie(position: road[1], before: road[0], after: after) else { return nil }
        let ahead = SIMD3<Float>(-lane.left.z, 0, lane.left.x)
        let path = try zip(steps, road).map { step, middle -> SIMD3<Float> in
            var place = middle + lane.left * 0.35 + ahead * (Float(min(0, step)) / 1_000)
            let stop = way.nearestStop(alongMM: step)
            let past = Double(step - way.alongMM(stop: stop)) / 1_000
            let out = Float(PetPosture.eased((abs(past) - 0.6) / 2.6))
            if out < 1, let straight = try petsWay(through: stop, of: way, past: Float(past)) {
                place = straight + (place - straight) * out
            }
            let ground = composer.ground(x: Int((place.x * 1_000).rounded()), z: Int((place.z * 1_000).rounded()))
            return SIMD3(place.x, ground.metres.y, place.z)
        }
        return VistaLie(position: path[1], before: path[0], after: path[2])
    }

    /// In between a camp's fire and its bedroll, by the frame that a stop's things
    /// are placed in (§5): 0.05 m to the right of its middle.
    private nonisolated func petsWay(through stop: Int, of way: VistaRoute, past: Float) throws -> SIMD3<Float>? {
        guard let name = way.name(stop: stop), let arrival = composer.arrival(at: name) else { return nil }
        let stage = try composer.traveller(leg: arrival.leg, sMM: arrival.sMM)
        let ahead = SIMD3<Float>(Float(stage.facing.xE6), 0, Float(stage.facing.zE6)) / 1_000_000
        let right = SIMD3<Float>(-ahead.z, 0, ahead.x)
        return stage.position.metres + ahead * past + right * 0.05
    }
}
