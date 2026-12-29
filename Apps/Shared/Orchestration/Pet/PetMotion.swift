import Foundation
import IronroadCore

/// What a pet does from one frame to the next: trots after the traveller, stands
/// when they stand, and settles down when they do.
///
/// It goes by its own ground. Each paw is put down at a place in the world and
/// stays there until it is lifted, so none ever slides, whatever the road does.
struct PetMotion: Sendable {
    /// Where things stand at one frame.
    struct Moment: Sendable {
        /// Since the frame before.
        var seconds: Double
        /// Where on the road the pet is now, and which way the road goes there.
        var place: VistaLie
        /// How long the player has been away, as the camp shows it.
        var camp = CampState.standing
    }

    private struct Foot: Sendable {
        /// Where in the world it stands, or was lifted from.
        var spot: SIMD3<Double>
        /// How far it is through a step, from 0 to 1. Nil on the ground.
        var step: Double?
        /// How far round the trot was when it was lifted.
        var lifted = 0.0
    }

    /// Where a paw is, and whether it is on the ground.
    struct Print: Sendable, Equatable {
        let at: SIMD3<Double>
        let isDown: Bool
    }

    private(set) var posture = PetPosture.standing
    /// Whether it is trotting.
    private(set) var isGoing = false
    /// Every paw in the world, in the order of the rig's legs.
    private(set) var prints: [Print] = []

    private var feet: [Foot] = []
    private var last: VistaLie?
    /// Metres a second, evened out.
    private var pace = 0.0
    /// Seconds since it last got any further.
    private var stood = 0.0
    /// Times round the trot.
    private var turns = 0.0
    private var clock = 0.0
    private var breaths = 0.0
    private var shape = PetShape()
    private var before = PetShape()
    private var since = 1e9
    private var gladFor = 0.0
    /// How much of the stretch its body is in, from 0 to 1.
    private var stretched = 0.0

    /// On its feet, and free to go on.
    var isUp: Bool { posture == .standing && since >= PetPosture.risingSeconds }

    /// How long a step takes that no road moves along, such as one that brings a paw home.
    private static let stepSeconds = 0.2
    /// Below this the steps are shorter as well as slower.
    private static let fullStepsFrom = 0.6
    /// How long it is pleased to be up.
    private static let gladSeconds = 4.0
    /// How long it stretches each hind leg.
    private static let stretchSeconds = 1.7
    /// The part of the trot that a paw is in the air.
    private static let air = 1 - PetRig.grounded

    /// The next picture has nothing to do with the last: whatever the pet does,
    /// it has been doing for a while.
    mutating func startAfresh() { last = nil }

    mutating func advance(_ moment: Moment, rig: PetRig) -> PetPose {
        let place = moment.place, seconds = max(moment.seconds, 0)
        let wanted = PetPosture(camp: moment.camp, rig.manner)
        if let last {
            go((SIMD3<Double>(place.position) - SIMD3<Double>(last.position)).long, seconds: seconds, place, rig)
            rest(wanted, seconds: seconds, place, rig)
        } else {
            stand(at: place, wanted, rig)
        }
        last = place
        clock += seconds
        // Slower lying down.
        breaths += seconds * (posture == .lying ? 0.22 : 0.42)
        gladFor = max(0, gladFor - seconds)
        let isStretching = stretching(rig).map { $0.part < 0.72 } ?? false
        stretched += ((isStretching ? 1 : 0) - stretched) * (1 - exp(-6 * seconds))

        let now = feet.indices.map { paw($0, place, rig) }
        prints = feet.indices.map { Print(at: now[$0].at, isDown: feet[$0].step == nil && drawnOut($0, rig).y == 0) }
        let resting = shape
        return rig.pose(lively(rig), paws: zip(rig.legs, now).map { leg, paw in
            let moved = resting.paw(leg.corner)
            return PetRig.Paw(at: place.local(paw.at) + moved.at, heel: paw.heel + moved.heel, hang: paw.hang + moved.hang)
        })
    }

    private mutating func stand(at place: VistaLie, _ posture: PetPosture, _ rig: PetRig) {
        self.posture = posture
        shape = posture.shape(rig)
        (since, pace, stood, isGoing, gladFor, stretched) = (1e9, 0, 0, false, 0, 0)
        feet = rig.legs.map { Foot(spot: place.point($0.paw)) }
    }

    // MARK: - Along the road

    /// How long its steps are, as a part of its longest.
    private var reach: Double { min(1, max(0.25, pace / Self.fullStepsFrom)) }

    private mutating func go(_ metres: Double, seconds: Double, _ place: VistaLie, _ rig: PetRig) {
        guard seconds > 0 else { return }
        pace += (metres / seconds - pace) * (1 - exp(-12 * seconds))
        stood = metres > 0 ? 0 : stood + seconds
        let wasGoing = isGoing, out = feet.indices.map { drawnOut($0, rig) }
        isGoing = pace > 0.05 && stood < 0.1
        if isGoing, !wasGoing {
            // A walk cuts a stretch short: that paw goes on from where it is.
            for (index, out) in out.enumerated() where out != .zero {
                feet[index] = Foot(spot: place.moved(feet[index].spot, out), step: 0)
            }
            setOff(rig)
        }
        turns += metres / (rig.stride * reach)
        for index in feet.indices {
            if isGoing {
                trot(index, place, rig)
            } else {
                comeHome(index, seconds: seconds, place, rig)
            }
        }
    }

    /// Halfway through one pair's step, so that the other pair, which is halfway
    /// through standing, is where it should be. Whichever is in the air goes on.
    private mutating func setOff(_ rig: PetRig) {
        let othersAreUp = zip(rig.legs, feet).contains { !$0.corner.goesFirst && $1.step != nil }
        turns = Self.air / 2 + (othersAreUp ? 0.5 : 0)
        for index in feet.indices {
            guard let step = feet[index].step else { continue }
            feet[index].lifted = Self.air * (0.5 - step) / (1 - step)
        }
    }

    /// How far round its own part of the trot a leg is: in the air first, then on the ground.
    private func round(_ index: Int, _ rig: PetRig) -> Double {
        let turn = turns + (rig.legs[index].corner.goesFirst ? 0 : 0.5)
        return turn - turn.rounded(.down)
    }

    private mutating func trot(_ index: Int, _ place: VistaLie, _ rig: PetRig) {
        let turn = round(index, rig)
        if turn < Self.air {
            if feet[index].step == nil { feet[index].lifted = turn }
            let lifted = feet[index].lifted
            feet[index].step = min(max(feet[index].step ?? 0, (turn - lifted) / (Self.air - lifted)), 0.999)
        } else {
            // It came down a moment ago, and the body has gone on since. After a
            // picture that took too long, a whole step may have gone by unseen.
            let ahead = rig.legs[index].middle + rig.halfStep - (turn - Self.air) * rig.stride
            let spot = place.point(rig.legs[index].paw) + place.way * (ahead * reach)
            if feet[index].step != nil || (feet[index].spot - spot).long > 1.2 * rig.halfStep { feet[index].spot = spot }
            feet[index].step = nil
        }
    }

    /// Where a paw in the air will come down: half a step ahead of the middle, once
    /// the body has gone as far as it has still to go.
    private func landing(_ index: Int, _ place: VistaLie, _ rig: PetRig) -> SIMD3<Double> {
        let home = place.point(rig.legs[index].paw)
        guard isGoing else { return home }
        let left = max(0, Self.air - round(index, rig))
        return home + place.way * ((left * rig.stride + rig.legs[index].middle + rig.halfStep) * reach)
    }

    /// Standing still, whichever paws are out of place are put right, no more
    /// than two at a time.
    private mutating func comeHome(_ index: Int, seconds: Double, _ place: VistaLie, _ rig: PetRig) {
        if let step = feet[index].step {
            let next = step + seconds / Self.stepSeconds
            feet[index].step = next < 1 ? next : nil
            if next >= 1 { feet[index].spot = place.point(rig.legs[index].paw) }
        } else if !isHome(index, place, rig) {
            let first = rig.legs[index].corner.goesFirst
            if zip(rig.legs, feet).allSatisfy({ $0.corner.goesFirst == first || $1.step == nil }) { feet[index].step = 0 }
        }
    }

    private func isHome(_ index: Int, _ place: VistaLie, _ rig: PetRig) -> Bool {
        feet[index].step == nil && (feet[index].spot - place.point(rig.legs[index].paw)).long < 0.05 * rig.height
    }

    /// Where a paw is now, and how it is turned.
    private func paw(_ index: Int, _ place: VistaLie, _ rig: PetRig) -> PetRig.Paw {
        let foot = feet[index]
        func heel(_ spot: SIMD3<Double>) -> Double { rig.heel(place.local(spot).z - rig.legs[index].paw.z) }
        guard let step = foot.step else {
            let spot = place.moved(foot.spot, drawnOut(index, rig))
            return PetRig.Paw(at: spot, heel: heel(spot))
        }
        let way = landing(index, place, rig) - foot.spot
        // A short step is a low one.
        let size = min(1, 0.35 + way.long / (2 * rig.halfStep))
        let over = foot.spot + way * PetPosture.eased(step)
        let lift = SIMD3<Double>(place.up) * (0.2 * rig.height * size * sin(.pi * step))
        // The toes trail as it is lifted, and are out ahead well before it lands.
        let left = 1 - step
        return PetRig.Paw(at: over + lift, heel: heel(over), hang: 42 * size * sin(.pi * (1 - left * left)))
    }

    // MARK: - At rest

    private mutating func rest(_ asked: PetPosture, seconds: Double, _ place: VistaLie, _ rig: PetRig) {
        let wanted = isGoing ? PetPosture.standing : asked
        // It has all four paws under it before it lies down.
        let isSteady = wanted == .standing || feet.indices.allSatisfy { isHome($0, place, rig) }
        if wanted != posture, isSteady {
            if wanted == .standing { gladFor = PetPosture.risingSeconds + Self.gladSeconds }
            (before, since, posture) = (shape, 0, wanted)
        }
        since += seconds
        let long = posture == .standing ? PetPosture.risingSeconds : PetPosture.settlingSeconds
        shape = before.towards(posture.shape(rig), PetPosture.eased(min(1, since / long)))
    }

    /// Which hind leg it is stretching, and how far through that it is, from 0 to 1.
    private func stretching(_ rig: PetRig) -> (isLeft: Bool, part: Double)? {
        guard rig.manner.stretches, posture == .standing, !isGoing else { return nil }
        let turn = (since - PetPosture.risingSeconds) / Self.stretchSeconds
        guard turn >= 0, turn < 2 else { return nil }
        return (isLeft: turn < 1, part: turn - turn.rounded(.down))
    }

    /// How far a paw is from its place while that leg is stretched, along the
    /// road and up. It is lifted out behind, stays there, and is lifted back.
    private func drawnOut(_ index: Int, _ rig: PetRig) -> SIMD2<Double> {
        let corner = rig.legs[index].corner
        guard !corner.isFront, let now = stretching(rig), now.isLeft == corner.isLeft else { return .zero }
        let (out, back) = (min(1, now.part / 0.22), max(0, (now.part - 0.78) / 0.22))
        let lift = sin(.pi * (back > 0 ? back : out))
        let isMoving = out < 1 || back > 0
        return SIMD2(
            -0.40 * rig.height * (PetPosture.eased(out) - PetPosture.eased(back)), isMoving ? 0.06 * rig.height * lift : 0)
    }

    /// The shape it is in, and what never stops: breath, tail and head.
    private func lively(_ rig: PetRig) -> PetShape {
        var drawn = shape
        let going = isGoing ? min(1, pace / Self.fullStepsFrom) : 0, still = 1 - going
        let lying = posture == .lying ? min(1, since / PetPosture.settlingSeconds) : 0
        let breath = sin(breaths * 2 * .pi)
        let beat = turns * 2 * .pi
        let bob: Double = 0.006 * breath * still - (0.035 + 0.018 * cos(2 * beat)) * going
        drawn.hips.y += rig.height * bob
        drawn.trunk.z += 0.7 * breath * still + 1.6 * sin(2 * beat) * going
        drawn.roll += 1.8 * sin(beat) * going
        drawn.neck -= 2.2 * sin(2 * beat) * going
        // It watches the traveller, who stands ahead to its right, and the road.
        let glance = sin(clock * 0.41) + 0.6 * sin(clock * 0.93 + 1)
        let turned: Double = still * (1 - lying) * (16 * glance - 30)
        drawn.head.y += turned + lying * (8 * glance - 10) - 8 * going
        drawn.head.x -= 6 * still * (1 - lying)
        drawn.head.z += 3 * sin(clock * 0.6) * still
        if rig.manner.kind == .hoofed {
            // Down on its knees first, and up with its hind legs first.
            let long = posture == .standing ? PetPosture.risingSeconds : PetPosture.settlingSeconds
            drawn.trunk.x += 12 * sin(.pi * min(1, since / long))
        }
        // The back is hollowed, and the neck goes up and out.
        drawn.hips += SIMD3(0, -0.03, 0.08) * (rig.height * stretched)
        drawn.trunk += SIMD3(5, -4, -7) * stretched
        drawn.neck -= 12 * stretched
        drawn.head.x -= 8 * stretched
        drawn.head.y *= 1 - 0.7 * stretched
        // A tail says how it feels.
        let glad = min(1, gladFor / 1.5)
        let swish: Double = still * (1 - glad) * 5 * sin(clock * 1.7)
        let wag: Double = glad * 17 * sin(clock * 2 * .pi * 2.6)
        drawn.tail.y += 7 * sin(beat) * going + swish + wag
        return drawn
    }
}

/// How a pet rests. It does as the traveller does (§2.11), but no animal with
/// hooves or a shell sits: it lies down as soon as they do.
enum PetPosture: Sendable, Equatable, CaseIterable {
    case standing, sitting, lying

    init(camp: CampState, _ manner: PetManner) {
        self = switch camp {
        case .standing, .restless: .standing
        case .seated: manner.kind == .pawed ? .sitting : .lying
        case .unpacked, .fire, .camped: .lying
        }
    }

    static let settlingSeconds = 1.3
    /// Quicker up than down.
    static let risingSeconds = 0.8

    static func eased(_ part: Double) -> Double {
        let part = min(max(part, 0), 1)
        return part * part * (3 - 2 * part)
    }

    /// The same for every pet, from its own measures.
    func shape(_ rig: PetRig) -> PetShape {
        var shape = PetShape()
        let high = rig.height
        switch self {
        case .standing:
            // The tail is carried to one side: from behind it would hide the rest.
            shape.tail = SIMD2(9, 13)
        case .sitting:
            // Down on its haunches, with the shoulders no lower than they were.
            let drop = min(high - 1.05 * rig.belly, 0.62 * high)
            let lean = asin(min(0.9, drop / rig.trunk)) * 180 / .pi
            let back = rig.trunk * (1 - cos(lean * .pi / 180))
            shape.hips = SIMD3(0, -drop, back)
            shape.trunk = SIMD3(-lean * 0.8, -lean * 0.2, 0)
            shape.neck = lean * 0.75
            shape.hind = SIMD3(0.10 * high, 0, back + 0.30 * high)
            shape.tail = SIMD2(lean * 0.6, 14)
            shape.heels = SIMD2(0, -68)
        case .lying:
            // The whole underside is on the ground, a little sunk into the coat.
            let hips = high - 0.94 * rig.belly
            let slope = (rig.brisket - rig.belly - rig.withers) / rig.trunk
            let lean = asin(min(0.5, max(-0.5, slope))) * 180 / .pi
            shape.hips = SIMD3(0, -hips, -0.10 * high)
            shape.trunk = SIMD3(-lean, 0, 0)
            shape.neck = 16
            shape.head = SIMD3(6, 0, 0)
            shape.tail = SIMD2(7, 26)
            // Each hock is under its hip or behind it: further ahead, the knee is over the back.
            switch rig.manner.kind {
            case .hoofed:
                shape.hangs = SIMD2(90, -60)
                shape.heels = SIMD2(0, -15)
                shape.front.z = rig.ahead(.frontLeft, hang: 90, ankle: 0.05 * high)
                shape.hind.z = rig.ahead(.hindLeft, heel: -15, hang: -60, ankle: -0.18 * high)
            case .shelled:
                // Its shell is flat on the ground, and its feet are at the rim.
                shape.hips.y = rig.belly - high
                shape.neck = 0
                shape.head.x = 8
                shape.tail = SIMD2(0, 10)
                shape.drawnIn = 0.40 * high
                shape.front = SIMD3(0.12 * high, 0, rig.ahead(.frontLeft, ankle: -0.25 * high))
                shape.hind = SIMD3(0.12 * high, 0, rig.ahead(.hindLeft, ankle: 0.10 * high))
            case .pawed:
                shape.heels = SIMD2(-40, -70)
                shape.front = SIMD3(0.02 * high, 0, 0.17 * high)
                shape.hind = SIMD3(0.05 * high, 0, rig.ahead(.hindLeft, heel: -70, ankle: -0.10 * high))
            }
        }
        return shape
    }
}

/// Who hears of the camp first. On the player's return the pet begins to rise
/// 0.4 s before the traveller does (§8.8). They settle down together.
struct PetLead: Sendable {
    static let seconds = 0.4

    private var theirs: CampState?
    private var waited = 0.0

    /// What the traveller is to know of the camp now. The pet knows it at once.
    mutating func advance(to camp: CampState, hasPet: Bool, seconds: Double) -> CampState {
        guard let known = theirs, hasPet, camp.thresholdDays < known.thresholdDays else {
            (theirs, waited) = (camp, 0)
            return camp
        }
        waited += seconds
        guard waited >= Self.seconds else { return known }
        (theirs, waited) = (camp, 0)
        return camp
    }

    /// The next picture has nothing to do with the last.
    mutating func startAfresh() { (theirs, waited) = (nil, 0) }
}

extension VistaLie {
    /// Along the road.
    var way: SIMD3<Double> { SIMD3<Double>(onward) }

    /// Where in the world a place in the pet's own frame is.
    func point(_ local: SIMD3<Double>) -> SIMD3<Double> {
        let across = SIMD3<Double>(left) * local.x
        let high = SIMD3<Double>(up) * local.y
        return SIMD3<Double>(position) + across + high + way * local.z
    }

    /// A place in the world, moved so far along the road and up.
    func moved(_ world: SIMD3<Double>, _ by: SIMD2<Double>) -> SIMD3<Double> {
        let high = SIMD3<Double>(up) * by.y
        return world + way * by.x + high
    }

    /// The other way about.
    func local(_ world: SIMD3<Double>) -> SIMD3<Double> {
        let apart = world - SIMD3<Double>(position)
        return SIMD3<Double>(apart.dot(SIMD3<Double>(left)), apart.dot(SIMD3<Double>(up)), apart.dot(way))
    }
}

extension VistaWorld {
    /// Where the pet is while the traveller is at a place on the road (§8.8): it
    /// goes the way they went, 0.90 m behind and 0.35 m to their left. So it stops
    /// when they stop, and goes round a bend and over a rise after them. Every paw
    /// is well inside the 1.2 m of road on that side, and clear of what stands at a stop.
    nonisolated func pet(behindMM alongMM: Int) throws -> VistaLie? {
        let trailing = alongMM - 900
        guard let road = try lie(alongMM: max(0, trailing)) else { return nil }
        // Before the road begins it stands straight behind.
        let short = Float(min(0, trailing)) / 1_000
        return road.moved(to: road.position + road.left * 0.35 + road.onward * short)
    }
}
