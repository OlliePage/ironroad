import Foundation

/// A pet's joints, read from its own model, and how its four legs bend.
///
/// Every pet goes on four legs of four parts each, and all of them move by the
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
        /// Shoulder, elbow, wrist and toes; or hip, knee, hock and toes.
        let joints: [Int]
        /// Where the paw touches the ground at rest.
        let paw: SIMD3<Double>
        /// How far ahead of that the middle of its steps is.
        let middle: Double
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
    /// How far a paw may be before or behind the middle of its steps, and still reach the ground.
    let halfStep: Double
    /// What of it is highest in the approved picture of the road, which looks down
    /// on it from behind at thirty-five degrees: the head of most, a shell's top.
    let crown: SIMD3<Double>
    let manner: PetManner

    private let numbers: [String: Int]

    enum Fault: Error, Equatable { case missing(String), cannotStep }

    init(_ model: TravellerModel, manner: PetManner = PetManner()) throws {
        let (joints, sockets) = (model.joints, model.sockets)
        self.manner = manner
        let corners = model.pieces.flatMap(\.positions)
        let highest = corners.max { Self.rise($0) < Self.rise($1) } ?? .zero
        // It looks about, and lifts its head in a trot and in a stretch.
        crown = SIMD3<Double>(highest) + SIMD3(0, Self.lift, 0)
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
        let still = try Corner.allCases.map { corner -> Leg in
            let bones = try ["upper", "lower", "paw", "toe"].map { try number("pet_\($0)_\(corner.rawValue)") }
            return Leg(corner: corner, joints: bones, paw: try place("pet_tip_\(corner.rawValue)"), middle: 0)
        }
        self.joints = joints
        self.numbers = numbers
        let hips = try number("pet_hips"), hind = try number("pet_upper_HL"), front = try number("pet_upper_FL")
        let high = joints[hips].rest.y
        height = high
        trunk = joints[front].rest.z - joints[hind].rest.z
        withers = joints[front].rest.y - height
        let (under, breast) = (try place("pet_belly"), try place("pet_brisket"))
        belly = height - under.y
        brisket = joints[front].rest.y - breast.y

        // How far each paw goes ahead of its place and behind it with a little
        // bend left in the leg. A body is lowest on its longest steps.
        func furthest(_ leg: Leg, _ way: Double) -> Double {
            let (a, b, c) = (joints[leg.joints[0]].rest, joints[leg.joints[1]].rest, joints[leg.joints[2]].rest)
            let long = 0.985 * ((b - a).long + (c - b).long), low = SIMD3<Double>(0, 0.04 * high, 0)
            let part = 0.005 * high * way
            let over = (1...120).first { count in
                let ahead = Double(count) * part
                let paw = Paw(at: leg.paw + SIMD3(0, 0, ahead), heel: Self.heel(ahead, high))
                return (Self.ankle(leg, paw, joints) - a + low).long > long
            }
            return Double((over ?? 121) - 1) * part
        }
        let ends = still.map { (back: furthest($0, -1), front: furthest($0, 1)) }
        let half = min(0.5 * high, 0.95 * (ends.map { ($0.front - $0.back) / 2 }.min() ?? 0))
        guard half > 0.15 * high, trunk > 0 else { throw Fault.cannotStep }
        halfStep = half
        // It steps evenly about its shoulder or hip, or as nearly as the leg allows.
        legs = zip(still, ends).map { leg, ends in
            let under = joints[leg.joints[0]].rest.z - joints[leg.joints[2]].rest.z
            return Leg(
                corner: leg.corner, joints: leg.joints, paw: leg.paw,
                middle: max(ends.back + half, min(ends.front - half, under)))
        }
    }

    func number(of joint: String) -> Int? { numbers[joint] }

    /// How much higher than at rest a pet's head comes, in metres.
    static let lift = 0.06

    /// How high in the approved picture a point is, in metres.
    private static func rise(_ point: SIMD3<Float>) -> Float { 0.819 * point.y + 0.574 * point.z }

    /// Metres a second at most, or nil for one that keeps up with anybody.
    var pace: Double? { manner.strides.map { $0 * stride } }

    /// How much of the time each paw is on the ground in a trot.
    static let grounded = 0.58
    /// How far four steps take it. A paw stays where it is put down while the
    /// body goes over it, from half a step before the middle to half a step behind.
    var stride: Double { 2 * halfStep / Self.grounded }

    /// How far the heel is up when the paw is this far ahead of its place: it
    /// lifts as the body goes on past, and the toes reach out ahead.
    func heel(_ ahead: Double) -> Double { Self.heel(ahead, height) }

    private static func heel(_ ahead: Double, _ height: Double) -> Double { -65 * ahead / height }

    /// Where the wrist or hock is over a paw put like this.
    private static func ankle(_ leg: Leg, _ paw: Paw, _ joints: [TravellerModel.Joint]) -> SIMD3<Double> {
        let (toe, ankle) = (joints[leg.joints[3]].rest, joints[leg.joints[2]].rest)
        let across = SIMD3<Double>(1, 0, 0)
        let toes = TravellerTurn(about: across, degrees: paw.hang).turning(leg.paw - toe)
        let foot = TravellerTurn(about: across, degrees: paw.hang + paw.heel).turning(toe - ankle)
        return paw.at - toes - foot
    }

    /// How far from its place a paw turned like this goes, for its wrist or hock
    /// to be so far ahead of where its shoulder or hip rests.
    func ahead(_ corner: Corner, heel: Double = 0, hang: Double = 0, ankle: Double) -> Double {
        guard let leg = legs.first(where: { $0.corner == corner }) else { return 0 }
        let there = Self.ankle(leg, Paw(at: leg.paw, heel: heel, hang: hang), joints)
        return joints[leg.joints[0]].rest.z + ankle - there.z
    }

    // MARK: Posing

    /// Where the sole of a paw is, by how many degrees the heel is lifted over
    /// the toes, and how far the toes themselves hang.
    struct Paw: Sendable, Equatable {
        var at: SIMD3<Double>
        var heel = 0.0
        var hang = 0.0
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
        var pose = PetPose(turns: turns, hips: shape.hips, drawnIn: shape.drawnIn)
        var body = stance(pose)
        let low = zip(legs, paws).map { overreach($0, to: $1, under: body) }.max() ?? 0
        if low > 0 {
            pose.hips.y -= min(low, 0.2 * height)
            body = stance(pose)
        }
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
            switch joint.name {
            case "pet_hips": return offset + pose.hips
            case "pet_neck": return offset - SIMD3(0, 0, pose.drawnIn)
            default: return offset
            }
        }
    }

    /// Where the sole of a paw is in a stance.
    func sole(of leg: Leg, in stance: TravellerStance) -> SIMD3<Double> { stance.carry(leg.paw, with: leg.joints[3]) }

    /// How much lower the body has to be for a leg to reach its paw. A paw stays
    /// where it was put, so it is the body that gives way.
    private func overreach(_ leg: Leg, to paw: Paw, under body: TravellerStance) -> Double {
        let (a, b, c) = (joints[leg.joints[0]].rest, joints[leg.joints[1]].rest, joints[leg.joints[2]].rest)
        let way = Self.ankle(leg, paw, joints) - body.places[leg.joints[0]]
        // A little less than `bend` allows.
        let most = 0.998 * ((b - a).long + (c - b).long)
        guard way.long > most else { return 0 }
        let level = way.x * way.x + way.z * way.z
        return max(0, -way.y - max(0, most * most - level).squareRoot())
    }

    /// Two bones and a paw: the knee goes on bending the way it does at rest.
    private func bend(_ leg: Leg, to paw: Paw, under body: TravellerStance, _ turns: inout [TravellerTurn]) {
        let (a, b, c) = (joints[leg.joints[0]].rest, joints[leg.joints[1]].rest, joints[leg.joints[2]].rest)
        let (upper, lower) = ((b - a).long, (c - b).long)
        let hanging = TravellerTurn(about: SIMD3(1, 0, 0), degrees: paw.hang)
        let heel = TravellerTurn(about: SIMD3(1, 0, 0), degrees: paw.hang + paw.heel)
        let way = Self.ankle(leg, paw, joints) - body.places[leg.joints[0]]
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
        turns[leg.joints[2]] = (shin.inverse * heel).tidied
        turns[leg.joints[3]] = (heel.inverse * hanging).tidied
    }
}

/// What one kind of animal does and another does not.
struct PetManner: Sendable, Equatable {
    enum Kind: Sendable {
        case pawed
        /// It never sits, it kneels before it lies down, and its forelegs are
        /// folded under it.
        case hoofed
        /// It never sits either. It sets its shell down, and draws in its head
        /// and its feet.
        case shelled
    }

    var kind = Kind.pawed
    /// It stretches when it has got up, one hind leg after the other.
    var stretches = false
    /// How many strides a second it takes at most, and falls behind. Nil keeps up.
    var strides: Double?
}

/// How a pet holds itself: a turn for each joint, how far the hips are from
/// where they rest, and how far the neck is drawn in.
struct PetPose: Sendable, Equatable {
    var turns: [TravellerTurn]
    var hips: SIMD3<Double>
    var drawnIn: Double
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
    /// How far its heels are lifted, front and hind. Down on the ground behind
    /// the toes is about seventy degrees below nought.
    var heels = SIMD2<Double>.zero
    /// How far its toes hang, front and hind. A hoof folded under is at ninety.
    var hangs = SIMD2<Double>.zero
    /// Metres that the neck is drawn back into the shell.
    var drawnIn = 0.0

    func towards(_ other: PetShape, _ part: Double) -> PetShape {
        PetShape(
            hips: hips + (other.hips - hips) * part, trunk: trunk + (other.trunk - trunk) * part,
            roll: roll + (other.roll - roll) * part, neck: neck + (other.neck - neck) * part,
            head: head + (other.head - head) * part, tail: tail + (other.tail - tail) * part,
            front: front + (other.front - front) * part, hind: hind + (other.hind - hind) * part,
            heels: heels + (other.heels - heels) * part, hangs: hangs + (other.hangs - hangs) * part,
            drawnIn: drawnIn + (other.drawnIn - drawnIn) * part)
    }

    func paw(_ corner: PetRig.Corner) -> PetRig.Paw {
        let moved = corner.isFront ? front : hind
        return PetRig.Paw(
            at: SIMD3(corner.isLeft ? moved.x : -moved.x, moved.y, moved.z),
            heel: corner.isFront ? heels.x : heels.y, hang: corner.isFront ? hangs.x : hangs.y)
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
