import Foundation
import IronroadCore

/// Where the two fighters stand, as in `design/style/fight.png`: the traveller
/// near and to the left, the opponent further away, to the upper right. In
/// fractions of the stage, from its top left corner.
enum FightMarks {
    static let traveller = SIMD2(0.25, 0.93)
    static let opponent = SIMD2(0.66, 0.84)
    /// How tall a traveller of 1.8 metres is.
    static let travellerHeight = 0.63
    /// Of that, how much is left of somebody just as tall on the opponent's
    /// mark, for being further away.
    static let furtherAway = 0.86
    static let opponentHeight = travellerHeight * furtherAway
    /// What an opponent's drawing stands in, on its mark.
    static let opponentBox = SIMD2(0.42, 0.76)
    /// The same for a creature with a drawing for each thing it does. They all
    /// have the room that its longest leap needs, so it stands clear of the edges.
    static let creatureBox = SIMD2(0.56, 0.83)
    /// How far to the right of the mark the middle of that is, so that its jaws
    /// are short of the traveller's weapon while it waits.
    static let creatureAside = 0.04
    /// The point the camera closes in on: the ground between them.
    static let between = SIMD2(0.40, 0.90)

    /// Where a number comes off a fighter: over the chest, clear of the plaque
    /// in one corner and what is on the player in the other.
    static func splash(over fighter: FightActor) -> SIMD2<Double> {
        fighter == .character ? SIMD2(0.25, 0.27) : SIMD2(0.66, 0.34)
    }

    /// Where the feet are, so far along the way to the other fighter.
    static func feet(of fighter: FightActor, forward: Double) -> SIMD2<Double> {
        let (mark, other) = fighter == .character ? (traveller, opponent) : (opponent, traveller)
        return mark + (other - mark) * forward
    }

    /// How large the one opposite is drawn, beside themself on their own mark:
    /// larger the nearer they come.
    static func nearness(forward: Double) -> Double { 1 + (1 / furtherAway - 1) * forward }
}

/// How somebody with a body holds themself: the traveller, and the one they
/// were. The joints of each are in `TravellerPostures.swift`.
enum FightPosture: Sendable, Equatable, CaseIterable {
    /// On guard, and breathing.
    case guarding
    /// The weapon on its way up: a blow is coming, and not the heavy one.
    case readied
    /// The weapon back over the shoulder.
    case drawn
    /// The blow at its furthest.
    case struck
    /// Behind a raised guard.
    case braced
    /// Thrown back by a blow.
    case jolted
    case kneeling
    /// Face down on the ground.
    case down
    /// The weapon held up over a beaten opponent.
    case raised
    /// Turned round and running: one stride, and the other.
    case fleeing, fleeingOn
}

/// How a fighter is placed: how far from their own mark towards the other's, and
/// how the whole of them is held there.
struct FightPlace: Sendable, Equatable {
    /// 0 on their own mark, 1 on the other's.
    var forward = 0.0
    /// Off the ground, as a fraction of the stage's height.
    var lift = 0.0
    /// Degrees about the feet; a positive one leans to the right, away from the traveller.
    var lean = 0.0
    var scale = 1.0
    var opacity = 1.0

    func towards(_ other: FightPlace, _ part: Double) -> FightPlace {
        // There is there, with nothing lost to rounding.
        if part >= 1 { return other }
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * part }
        return FightPlace(
            forward: mix(forward, other.forward), lift: mix(lift, other.lift), lean: mix(lean, other.lean),
            scale: mix(scale, other.scale), opacity: mix(opacity, other.opacity))
    }
}

enum FightEase: Sendable, Equatable {
    /// Starts and stops gently.
    case smooth
    /// Fastest as it arrives, as a blow is, or a fall.
    case gathering
    /// Fastest as it leaves, as whoever is struck is.
    case settling

    /// How far something is on its way when this much of its time has gone.
    func along(_ part: Double) -> Double {
        switch self {
        case .smooth: part * part * (3 - 2 * part)
        case .gathering: part * part
        case .settling: 1 - (1 - part) * (1 - part)
        }
    }
}

/// One thing that changes while a passage plays. It rests until its next step.
struct FightTrack<Value: Sendable & Equatable>: Sendable, Equatable {
    struct Step: Sendable, Equatable {
        let at: Double
        let over: Double
        let ease: FightEase
        let value: Value
        var ends: Double { at + over }
    }

    let first: Value
    private(set) var steps: [Step] = []

    init(_ first: Value) { self.first = first }

    var last: Value { steps.last?.value ?? first }

    mutating func go(to value: Value, at: Double, over: Double, _ ease: FightEase = .smooth) {
        steps.append(Step(at: at, over: over, ease: ease, value: value))
    }

    /// What it is on the way from and to at one time, and how far along.
    func span(at seconds: Double) -> (from: Value, to: Value, part: Double) {
        guard let index = steps.lastIndex(where: { $0.at <= seconds }) else { return (first, first, 1) }
        let step = steps[index]
        let part = seconds >= step.ends - 1e-9 ? 1 : (seconds - step.at) / step.over
        return (index > 0 ? steps[index - 1].value : first, step.value, step.ease.along(part))
    }
}

/// What the plates, the plaque and the line under the stage say. The fight has
/// been decided by the time a passage plays: this is how much of it has been shown.
struct FightBoard: Sendable, Equatable {
    var turn: Int
    var hitPoints: Int
    var enemyHitPoints: Int
    var block: Int
    /// Nil while the opponent makes its move, and once the fight is over.
    var intent: FightSession.IntentPanel?
    var enemyPose: FightSession.EnemyPose
    var line: String

    init(_ session: FightSession) {
        turn = session.turn
        hitPoints = session.hitPoints.current
        enemyHitPoints = session.enemyHitPoints.current
        block = session.block
        intent = session.isOver ? nil : session.intentPanel
        enemyPose = session.enemyPose
        line = session.tellLine
        // The plaque has room for a name alone, so what it means is said here.
        if case .revealed(_, _, let gloss, let tell?)? = intent, tell == line { line += " " + gloss }
    }
}

extension FightCopy.IntentText {
    /// All the plaque over the stage has room for: the move's name once it is
    /// known, and until then what kind of move it is.
    var plaque: String { name == "?" ? kind ?? name : name }
}

/// A number or a word that comes off a fighter as a blow lands.
struct FightSplashWords: Sendable, Equatable {
    enum Tone: Sendable, Equatable { case miss, hurt, critical, guarded }

    let over: FightActor
    let text: String
    let tone: Tone
    /// When the blow lands.
    private(set) var at: Double

    static let lasts = 0.9

    init(over: FightActor, at: Double, hit: Bool, damage: Int, critical: Bool,
         effectiveness: TypeChart.Effectiveness?, absorbed: Int?) {
        self.over = over
        self.at = at
        guard hit else {
            text = "MISS"
            tone = .miss
            return
        }
        if let absorbed {
            text = "BLOCKED \(absorbed)" + (damage > 0 ? "\n\(damage)" : "")
            tone = .guarded
            return
        }
        // Whoever it lands on, a critical says so.
        var words = "\(damage)" + (critical ? " CRIT" : "")
        switch effectiveness {
        case .superEffective?: words += "\nSUPER EFFECTIVE"
        case .notVeryEffective?: words += "\nNOT VERY EFFECTIVE"
        default: break
        }
        text = words
        tone = critical ? .critical : .hurt
    }

    func landing(at time: Double) -> FightSplashWords {
        var words = self
        words.at = time
        return words
    }

    /// How far it has risen, as a fraction of the stage's height.
    func rise(at seconds: Double) -> Double { 0.05 * FightEase.settling.along(min(1, max(0, (seconds - at) / Self.lasts))) }

    func opacity(at seconds: Double) -> Double {
        let age = seconds - at
        guard age >= 0, age < Self.lasts else { return 0 }
        return min(1, (Self.lasts - age) / 0.25)
    }
}

/// A blow, or a body, as the camera feels it: a knock that dies away at once.
struct FightKnock: Sendable, Equatable {
    let at: Double
    /// Which way, and how hard: a fraction of the stage.
    let push: SIMD2<Double>

    /// The hardest there is.
    static let limit = 0.03

    func nudge(at seconds: Double) -> SIMD2<Double> {
        let age = seconds - at
        guard age > 0, age < 0.5 else { return .zero }
        return push * (sin(age / 0.18 * 2 * .pi) * exp(-age / 0.09) * 1.6)
    }
}

/// Everything there is to draw on the stage at one time.
struct FightMoment: Sendable, Equatable {
    /// Part of the way from one posture into another.
    struct Bearing: Sendable, Equatable {
        let from: FightPosture
        let to: FightPosture
        let part: Double

        static let guarding = Bearing(from: .guarding, to: .guarding, part: 1)
    }

    /// What a new play cut into, and how far the traveller has come out of it.
    struct Leaving: Sendable, Equatable {
        let bearing: Bearing
        let part: Double
        var opponentBearing = Bearing.guarding
    }

    let seconds: Double
    let traveller: FightPlace
    let bearing: Bearing
    let leaving: Leaving?
    let opponent: FightPlace
    /// How far everything on the stage is knocked, as a fraction of it.
    let nudge: SIMD2<Double>
    /// How much closer the camera is than when the fight began.
    let closeness: Double
    let splashes: [FightSplashWords]
    /// How the opponent holds themself, when it is somebody with a body.
    var opponentBearing = Bearing.guarding
}
