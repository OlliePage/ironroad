import Foundation

/// A pet's joints, read from its own model, and how its four legs bend.
///
/// Every pet goes on four legs of three parts each, and all of them move by the
/// same few lines. A new pet is a new file and nothing else: what it is told is
/// told in parts of its own height. Metres; the front is +Z and its left is +X.
struct PetRig: Sendable {
    /// Where a leg is. In a trot each goes with the one across from it.
    enum Corner: String, Sendable, CaseIterable {
        case frontLeft = "FL", frontRight = "FR", hindLeft = "HL", hindRight = "HR"

        var isFront: Bool { self == .frontLeft || self == .frontRight }
        var isLeft: Bool { self == .frontLeft || self == .hindLeft }
        var goesFirst: Bool { self == .frontLeft || self == .hindRight }
    }

    struct Leg: Sendable {
        let corner: Corner
        /// Shoulder, elbow and wrist; or hip, knee and hock.
        let joints: [Int]
        /// Where the paw touches the ground at rest.
        let paw: SIMD3<Double>
    }

    let joints: [TravellerModel.Joint]
    let legs: [Leg]
    /// The hips over the ground, which every measure of a movement goes by.
    let height: Double
    /// From the hips to the shoulders, along the ground.
    let trunk: Double
    /// How much higher the shoulders are than the hips.
    let withers: Double
    /// How far the underside is below the hips, and how far below the shoulders.
    let belly: Double
    let brisket: Double
    /// How far a paw may be before or behind its place, and still reach the ground.
    let halfStep: Double

    private let numbers: [String: Int]

    enum Fault: Error, Equatable { case missing(String), cannotStep }

    init(_ model: TravellerModel) throws { try self.init(joints: model.joints, sockets: model.sockets) }

    init(joints: [TravellerModel.Joint], sockets: [TravellerModel.Socket]) throws {
        let numbers = Dictionary(joints.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { first, _ in first })
        func number(_ name: String) throws -> Int {
            guard let number = numbers[name] else { throw Fault.missing(name) }
            return number
        }
        func place(_ name: String) throws -> SIMD3<Double> {
            guard let socket = sockets.first(where: { $0.name == name }) else { throw Fault.missing(name) }
            return socket.rest
        }
        for name in ["pet_root", "pet_hips", "pet_spine", "pet_chest", "pet_neck", "pet_head", "pet_tail_1"] { _ = try number(name) }
        legs = try Corner.allCases.map { corner in
            Leg(corner: corner, joints: try ["upper", "lower", "paw"].map { try number("pet_\($0)_\(corner.rawValue)") },
                paw: try place("pet_tip_\(corner.rawValue)"))
        }
        self.joints = joints
        self.numbers = numbers
        let hips = try number("pet_hips"), hind = try number("pet_upper_HL"), front = try number("pet_upper_FL")
        height = joints[hips].rest.y
        trunk = joints[front].rest.z - joints[hind].rest.z
        withers = joints[front].rest.y - height
        let (under, breast) = (try place("pet_belly"), try place("pet_brisket"))
        belly = height - under.y
        brisket = joints[front].rest.y - breast.y

        // As far as the shortest leg goes with a little bend left in it.
        let reach = legs.map { leg -> Double in
            let (a, b, c) = (joints[leg.joints[0]].rest, joints[leg.joints[1]].rest, joints[leg.joints[2]].rest)
            let long = 0.985 * ((b - a).long + (c - b).long), high = a.y - c.y
            return max(0, long * long - high * high).squareRoot() - abs(c.z - a.z)
        }.min() ?? 0
        halfStep = min(0.5 * height, 0.8 * reach)
        guard halfStep > 0.15 * height, trunk > 0 else { throw Fault.cannotStep }
    }

    func number(of joint: String) -> Int? { numbers[joint] }

    /// How much of the time each paw is on the ground in a trot.
    static let grounded = 0.58
    /// How far four steps take it. A paw stays where it is put down while the
    /// body goes over it, from half a step before its place to half a step behind.
    var stride: Double { 2 * halfStep / Self.grounded }

    // MARK: Posing

    /// A paw's place, and by how many degrees its toes are turned down.
    struct Paw: Sendable, Equatable {
        var at: SIMD3<Double>
        var pitch = 0.0
    }

    /// Every joint turned so that the body has this shape and each paw is where
    /// it was put, in the order of `legs`.
    func pose(_ shape: PetShape, paws: [Paw]) -> PetPose {
        var turns = [TravellerTurn](repeating: .straight, count: joints.count)
        func set(_ name: String, _ turn: TravellerTurn) { if let joint = numbers[name] { turns[joint] = turn } }
        let (across, up, onward) = (SIMD3<Double>(1, 0, 0), SIMD3<Double>(0, 1, 0), SIMD3<Double>(0, 0, 1))
        set("pet_hips", TravellerTurn(about: across, degrees: shape.trunk.x) * TravellerTurn(about: onward, degrees: shape.roll))
        set("pet_spine", TravellerTurn(about: across, degrees: shape.trunk.y))
        set("pet_chest", TravellerTurn(about: across, degrees: shape.trunk.z))
        set("pet_neck", TravellerTurn(about: across, degrees: shape.neck))
        set("pet_head", TravellerTurn(about: up, degrees: shape.head.y) * TravellerTurn(about: across, degrees: shape.head.x)
            * TravellerTurn(about: onward, degrees: shape.head.z))
        for link in ["pet_tail_1", "pet_tail_2", "pet_tail_3"] {
            set(link, TravellerTurn(about: up, degrees: shape.tail.y) * TravellerTurn(about: across, degrees: shape.tail.x))
        }
        var pose = PetPose(turns: turns, hips: shape.hips)
        let body = stance(pose)
        for (leg, paw) in zip(legs, paws) { bend(leg, to: paw, under: body, &pose.turns) }
        return pose
    }

    /// Where a pose puts every joint, from the ground beneath the pet.
    func stance(_ pose: PetPose) -> TravellerStance {
        var turns: [TravellerTurn] = []
        var places: [SIMD3<Double>] = []
        for (index, offset) in offsets(in: pose).enumerated() {
            guard let parent = joints[index].parent else {
                turns.append(pose.turns[index])
                places.append(offset)
                continue
            }
            turns.append(turns[parent] * pose.turns[index])
            places.append(places[parent] + turns[parent].turning(offset))
        }
        return TravellerStance(turns: turns, places: places, rest: joints.map(\.rest))
    }

    /// How far each joint is from its parent, in the parent's own frame.
    func offsets(in pose: PetPose) -> [SIMD3<Double>] {
        joints.map { joint in
            let offset = joint.rest - (joint.parent.map { joints[$0].rest } ?? .zero)
            return joint.name == "pet_hips" ? offset + pose.hips : offset
        }
    }

    /// Where the tip of a leg is in a stance.
    func tip(of leg: Leg, in stance: TravellerStance) -> SIMD3<Double> { stance.carry(leg.paw, with: leg.joints[2]) }

    /// Two bones and a paw: the knee goes on bending the way it does at rest.
    private func bend(_ leg: Leg, to paw: Paw, under body: TravellerStance, _ turns: inout [TravellerTurn]) {
        let (a, b, c) = (joints[leg.joints[0]].rest, joints[leg.joints[1]].rest, joints[leg.joints[2]].rest)
        let (upper, lower) = ((b - a).long, (c - b).long)
        let flat = TravellerTurn(about: SIMD3(1, 0, 0), degrees: paw.pitch)
        let hip = body.places[leg.joints[0]]
        let way = paw.at - flat.turning(leg.paw - c) - hip
        // No leg is quite straight, and none folds into itself.
        let long = min(max(way.long, abs(upper - lower) + 0.02 * upper), 0.999 * (upper + lower))
        let turn = TravellerTurn(from: c - a, to: way)
        let rested = (c - a).unit
        let onto = turn.turning(rested)
        let aside: SIMD3<Double> = (b - a) - rested * (b - a).dot(rested)
        let out = turn.turning(aside.unit)
        let along: Double = (upper * upper + long * long - lower * lower) / (2 * long)
        let bow = max(0, upper * upper - along * along).squareRoot()
        let knee: SIMD3<Double> = onto * along + out * bow
        let thigh = TravellerTurn(from: turn.turning(b - a), to: knee) * turn
        let shin = TravellerTurn(from: turn.turning(c - b), to: onto * long - knee) * turn
        let parent = joints[leg.joints[0]].parent.map { body.turns[$0] } ?? .straight
        turns[leg.joints[0]] = (parent.inverse * thigh).tidied
        turns[leg.joints[1]] = (thigh.inverse * shin).tidied
        turns[leg.joints[2]] = (shin.inverse * flat).tidied
    }
}

/// How a pet holds itself: a turn for each joint, and how far the hips are from
/// where they rest.
struct PetPose: Sendable, Equatable {
    var turns: [TravellerTurn]
    var hips: SIMD3<Double>
}

/// The shape of the body over the paws. Degrees; nose down, and to its left,
/// are above nought.
struct PetShape: Sendable, Equatable {
    /// Metres from where the hips rest.
    var hips = SIMD3<Double>.zero
    /// At the hips, the back and the chest, each on top of the one before.
    var trunk = SIMD3<Double>.zero
    var roll = 0.0
    var neck = 0.0
    /// Down, to its left, and tilted.
    var head = SIMD3<Double>.zero
    /// Each link of the tail, up and to its right.
    var tail = SIMD2<Double>.zero
    /// Metres from where the paws rest, the left ones' way out: out, up and ahead.
    var front = SIMD3<Double>.zero
    var hind = SIMD3<Double>.zero
    /// Toes down, front and hind.
    var toes = SIMD2<Double>.zero

    func towards(_ other: PetShape, _ part: Double) -> PetShape {
        PetShape(
            hips: hips + (other.hips - hips) * part, trunk: trunk + (other.trunk - trunk) * part,
            roll: roll + (other.roll - roll) * part, neck: neck + (other.neck - neck) * part,
            head: head + (other.head - head) * part, tail: tail + (other.tail - tail) * part,
            front: front + (other.front - front) * part, hind: hind + (other.hind - hind) * part,
            toes: toes + (other.toes - toes) * part)
    }

    func paw(_ corner: PetRig.Corner) -> PetRig.Paw {
        let moved = corner.isFront ? front : hind
        return PetRig.Paw(
            at: SIMD3(corner.isLeft ? moved.x : -moved.x, moved.y, moved.z), pitch: corner.isFront ? toes.x : toes.y)
    }
}

extension TravellerTurn {
    /// The shortest turn that brings one direction round to another.
    init(from: SIMD3<Double>, to: SIMD3<Double>) {
        let axis = from.across(to), sine = axis.long
        guard sine > 1e-12 else {
            self = .straight
            return
        }
        self.init(about: axis / sine, degrees: atan2(sine, from.dot(to)) * 180 / .pi)
    }
}

extension SIMD3<Double> {
    func dot(_ other: SIMD3<Double>) -> Double { (self * other).sum() }
    var long: Double { dot(self).squareRoot() }
    var unit: SIMD3<Double> { long > 1e-12 ? self / long : .zero }

    func across(_ other: SIMD3<Double>) -> SIMD3<Double> {
        let a: Double = y * other.z - z * other.y
        let b: Double = z * other.x - x * other.z
        let c: Double = x * other.y - y * other.x
        return SIMD3<Double>(a, b, c)
    }
}
