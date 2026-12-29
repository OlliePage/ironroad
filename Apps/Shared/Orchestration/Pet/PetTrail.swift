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

    /// Metres a second, every second: how it slows down as it arrives.
    private static let easing = 1.0

    /// The next picture has nothing to do with the last: it has caught up unseen.
    mutating func startAfresh() { (reached, late) = (nil, 0) }

    /// Where it is while the traveller is at a place on the road, or on the way
    /// through the region that they took.
    mutating func advance(
        behindMM alongMM: Int, on way: VistaRoute? = nil, seconds: Double, in world: VistaWorld, rig: PetRig
    ) throws -> VistaLie? {
        let behind = try world.petsDistance(rig, behindMM: alongMM, on: way)
        let place = Double(alongMM) / 1_000 - behind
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

extension VistaRoute {
    /// How far to the left of the middle of the road a pet goes, in metres (§8.8).
    /// At a stop things stand on both sides, a camp's fire and bedroll nearest,
    /// and there it goes in between them.
    func petsSide(atMM alongMM: Int) -> Double {
        let past = Double(alongMM - self.alongMM(stop: nearestStop(alongMM: alongMM))) / 1_000
        let out = past < 0 ? -0.6 - past : past - 2
        return -0.05 + 0.40 * PetPosture.eased(out / 2.6)
    }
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
    nonisolated func petsDistance(_ rig: PetRig, behindMM alongMM: Int, on way: VistaRoute? = nil) throws -> Double {
        let place = (way ?? route).place(alongMM: alongMM)
        // The camera looks six metres on, and past a fork that is on the way they took.
        let ahead = (way ?? route).place(alongMM: alongMM + 6_000).leg
        let camera = try composer.camera(leg: place.leg, sMM: place.sMM, onward: ahead == place.leg ? nil : ahead)
        let picture = PetPicture(camera)
        let road = try [alongMM, alongMM - 300, alongMM + 300].map { try middle(atMM: $0, on: way) }
        guard let theirs = VistaLie(position: road[0], before: road[1], after: road[2]) else { return Self.nearest }
        let least = picture.down(theirs.point(SIMD3(0, 0, -PetPicture.toes))) + PetPicture.gap
        var metres = 2.0
        // A metre along the road is about six hundredths of `down`, so each
        // round leaves less than a fifth of what was wrong.
        for _ in 0..<4 {
            guard let lie = try petsPlace(atMM: alongMM - Int((metres * 1_000).rounded()), on: way) else { break }
            let short = least - picture.down(lie.point(rig.crown))
            metres = max(Self.nearest, metres + short / 0.06)
        }
        return metres
    }

    /// A pet's lie when it has got so far along the road. It faces the way it
    /// goes. Before the road begins the ground goes straight on, and is level.
    nonisolated func petsPlace(atMM alongMM: Int, on way: VistaRoute? = nil) throws -> VistaLie? {
        let steps = [alongMM - 300, alongMM, alongMM + 300]
        let road = try steps.map { try middle(atMM: $0, on: way) }
        let after = alongMM < 0 ? try middle(atMM: 300, on: way) : road[2]
        guard let lane = VistaLie(position: road[1], before: road[0], after: after) else { return nil }
        let ahead = SIMD3<Float>(-lane.left.z, 0, lane.left.x)
        let path = zip(steps, road).map { step, point -> SIMD3<Float> in
            let side = Float((way ?? route).petsSide(atMM: step)), short = Float(min(0, step)) / 1_000
            return point + lane.left * side + ahead * short
        }
        return VistaLie(position: path[1], before: path[0], after: path[2])
    }

    /// The middle of the road as drawn, and either end of it past that end.
    private nonisolated func middle(atMM alongMM: Int, on way: VistaRoute?) throws -> SIMD3<Float> {
        let place = (way ?? route).place(alongMM: alongMM)
        return try composer.traveller(leg: place.leg, sMM: place.sMM).position.metres
    }
}
