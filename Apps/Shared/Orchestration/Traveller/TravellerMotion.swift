import Foundation
import IronroadCore

/// What the traveller does from one frame to the next on the road: walks as the
/// road goes by, shifts about when kept waiting, and makes camp when left alone.
struct TravellerMotion: Sendable {
    /// Where things stand at one frame.
    struct Moment: Sendable, Equatable {
        /// Since the frame before.
        var seconds: Double
        /// How far they have walked in all, in metres. The steps are read off it.
        var stepped = 0.0
        /// Metres a second.
        var speed = 0.0
        /// How long the player has been away, as the camp shows it.
        var camp = CampState.standing
        /// Metres a second, as the traveller feels it: to their left, and at their back.
        var wind = SIMD2<Double>.zero
    }

    private(set) var movement: String
    private(set) var frame = 0.0
    /// Movements to do once each, in order, on the way from one camp to another.
    private var ahead: [String] = []
    private var camp: CampState
    private var cape = TravellerCape()
    private var last: TravellerPose?
    /// The pose the last movement stopped in, and how long ago.
    private var leaving: (pose: TravellerPose, since: Double)?

    /// In this camp for some while already, so that nobody sees it made.
    init(in camp: CampState = .standing) {
        self.camp = camp
        movement = camp.idleClip
    }

    /// Whether they are on their feet, and so free to walk on. Getting up from
    /// camp takes a moment, and the road waits for it.
    var isUp: Bool { ["walk", CampState.standing.idleClip, CampState.restless.idleClip].contains(movement) }

    /// One movement runs into the next for this long (§8.2).
    private static let blend = 0.2

    /// Everything in the traveller's hands, on their back or on the ground now.
    func shows(_ rig: TravellerRig) throws -> Set<String> {
        TravellerCamp.shows(movement, frame: Int(frame), of: try rig.frames(in: movement))
    }

    mutating func advance(_ moment: Moment, rig: TravellerRig, build: TravellerBuild) throws -> TravellerPose {
        let before = movement
        let frames = Double(try rig.frames(in: movement))
        if moment.speed > 0.05 {
            movement = "walk"
            ahead = []
            // Whoever is on the road has broken camp.
            camp = .standing
            let cycles = moment.stepped / rig.stride(build)
            frame = (cycles - cycles.rounded(.down)) * Double(try rig.frames(in: "walk"))
        } else {
            frame += moment.seconds * TravellerModel.Movement.framesPerSecond
            if moment.camp != camp {
                // A crossfade is no movement of its own: every change is one here.
                ahead += CampState.campTransitions(from: camp, to: moment.camp).filter { $0 != "crossfade" }
                camp = moment.camp
            }
            if let next = following(frames) {
                movement = next
                frame = 0
                if ahead.first == next { ahead.removeFirst() }
            }
        }

        let loops = movement == "walk" || CampState.allCases.contains { $0.idleClip == movement }
        var pose = try rig.pose(movement, frame: frame, loops: loops, build: build)
        if movement != before, let last { leaving = (last, 0) }
        if let from = leaving {
            let since = from.since + moment.seconds
            leaving = since < Self.blend ? (from.pose, since) : nil
            if since < Self.blend { pose = from.pose.towards(pose, since / Self.blend) }
        }
        last = pose
        cape.advance(moment, cycle: movement == "walk" ? frame / Double(try rig.frames(in: "walk")) : 0)
        for link in ["cape_01", "cape_02", "cape_03"] {
            if let joint = rig.number(of: link) { pose.turns[joint] = cape.link }
        }
        return pose
    }

    /// The movement to change to now, if it is time for another.
    private func following(_ frames: Double) -> String? {
        guard movement == "walk" || CampState.allCases.contains(where: { $0.idleClip == movement }) else {
            // Something done once is finished before anything else begins.
            return frame >= frames - 1 ? ahead.first ?? camp.idleClip : nil
        }
        if let first = ahead.first { return first }
        guard camp == .standing else { return movement == camp.idleClip ? nil : camp.idleClip }
        // Kept standing, they shift about for a while every so often.
        return switch movement {
        case CampState.standing.idleClip: frame >= frames * 4 ? CampState.restless.idleClip : nil
        case CampState.restless.idleClip: frame >= frames ? CampState.standing.idleClip : nil
        default: CampState.standing.idleClip
        }
    }
}

/// The three joints a cape hangs from. It trails behind a walk, lags behind a
/// change of pace and leans with the wind, and never past the angles that every
/// cape is made to bear (§8.7).
struct TravellerCape: Sendable {
    /// Degrees from hanging straight, over all three links: away from the back,
    /// and to the traveller's left.
    private(set) var swing = 0.0
    private(set) var sway = 0.0
    private var rates = SIMD2<Double>.zero
    private var speed = 0.0
    private var clock = 0.0

    static let swings = -3.0...45.0
    static let sways = -20.0...20.0

    var link: TravellerTurn {
        TravellerTurn(about: SIMD3(1, 0, 0), degrees: swing / 3) * TravellerTurn(about: SIMD3(0, 0, 1), degrees: sway / 3)
    }

    /// - Parameter cycle: how far through two steps the walk is, from 0 to 1.
    mutating func advance(_ moment: TravellerMotion.Moment, cycle: Double) {
        let seconds = min(max(moment.seconds, 0), 1.0 / 20)
        guard seconds > 0 else { return }
        clock += seconds
        let pace = min(moment.speed / 1.2, 1.5)
        let quickening = min(max((moment.speed - speed) / seconds, -4), 4)
        speed = moment.speed
        // Wind is never steady.
        let gust = 1 + 0.35 * sin(clock * 1.9) + 0.2 * sin(clock * 4.3)
        // Each foot that lands shakes it; the hips swing it once for both.
        let steps = SIMD2<Double>(4 * sin(cycle * 2 * .pi), 2.5 * sin(cycle * 4 * .pi)) * pace
        let blown = moment.wind * (2.2 * gust)
        let trail: Double = 9 * pace + steps.y + 3 * quickening - blown.y
        let lean: Double = steps.x + blown.x
        let pull: SIMD2<Double> = SIMD2(trail - swing, lean - sway) * 49 - rates * 7
        rates += pull * seconds
        swing += rates.x * seconds
        sway += rates.y * seconds
        // At its limit it stops, and does not wind up behind it.
        if !Self.swings.contains(swing) { (swing, rates.x) = (min(max(swing, Self.swings.lowerBound), Self.swings.upperBound), 0) }
        if !Self.sways.contains(sway) { (sway, rates.y) = (min(max(sway, Self.sways.lowerBound), Self.sways.upperBound), 0) }
    }
}
