import Foundation

/// `it-random-events`: old-school RuneScape's random events, as Ironroad
/// tells them. A **visitor** themed on one skill or a small group of skills
/// arrives on its own, sets one challenge whose target is read from the
/// player's *real* level in that skill, is judged automatically from what the
/// player later actually does, and pays a graded lamp with a chance of its own
/// cosmetic. `docs/product/2026-09-14-random-events.md` is the design; every
/// number here is one of its **Assumption**s and lives on `RandomEventRules`.
///
/// Everything in this file is pure: no I/O, no clock of its own. Where an
/// event's row lives, when the arrival draw runs, how a completion is granted
/// and how the phone attests a Health outing are the server and app nodes'
/// (`it-random-events-server`, `it-random-events-health`); the rules that
/// decide *what* a visitor asks and *whether* an attempt satisfies it are
/// here, so both sides read one implementation.

// MARK: - Vocabulary

/// The six ordinary visitors and the optional private rival.
/// These are stored, so they never change. Three of them are now shown under other
/// names: `quarryman` is the Drystone Waller, `ironbelly` is the Gatepost and
/// `willow` is the Withy.
public enum RandomEventVisitorID: String, Sendable, Equatable, Codable, CaseIterable {
    case floatingLlama = "floating_llama"
    case roadwarden
    case stoker
    case quarryman
    case ironbelly
    case willow
    case rook
}

/// The challenge shapes. Each is set by one visitor, except
/// `efforts_on_skill`, which the Drystone Waller and the Gatepost share.
/// `strength_goal` replaced `volume_on_skill` (Ollie, 2026-09-24): the total
/// weight moved in one sitting was "dumb and hard to deliberately do"; the
/// goal is now a single working set of a target weight for a target number
/// of reps, the way a lifter actually plans a session.
public enum RandomEventTemplateID: String, Sendable, Equatable, Codable, CaseIterable {
    case mindfulSitting = "mindful_sitting"
    case distanceOuting = "distance_outing"
    case pacedDistance = "paced_distance"
    case conditioningOuting = "conditioning_outing"
    case flexibilityOuting = "flexibility_outing"
    case strengthGoal = "strength_goal"
    case effortsOnSkill = "efforts_on_skill"
    case effortsAcrossGroup = "efforts_across_group"
    case rookMatch = "rook_match"
    case coreHold = "core_hold"
}

/// Where an attempt at a challenge can be judged. Lifting challenges read the
/// immutable set trace inside the score commit, as clue scrolls do; Health
/// challenges are judged on the phone, because raw Health data never leaves
/// it. The generator never picks a visitor whose path the caller lacks.
public enum RandomEventJudgingPath: String, Sendable, Equatable, Codable, CaseIterable {
    case serverTrace = "server_trace"
    case deviceHealth = "device_health"
}

/// Design decision RE3: a visitor is themed at the player's level, or, one
/// draw in `stretchChancePercent`, `stretchLevels` above it — and then pays
/// one lamp grade higher.
public enum RandomEventPitch: String, Sendable, Equatable, Codable, CaseIterable {
    case atLevel = "at_level"
    case stretch
}

/// The Drystone Waller's three lifting groups. Core is the Gatepost's alone.
public enum RandomEventLiftingGroup: String, Sendable, Equatable, Codable, CaseIterable {
    case push
    case pull
    case lower

    public var skills: [Skill] {
        switch self {
        case .push: [.chest, .shoulders, .triceps]
        case .pull: [.back, .biceps, .forearms]
        case .lower: [.quads, .hamstrings, .glutes, .calves]
        }
    }
}

/// The four lamp grades, in ascending order, mapped onto the lamp items the
/// session drop table already awards. `next` is the stretch bump; Radiant
/// stays Radiant.
public enum RandomEventLampGrade: Int, Sendable, Equatable, Codable, CaseIterable, Comparable {
    case lesser
    case standard
    case greater
    case radiant

    public var itemID: ItemID {
        switch self {
        case .lesser: "lamp_lesser"
        case .standard: "lamp_standard"
        case .greater: "lamp_greater"
        case .radiant: "lamp_radiant"
        }
    }

    public var next: RandomEventLampGrade {
        RandomEventLampGrade(rawValue: rawValue + 1) ?? self
    }

    public static func < (lhs: RandomEventLampGrade, rhs: RandomEventLampGrade) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - Visitors

/// One visitor: who it is, which skills it is themed on, which challenge
/// shapes it may set, where its attempts are judged, and the cosmetic it
/// carries. `arrivalLine` is flavour for the arrival notification and the
/// card; `farewellLine` is its counterpart for an unfinished departure
/// (Ollie, 2026-09-24: departure stops being silent). What was missed is said
/// beside it, and the visit is kept as failed. Both are instruction-tier copy
/// and are scanned as such.
public struct RandomEventVisitor: Sendable, Equatable, Identifiable {
    public let id: RandomEventVisitorID
    public let name: String
    public let skills: [Skill]
    public let templates: [RandomEventTemplateID]
    public let path: RandomEventJudgingPath
    public let cosmeticItemID: ItemID
    public let arrivalLine: String
    public let farewellLine: String

    public init(
        id: RandomEventVisitorID,
        name: String,
        skills: [Skill],
        templates: [RandomEventTemplateID],
        path: RandomEventJudgingPath,
        cosmeticItemID: ItemID,
        arrivalLine: String,
        farewellLine: String
    ) {
        self.id = id
        self.name = name
        self.skills = skills
        self.templates = templates
        self.path = path
        self.cosmeticItemID = cosmeticItemID
        self.arrivalLine = arrivalLine
        self.farewellLine = farewellLine
    }
}

/// What the visitors are called, one line each. A new name is a new line here
/// and nowhere else: the title, the challenge, the arrival and the farewell are
/// all built from it. A name that begins with "The" is a trade, and reads "the
/// stoker" or "a stoker" inside a sentence, by its last word; any other name is
/// a person's, and reads the same everywhere.
public enum RandomEventVisitorNames {
    public static func name(of id: RandomEventVisitorID) -> String {
        switch id {
        case .floatingLlama: "The Floating Llama"
        case .roadwarden: "The Roadwarden"
        case .stoker: "The Stoker"
        case .quarryman: "The Drystone Waller"
        case .ironbelly: "The Gatepost"
        case .willow: "The Withy"
        case .rook: "Rook"
        }
    }

    /// "the stoker", for the middle of a sentence.
    public static func called(_ name: String) -> String {
        trade(in: name).map { "the \($0)" } ?? name
    }

    /// "a stoker", for a visitor nobody has met yet.
    public static func unmet(_ name: String) -> String {
        trade(in: name).map { ("aeiou".contains($0.prefix(1)) ? "an " : "a ") + $0 } ?? name
    }

    private static func trade(in name: String) -> String? {
        guard name.hasPrefix("The ") else { return nil }
        return name.split(separator: " ").last?.lowercased()
    }
}

public enum RandomEventVisitors {
    /// The line shown under a stretch visit's challenge.
    public static let stretchLine = "It asks more of you than your level would suggest."

    /// The Health visitors behind `HEALTH_VISITORS_ENABLED`, each asking for
    /// minutes of one skill in one sitting. The Roadwarden, who asks for
    /// distance, keeps his own switch.
    public static let healthMinutes: [RandomEventVisitorID] = [.floatingLlama, .stoker, .willow]

    /// `unmet` or `called`, at the start of a sentence.
    private static func opening(_ words: String) -> String { words.prefix(1).uppercased() + words.dropFirst() }
    private static func aVisitor(_ id: RandomEventVisitorID) -> String {
        opening(RandomEventVisitorNames.unmet(RandomEventVisitorNames.name(of: id)))
    }
    private static func theVisitor(_ id: RandomEventVisitorID) -> String {
        opening(RandomEventVisitorNames.called(RandomEventVisitorNames.name(of: id)))
    }

    public static let all: [RandomEventVisitor] = [
        RandomEventVisitor(
            id: .floatingLlama, name: RandomEventVisitorNames.name(of: .floatingLlama), skills: [.prayer],
            templates: [.mindfulSitting], path: .deviceHealth,
            cosmeticItemID: "llama_wool_scarf",
            arrivalLine: "\(aVisitor(.floatingLlama)) drifts down beside you, a little above the ground.",
            farewellLine: "\(theVisitor(.floatingLlama)) drifts off into the mist. Till next time."
        ),
        RandomEventVisitor(
            id: .roadwarden, name: RandomEventVisitorNames.name(of: .roadwarden), skills: [.endurance],
            templates: [.distanceOuting, .pacedDistance], path: .deviceHealth,
            cosmeticItemID: "roadwarden_boots",
            arrivalLine: "\(aVisitor(.roadwarden)) falls into step with you and eyes the horizon.",
            farewellLine: "\(theVisitor(.roadwarden)) moves on. Till next time."
        ),
        RandomEventVisitor(
            id: .stoker, name: RandomEventVisitorNames.name(of: .stoker), skills: [.conditioning],
            templates: [.conditioningOuting], path: .deviceHealth,
            cosmeticItemID: "stoker_gauntlets",
            arrivalLine: "\(aVisitor(.stoker)) looks up from the furnace and hands you the shovel.",
            farewellLine: "\(theVisitor(.stoker)) banks the furnace and moves on. Till next time."
        ),
        RandomEventVisitor(
            id: .quarryman, name: RandomEventVisitorNames.name(of: .quarryman),
            skills: RandomEventLiftingGroup.allCases.flatMap(\.skills),
            templates: [.strengthGoal, .effortsOnSkill, .effortsAcrossGroup], path: .serverTrace,
            cosmeticItemID: "quarryman_ring",
            arrivalLine: "\(aVisitor(.quarryman)) puts down a barrow of stone and looks you over.",
            farewellLine: "\(theVisitor(.quarryman)) hefts his barrow and moves on. Till next time."
        ),
        RandomEventVisitor(
            id: .ironbelly, name: RandomEventVisitorNames.name(of: .ironbelly), skills: [.core],
            templates: [.effortsOnSkill, .coreHold], path: .serverTrace,
            cosmeticItemID: "ironbelly_sash",
            arrivalLine: "\(RandomEventVisitorNames.name(of: .ironbelly)) plants both feet in the road and waits.",
            farewellLine: "\(RandomEventVisitorNames.name(of: .ironbelly)) stands aside and lets you by. Till next time."
        ),
        RandomEventVisitor(
            id: .willow, name: RandomEventVisitorNames.name(of: .willow), skills: [.flexibility],
            templates: [.flexibilityOuting], path: .deviceHealth,
            cosmeticItemID: "willow_wreath",
            arrivalLine: "\(aVisitor(.willow)) bends low over the path, though there is no wind.",
            farewellLine: "\(theVisitor(.willow)) straightens and moves on. Till next time."
        )
    ]

    private static let byID: [RandomEventVisitorID: RandomEventVisitor] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    /// Rook has no ordinary ladder or available cosmetic. The reserved study ID
    /// is never offered, looked up as loot or counted by the shop.
    public static let rook = RandomEventVisitor(id: .rook, name: "Rook", skills: [.endurance],
        templates: [.rookMatch], path: .serverTrace, cosmeticItemID: "rook_plum_knot",
        arrivalLine: "Your rival has a challenge for you.", farewellLine: "Till next time.")
    public static func visitor(for id: RandomEventVisitorID) -> RandomEventVisitor {
        // swiftlint:disable:next force_unwrapping
        id == .rook ? rook : byID[id]!
    }
}

extension RandomEventVisitor {
    /// What the visitor says when the challenge was not met, before the
    /// farewell. It won and enjoys it (Ollie, 29 December 2026: "it can
    /// celebrate at the end and cheer"). About the challenge and the lamp it
    /// keeps, never about the player's body, and no comfort in it.
    public var failureLine: String {
        switch id {
        case .floatingLlama: "Stillness beat you! I keep the lamp, and I never even landed."
        case .roadwarden: "Ha! The road won, and my lamp goes on down it with me."
        case .stoker: "Ha! My furnace burned longer than you did. I keep the lamp!"
        case .quarryman: "Ha! My wall still stands, and the lamp goes home in my barrow."
        case .ironbelly: "Ha! I did not move, and neither did my lamp."
        case .rook: "My lamp. I’ll put that in the book!"
        case .willow: "The wind never beat me, and neither did you. I keep the lamp!"
        }
    }
}

// MARK: - Ladders

/// Level to physical quantity: anchors joined by straight lines, clamped at
/// both ends. The design fixes anchors at levels 1, 25, 50, 75 and 99; the
/// type only requires strictly rising levels.
public struct RandomEventLadder: Sendable, Equatable {
    public struct Anchor: Sendable, Equatable {
        public let level: Int
        public let value: Double

        public init(level: Int, value: Double) {
            self.level = level
            self.value = value
        }
    }

    public let anchors: [Anchor]

    public init(anchors: [Anchor]) {
        self.anchors = anchors
    }

    public init(_ anchors: [(level: Int, value: Double)]) {
        self.anchors = anchors.map { Anchor(level: $0.level, value: $0.value) }
    }

    /// The ladder's value at `level`. Below the first anchor reads the first;
    /// above the last reads the last. An empty ladder reads zero.
    public func value(atLevel level: Int) -> Double {
        guard let first = anchors.first, let last = anchors.last else { return 0 }
        if level <= first.level { return first.value }
        if level >= last.level { return last.value }
        for (lower, upper) in zip(anchors, anchors.dropFirst()) where level <= upper.level {
            let span = Double(upper.level - lower.level)
            let along = Double(level - lower.level) / span
            return lower.value + (upper.value - lower.value) * along
        }
        return last.value
    }

    /// At least two anchors, strictly rising levels inside 1...99, finite
    /// non-negative values, and values that never change direction (a ladder
    /// may rise, like minutes, or fall, like a time cap, never both).
    public var isWellFormed: Bool {
        guard anchors.count >= 2 else { return false }
        guard anchors.allSatisfy({
            $0.value.isFinite && $0.value >= 0
                && (LevelCurve.minimumLevel...LevelCurve.maximumLevel).contains($0.level)
        }) else { return false }
        var direction = 0
        for (lower, upper) in zip(anchors, anchors.dropFirst()) {
            guard upper.level > lower.level else { return false }
            let step = upper.value > lower.value ? 1 : (upper.value < lower.value ? -1 : 0)
            if step != 0 {
                if direction == 0 { direction = step } else if direction != step { return false }
            }
        }
        return true
    }
}

// MARK: - Rules

/// Every number a visitor's arrival, theme, target, judging or reward ever
/// reads. **Assumption**, all of it: the design records the reasoning behind
/// each figure and expects Ollie to move them.
public struct RandomEventRules: Sendable, Equatable {
    /// The eleven ladders of the design's table, one field each.
    public struct Ladders: Sendable, Equatable {
        /// The Floating Llama: minutes of one mindful sitting.
        public var prayerSittingMinutes: RandomEventLadder
        /// The Roadwarden: metres covered in one outing.
        public var enduranceOutingMetres: RandomEventLadder
        /// The Roadwarden: minutes allowed for `pacedDistanceMetres`.
        public var pacedDistanceMinutes: RandomEventLadder
        /// The Stoker: minutes of Conditioning in one outing.
        public var conditioningOutingMinutes: RandomEventLadder
        /// The Withy: minutes of Flexibility in one outing.
        public var flexibilityOutingMinutes: RandomEventLadder
        /// The Drystone Waller's `strength_goal`: an e1RM ratio (a multiple of body
        /// mass) for a large skill, at the level the challenge is set. This
        /// value IS the e1RM ratio — `EventStrengthGoalTemplate.parameters`
        /// converts it to the actual working-set weight exactly once, with
        /// the Epley formula `LiftingXP.estimatedOneRepMax` already inverts,
        /// for `strengthGoalRepsLarge` reps; a small skill reads
        /// `strengthGoalSmallSkillShare` of the ratio and
        /// `strengthGoalRepsSmall` reps instead. Do not pre-convert these
        /// entries to a rep weight before storing them here — that produced
        /// a real bug (PR #168 review, 2026-09-24: the ladder held a
        /// 5-rep-weight fraction, `EventStrengthGoalTemplate` converted it
        /// again, and level 50 asked roughly 0.84× body mass instead of the
        /// 1.0× it claimed). Anchored at level 50 to exactly reproduce
        /// `StrengthStandardsRegistry`'s "Bodyweight bench" and "Bodyweight
        /// overhead press" (each 1.0× body mass e1RM) as a 5-rep top set,
        /// and at level 99 to a commonly cited "advanced" strength-standard
        /// reading (~1.5× body mass e1RM on a main compound lift) — the
        /// design's "top few per cent after five years" is not sourced to
        /// an exact percentile table, so treat 99 as ambitious rather than
        /// precise. **Open question for Ollie**, not yet his call: one
        /// generic ratio is used for every large skill, so it lands unevenly
        /// against `StrengthStandardsRegistry`'s own per-lift standards —
        /// Glutes and Quads are under-asked (Hevy tags Deadlift and Hip
        /// Thrust glutes-primary and Leg Press quadriceps-primary, so they
        /// count there, not toward Back or against the registry's 2.0×/1.5×
        /// figures; PR #168 second review, 2026-09-24 — an earlier version of
        /// this note wrongly named Back as the under-asked skill) and
        /// Shoulders is over-asked (only a press or a raise is
        /// shoulders-primary). Per-skill ratios are the more honest fix, but
        /// cannot simply copy the registry's numbers across: the registry is
        /// keyed by lift, the judge by exercise tag.
        /// `docs/product/2026-09-14-random-events.md` shows the worked table
        /// and this open question in full.
        public var strengthGoalBodyMassRatio: RandomEventLadder
        /// Scored efforts for one large skill in one sitting.
        public var effortsOnLargeSkill: RandomEventLadder
        /// Scored efforts for one small skill in one sitting.
        public var effortsOnSmallSkill: RandomEventLadder
        /// Distinct scored efforts touching any skill of a group, one sitting.
        public var effortsAcrossGroup: RandomEventLadder
        /// The Gatepost: seconds held across Core efforts in one sitting.
        public var coreHoldSeconds: RandomEventLadder

        public init(
            prayerSittingMinutes: RandomEventLadder = RandomEventLadder([(1, 5), (25, 12), (50, 20), (75, 30), (99, 45)]),
            enduranceOutingMetres: RandomEventLadder = RandomEventLadder([(1, 3_000), (25, 5_000), (50, 8_000), (75, 12_000), (99, 18_000)]),
            pacedDistanceMinutes: RandomEventLadder = RandomEventLadder([(1, 40), (25, 33), (50, 28), (75, 24), (99, 20)]),
            conditioningOutingMinutes: RandomEventLadder = RandomEventLadder([(1, 6), (25, 12), (50, 20), (75, 30), (99, 40)]),
            flexibilityOutingMinutes: RandomEventLadder = RandomEventLadder([(1, 10), (25, 20), (50, 30), (75, 45), (99, 60)]),
            strengthGoalBodyMassRatio: RandomEventLadder = RandomEventLadder([(1, 0.40), (25, 0.65), (50, 1.00), (75, 1.25), (99, 1.50)]),
            effortsOnLargeSkill: RandomEventLadder = RandomEventLadder([(1, 6), (25, 10), (50, 14), (75, 18), (99, 22)]),
            effortsOnSmallSkill: RandomEventLadder = RandomEventLadder([(1, 4), (25, 7), (50, 10), (75, 13), (99, 16)]),
            effortsAcrossGroup: RandomEventLadder = RandomEventLadder([(1, 10), (25, 16), (50, 22), (75, 28), (99, 34)]),
            coreHoldSeconds: RandomEventLadder = RandomEventLadder([(1, 60), (25, 150), (50, 240), (75, 360), (99, 480)])
        ) {
            self.prayerSittingMinutes = prayerSittingMinutes
            self.enduranceOutingMetres = enduranceOutingMetres
            self.pacedDistanceMinutes = pacedDistanceMinutes
            self.conditioningOutingMinutes = conditioningOutingMinutes
            self.flexibilityOutingMinutes = flexibilityOutingMinutes
            self.strengthGoalBodyMassRatio = strengthGoalBodyMassRatio
            self.effortsOnLargeSkill = effortsOnLargeSkill
            self.effortsOnSmallSkill = effortsOnSmallSkill
            self.effortsAcrossGroup = effortsAcrossGroup
            self.coreHoldSeconds = coreHoldSeconds
        }

        public var all: [RandomEventLadder] {
            [
                prayerSittingMinutes, enduranceOutingMetres, pacedDistanceMinutes,
                conditioningOutingMinutes, flexibilityOutingMinutes, strengthGoalBodyMassRatio,
                effortsOnLargeSkill, effortsOnSmallSkill, effortsAcrossGroup, coreHoldSeconds
            ]
        }
    }

    /// Chance, per scored session, that a visitor arrives when one may.
    /// Opt in only on a compatible practice server. No production composition enables this.
    public var rookVisitsEnabled = false
    public var arrivalChancePercent: Int
    /// No visitor arrives within this many days of the last arrival.
    public var minimumDaysBetweenArrivals: Double
    /// How many visitors may be live (arrived, neither completed nor departed)
    /// at once. Counted on its own, never shared with clue scrolls.
    public var maximumLiveEvents: Int
    /// Days a visitor waits before leaving silently; `nil` never leaves. The
    /// one rule the design flags for Ollie first.
    public var windowDays: Double?
    /// The history window a skill must have been trained inside to theme a
    /// visit; the same 90 days clue scrolls read.
    public var historyDays: Double
    /// Chance a visit is a stretch (RE3), and how many levels it adds.
    public var stretchChancePercent: Int
    public var stretchLevels: Int
    /// Chance the visitor's cosmetic rides along, when it is not yet owned.
    public var cosmeticChancePercent: Int
    /// Relative weights of the four grades, in `RandomEventLampGrade` order.
    /// They need not sum to one hundred; the draw is over their sum.
    public var lampGradeWeights: [Int]
    /// The Roadwarden's paced challenge: the fixed distance, and the level
    /// from which it may be set at all.
    public var pacedDistanceMetres: Int
    public var pacedDistanceMinimumLevel: Int
    /// A small skill's `strength_goal` ratio is this share of the large
    /// ladder's, on top of reading `strengthGoalRepsSmall` instead of
    /// `strengthGoalRepsLarge`.
    public var strengthGoalSmallSkillShare: Double
    /// The target rep count for a large and a small skill's `strength_goal`
    /// working set; a small skill asks more reps at a lighter multiple, so
    /// the ask stays sane for an isolation movement (Ollie, 2026-09-24).
    public var strengthGoalRepsLarge: Int
    public var strengthGoalRepsSmall: Int
    /// Lifting skills that may receive a `strength_goal` challenge at all.
    /// Core and forearms are out: their work is often unloaded, so the trace
    /// would read no qualifying weighted set however hard the sitting was.
    public var strengthGoalSkills: Set<Skill>
    /// Lifting skills whose targets read the large ladders.
    public var largeSkills: Set<Skill>
    /// A group challenge needs at least this many of the group's skills
    /// trained inside `historyDays`.
    public var minimumTrainedSkillsForGroup: Int
    /// Rounding units. Every target is rounded half up to one of these and is
    /// never below one unit. `strengthGoalRoundingDeciKilograms` is in tenths
    /// of a kilogram — 25 is a loadable 2.5 kg plate step (Ollie,
    /// 2026-09-24) — the same reason `distanceRoundingMetres` carries a
    /// kilometre target in metres: `RandomEventParameters.target` is an
    /// `Int`, so a half-plate result such as 57.5 kg is held as 575 and
    /// `RandomEventCopy.kilograms` renders it back with the decimal.
    public var strengthGoalRoundingDeciKilograms: Double
    public var distanceRoundingMetres: Double
    public var holdRoundingSeconds: Double
    public var ladders: Ladders

    public init(
        arrivalChancePercent: Int = 8,
        minimumDaysBetweenArrivals: Double = 5,
        maximumLiveEvents: Int = 1,
        windowDays: Double? = 14,
        historyDays: Double = 90,
        stretchChancePercent: Int = 25,
        stretchLevels: Int = 10,
        cosmeticChancePercent: Int = 15,
        lampGradeWeights: [Int] = [60, 27, 10, 3],
        pacedDistanceMetres: Int = 5_000,
        pacedDistanceMinimumLevel: Int = 20,
        strengthGoalSmallSkillShare: Double = 0.6,
        strengthGoalRepsLarge: Int = 5,
        strengthGoalRepsSmall: Int = 8,
        strengthGoalSkills: Set<Skill> = [.chest, .back, .shoulders, .biceps, .triceps, .quads, .hamstrings, .glutes, .calves],
        largeSkills: Set<Skill> = [.chest, .back, .shoulders, .quads, .hamstrings, .glutes],
        minimumTrainedSkillsForGroup: Int = 2,
        strengthGoalRoundingDeciKilograms: Double = 25,
        distanceRoundingMetres: Double = 500,
        holdRoundingSeconds: Double = 15,
        ladders: Ladders = Ladders()
    ) {
        self.arrivalChancePercent = arrivalChancePercent
        self.minimumDaysBetweenArrivals = minimumDaysBetweenArrivals
        self.maximumLiveEvents = maximumLiveEvents
        self.windowDays = windowDays
        self.historyDays = historyDays
        self.stretchChancePercent = stretchChancePercent
        self.stretchLevels = stretchLevels
        self.cosmeticChancePercent = cosmeticChancePercent
        self.lampGradeWeights = lampGradeWeights
        self.pacedDistanceMetres = pacedDistanceMetres
        self.pacedDistanceMinimumLevel = pacedDistanceMinimumLevel
        self.strengthGoalSmallSkillShare = strengthGoalSmallSkillShare
        self.strengthGoalRepsLarge = strengthGoalRepsLarge
        self.strengthGoalRepsSmall = strengthGoalRepsSmall
        self.strengthGoalSkills = strengthGoalSkills
        self.largeSkills = largeSkills
        self.minimumTrainedSkillsForGroup = minimumTrainedSkillsForGroup
        self.strengthGoalRoundingDeciKilograms = strengthGoalRoundingDeciKilograms
        self.distanceRoundingMetres = distanceRoundingMetres
        self.holdRoundingSeconds = holdRoundingSeconds
        self.ladders = ladders
    }

    public static let `default` = RandomEventRules()

    public static let secondsPerDay: Double = 86_400

    public enum ValidationError: Error, Sendable, Equatable {
        case invalidArrivalChance
        case invalidMinimumDaysBetweenArrivals
        case invalidMaximumLiveEvents
        case invalidWindowDays
        case invalidHistoryDays
        case invalidStretchChance
        case invalidStretchLevels
        case invalidCosmeticChance
        case invalidLampGradeWeights
        case invalidPacedDistance
        case invalidPacedDistanceMinimumLevel
        case invalidStrengthGoalSmallSkillShare
        case invalidStrengthGoalReps
        case invalidStrengthGoalSkills
        case invalidMinimumTrainedSkillsForGroup
        case invalidRounding
        case invalidLadder
    }

    /// Refuses a rules value that could trap, divide by zero, or set a target
    /// of nothing. A throwing method rather than an `init` precondition, the
    /// same reason `ClueScrollRules.validate()` gives.
    public func validate() throws(ValidationError) {
        guard (0...100).contains(arrivalChancePercent) else { throw .invalidArrivalChance }
        guard minimumDaysBetweenArrivals.isFinite, minimumDaysBetweenArrivals >= 0 else {
            throw .invalidMinimumDaysBetweenArrivals
        }
        guard maximumLiveEvents > 0 else { throw .invalidMaximumLiveEvents }
        if let windowDays {
            guard windowDays.isFinite, windowDays > 0 else { throw .invalidWindowDays }
        }
        guard historyDays.isFinite, historyDays > 0 else { throw .invalidHistoryDays }
        guard (0...100).contains(stretchChancePercent) else { throw .invalidStretchChance }
        guard stretchLevels >= 0 else { throw .invalidStretchLevels }
        guard (0...100).contains(cosmeticChancePercent) else { throw .invalidCosmeticChance }
        guard lampGradeWeights.count == RandomEventLampGrade.allCases.count,
              lampGradeWeights.allSatisfy({ $0 >= 0 }),
              lampGradeWeights.reduce(0, +) > 0
        else { throw .invalidLampGradeWeights }
        guard pacedDistanceMetres > 0 else { throw .invalidPacedDistance }
        guard (LevelCurve.minimumLevel...LevelCurve.maximumLevel).contains(pacedDistanceMinimumLevel) else {
            throw .invalidPacedDistanceMinimumLevel
        }
        guard strengthGoalSmallSkillShare.isFinite, strengthGoalSmallSkillShare > 0, strengthGoalSmallSkillShare <= 1 else {
            throw .invalidStrengthGoalSmallSkillShare
        }
        guard strengthGoalRepsLarge > 0, strengthGoalRepsSmall > 0 else { throw .invalidStrengthGoalReps }
        guard strengthGoalSkills.allSatisfy(\.isLifting), largeSkills.allSatisfy(\.isLifting) else {
            throw .invalidStrengthGoalSkills
        }
        guard minimumTrainedSkillsForGroup > 0 else { throw .invalidMinimumTrainedSkillsForGroup }
        for unit in [strengthGoalRoundingDeciKilograms, distanceRoundingMetres, holdRoundingSeconds] {
            guard unit.isFinite, unit >= 1 else { throw .invalidRounding }
        }
        guard ladders.all.allSatisfy(\.isWellFormed) else { throw .invalidLadder }
    }

    /// Rounds `value` half up to a multiple of `unit`, never below one unit.
    /// The one rounding rule every target shares.
    public static func round(_ value: Double, toUnit unit: Double) -> Int {
        guard value.isFinite, unit.isFinite, unit > 0 else { return 0 }
        let units = (value / unit + 0.5).rounded(.down)
        return Int(max(1, units) * unit)
    }
}

// MARK: - Inputs

/// What the generator knows about the player at the moment of a draw. The
/// caller assembles it from `/skills`, the lifting history window, body mass,
/// the bag and its own judging capability; nothing here is read from I/O.
public struct RandomEventContext: Sendable, Equatable {
    /// Current level per skill, after decay. A missing skill is level 1.
    public let levelsBySkill: [Skill: Int]
    /// Skills with at least one scored session inside `rules.historyDays`.
    public let trainedSkills: Set<Skill>
    /// Whether any scored Core effort inside the window carried a duration.
    /// Without one the Gatepost never sets a hold.
    public let coreHoldSeenInWindow: Bool
    /// The seven-day rolling body mass, or nil when none is known. Without
    /// it no volume challenge can be set.
    public let bodyMassKilograms: Double?
    /// Cosmetics already in the bag or worn; a visitor never offers one again.
    public let ownedCosmetics: Set<ItemID>
    /// The judging paths the caller can honour. The server passes
    /// `[.serverTrace]` until the phone can judge Health outings.
    public let availablePaths: Set<RandomEventJudgingPath>

    public init(
        levelsBySkill: [Skill: Int],
        trainedSkills: Set<Skill>,
        coreHoldSeenInWindow: Bool = false,
        bodyMassKilograms: Double? = nil,
        ownedCosmetics: Set<ItemID> = [],
        availablePaths: Set<RandomEventJudgingPath> = Set(RandomEventJudgingPath.allCases)
    ) {
        self.levelsBySkill = levelsBySkill
        self.trainedSkills = trainedSkills
        self.coreHoldSeenInWindow = coreHoldSeenInWindow
        self.bodyMassKilograms = bodyMassKilograms
        self.ownedCosmetics = ownedCosmetics
        self.availablePaths = availablePaths
    }

    public func level(of skill: Skill) -> Int {
        min(max(levelsBySkill[skill] ?? LevelCurve.minimumLevel, LevelCurve.minimumLevel), LevelCurve.maximumLevel)
    }
}

/// One instantiated challenge's drawn values. `skill` is set for a
/// single-skill challenge, `skills` for a group; `target` is always in the
/// template's countable unit (minutes, metres, tenths of a kilogram, efforts
/// or seconds — `strength_goal`'s target is deci-kilograms, the same reason
/// `distance_outing`'s is metres rather than kilometres, so a half-plate
/// result survives an `Int`); `limitMinutes` is set only by `paced_distance`,
/// `reps` only by `strength_goal`.
public struct RandomEventParameters: Sendable, Equatable, Codable {
    public let skill: Skill?
    public let skills: [Skill]
    public let target: Int
    public let limitMinutes: Int
    /// The target rep count for `strength_goal` (Ollie, 2026-09-24). Absent
    /// from every payload written before that template existed, so decoding
    /// defaults it to 0 rather than throwing — see `init(from:)`.
    public let reps: Int

    public init(skill: Skill? = nil, skills: [Skill] = [], target: Int, limitMinutes: Int = 0, reps: Int = 0) {
        self.skill = skill
        self.skills = skills
        self.target = target
        self.limitMinutes = limitMinutes
        self.reps = reps
    }

    private enum CodingKeys: String, CodingKey {
        case skill, skills, target, limitMinutes, reps
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        skill = try c.decodeIfPresent(Skill.self, forKey: .skill)
        skills = try c.decodeIfPresent([Skill].self, forKey: .skills) ?? []
        target = try c.decode(Int.self, forKey: .target)
        limitMinutes = try c.decodeIfPresent(Int.self, forKey: .limitMinutes) ?? 0
        reps = try c.decodeIfPresent(Int.self, forKey: .reps) ?? 0
    }

    /// Every skill the challenge concerns, single or group.
    public var themedSkills: [Skill] {
        if let skill { return [skill] }
        return skills
    }
}

// MARK: - Attempts

/// One lifting sitting as the judge reads it: every scored set with the
/// skills it was attributed to, its volume and any held duration. Built from
/// the same `WorkoutDetailPayload` the score commit already assembles, so a
/// set feeding two skills is one effort here (unlike per-skill counts, where
/// it counts for each) — the group template needs that distinction.
public struct RandomEventSession: Sendable, Equatable {
    public struct Effort: Sendable, Equatable {
        public let skills: Set<Skill>
        /// Whichever skill this set's home exercise is primarily for — the
        /// exercise template's own tagged main muscle (read from
        /// `WorkoutExercisePayload.primarySkill`, Hevy's own designation of
        /// the compound lift's main muscle), not one it merely also touches,
        /// and never the largest *scored* XP share: that scales by the
        /// player's own level and equipment, so the "biggest" share can name
        /// a different muscle depending who is lifting it (PR #168 review,
        /// 2026-09-24 — a Romanian deadlift's XP share can read Back ahead
        /// of Hamstrings for a back-heavy player, even though Hevy tags the
        /// exercise Hamstrings-primary). `nil` when that is not known: a
        /// hand-built `Effort` naming more than one skill and never saying,
        /// or a set whose exercise's tagged primary is not even one of this
        /// set's own attributed skills. Defaults to the one skill in
        /// `skills` when there is exactly one, so existing single-skill call
        /// sites need not pass it. `strength_goal` reads this rather than
        /// `skills.contains`: without it, a heavy bench set that merely also
        /// credits triceps would satisfy a Triceps goal by accident, which
        /// is the opposite of Ollie's "something the user can find intuitive
        /// and set out to do" (2026-09-24).
        public let primarySkill: Skill?
        /// True unless the exercise's own template says the set's logged
        /// weight is not the load actually lifted — an assisted, bodyweight
        /// or weighted-bodyweight exercise, where `weightKilograms` means
        /// something else entirely (an assisted pull-up's number is the
        /// *counterweight*, so more of it is an easier set, not a heavier
        /// one). Defaults to `true` so existing call sites that already know
        /// their number is a real weight lifted need not pass it.
        /// `strength_goal` reads this so an assisted set never completes a
        /// goal that assistance made easier, not harder (PR #168 review,
        /// 2026-09-24).
        public let isWeightAndReps: Bool
        /// The set's own weight and reps, for `strength_goal`'s "one working
        /// set at a target weight for a target rep count" judge — the total
        /// `volumeKilograms` alone cannot tell a heavy single from a light
        /// set of many, and the challenge needs both at once.
        public let weightKilograms: Double
        public let repetitions: Double
        public let volumeKilograms: Double
        public let holdSeconds: Double

        public init(
            skills: Set<Skill>, primarySkill: Skill? = nil, isWeightAndReps: Bool = true,
            weightKilograms: Double = 0, repetitions: Double = 0,
            volumeKilograms: Double, holdSeconds: Double
        ) {
            self.skills = skills
            self.primarySkill = primarySkill ?? (skills.count == 1 ? skills.first : nil)
            self.isWeightAndReps = isWeightAndReps
            self.weightKilograms = weightKilograms
            self.repetitions = repetitions
            self.volumeKilograms = volumeKilograms
            self.holdSeconds = holdSeconds
        }
    }

    public let efforts: [Effort]

    public init(efforts: [Effort]) {
        self.efforts = efforts
    }

    public static func from(workout: WorkoutDetailPayload) -> RandomEventSession {
        var efforts: [Effort] = []
        for exercise in workout.exercises {
            for set in exercise.sets where set.isScored {
                let skills = Set(set.attributions.compactMap { Skill(rawValue: $0.skill) })
                guard !skills.isEmpty else { continue }
                // The exercise's own tagged primary muscle wins when it is
                // actually one of this set's attributed skills; a set naming
                // exactly one skill is unambiguous regardless of any tag.
                // Never the largest *scored* XP share, which scales by the
                // player's own level and equipment and so is not a property
                // of the exercise at all (PR #168 review, 2026-09-24).
                let primarySkill: Skill?
                if let tagged = exercise.primarySkill, skills.contains(tagged) {
                    primarySkill = tagged
                } else if skills.count == 1 {
                    primarySkill = skills.first
                } else {
                    primarySkill = nil
                }
                let weight = max(0, set.weightKilograms ?? 0)
                let reps = max(0, set.repetitions ?? 0)
                let volume = max(0, (set.weightKilograms ?? 0) * (set.repetitions ?? 0))
                let hold = max(0, set.durationSeconds ?? 0)
                efforts.append(Effort(
                    skills: skills, primarySkill: primarySkill, isWeightAndReps: exercise.isWeightAndReps,
                    weightKilograms: weight.isFinite ? weight : 0,
                    repetitions: reps.isFinite ? reps : 0, volumeKilograms: volume.isFinite ? volume : 0,
                    holdSeconds: hold.isFinite ? hold : 0
                ))
            }
        }
        return RandomEventSession(efforts: efforts)
    }

    public func effortCount(for skill: Skill) -> Int {
        efforts.filter { $0.skills.contains(skill) }.count
    }

    public func effortCount(touchingAnyOf skills: Set<Skill>) -> Int {
        efforts.filter { !$0.skills.isDisjoint(with: skills) }.count
    }

    public func volumeKilograms(for skill: Skill) -> Double {
        efforts.filter { $0.skills.contains(skill) }.reduce(0) { $0 + $1.volumeKilograms }
    }

    /// The heaviest set whose *main* muscle is `skill` and that also reached
    /// `reps` — a set that heavy but short on reps, or long on reps but
    /// light, never qualifies, and nor does a set that merely also credits
    /// `skill` as a secondary muscle; `strength_goal` needs both weight and
    /// reps on a set this skill actually leads (Ollie, 2026-09-24: a goal
    /// "the user can find intuitive and set out to do", not one met by
    /// accident on an exercise for a different muscle). Nor does a set whose
    /// exercise is not `weight_reps` — an assisted set's logged weight is
    /// the counterweight, not the load lifted, so more of it is an easier
    /// set, and it must never look like a heavier one (PR #168 review,
    /// 2026-09-24). Zero when no set qualifies.
    public func bestWeightKilograms(for skill: Skill, atLeastReps reps: Int) -> Double {
        efforts.filter { $0.primarySkill == skill && $0.isWeightAndReps && $0.repetitions >= Double(reps) }
            .map(\.weightKilograms).max() ?? 0
    }

    public func holdSeconds(for skill: Skill) -> Double {
        efforts.filter { $0.skills.contains(skill) }.reduce(0) { $0 + $1.holdSeconds }
    }
}

/// One Health-fed outing as the phone will judge it: the skill the phone
/// classified it as (a mindful session is Prayer), its minutes, and its
/// distance when the workout carried one. Only the finished figures ever
/// leave the phone, as an attested completion.
public struct RandomEventOuting: Sendable, Equatable {
    public let skill: Skill
    public let minutes: Double
    public let distanceMetres: Double?

    public init(skill: Skill, minutes: Double, distanceMetres: Double? = nil) {
        self.skill = skill
        self.minutes = minutes
        self.distanceMetres = distanceMetres
    }

    /// A sitting timed in seconds, to the nearest whole one: a meditation or a
    /// class set for twenty minutes is twenty, though its two ends are kept to
    /// the thousandth and may come out a hair under.
    public init(skill: Skill, seconds: Double) {
        self.init(skill: skill, minutes: seconds.rounded() / 60)
    }

    /// The one skill a recorded outing's minutes count for, from what it paid:
    /// the largest of the three a Health visitor is themed on. The phone and
    /// the server both ask here, so they never disagree. Lifting shares are
    /// left out, so Pilates, half Core and half Flexibility, is Flexibility,
    /// and a run too long to be Conditioning is Endurance and never both.
    public static func mainSkill(paying baseXP: [Skill: Double]) -> Skill? {
        var main: (skill: Skill, xp: Double)?
        for skill in [Skill.endurance, .conditioning, .flexibility] {
            guard let xp = baseXP[skill], xp.isFinite, xp > (main?.xp ?? 0) else { continue }
            main = (skill, xp)
        }
        return main?.skill
    }
}

/// An attempt's standing against a challenge. `progress` is in the target's
/// unit for the card's countable display; `satisfied` is the completion
/// decision, made here rather than by comparing `progress` to `target`,
/// because a paced challenge has a time cap the count alone cannot express.
public struct RandomEventJudgement: Sendable, Equatable {
    public let progress: Int
    public let satisfied: Bool

    public init(progress: Int, satisfied: Bool) {
        self.progress = progress
        self.satisfied = satisfied
    }

    public static let none = RandomEventJudgement(progress: 0, satisfied: false)
}

// MARK: - Templates

/// A registered challenge shape: whether it can be set for a visitor given
/// the player's context, which skills it concerns, its target at a level,
/// its condition text, and how an attempt scores against it.
public protocol RandomEventTemplate: Sendable {
    var id: RandomEventTemplateID { get }
    var path: RandomEventJudgingPath { get }

    /// The skills this instance would concern, drawn from the visitor's, or
    /// nil when no valid choice exists (the template is then skipped).
    func chooseSkills(
        stream: inout SeededStream,
        visitor: RandomEventVisitor,
        context: RandomEventContext,
        rules: RandomEventRules
    ) -> [Skill]?

    /// The concrete parameters at `targetLevel`, or nil when none can be set.
    func parameters(
        skills: [Skill],
        targetLevel: Int,
        context: RandomEventContext,
        rules: RandomEventRules
    ) -> RandomEventParameters?

    /// UK English, quest-tier copy: a skill and a number, never a movement,
    /// a schedule or a session.
    func conditionText(params: RandomEventParameters) -> String

    func judge(params: RandomEventParameters, session: RandomEventSession) -> RandomEventJudgement
    func judge(params: RandomEventParameters, outing: RandomEventOuting) -> RandomEventJudgement
}

extension RandomEventTemplate {
    public func judge(params: RandomEventParameters, session: RandomEventSession) -> RandomEventJudgement { .none }
    public func judge(params: RandomEventParameters, outing: RandomEventOuting) -> RandomEventJudgement { .none }
}

/// Shared by the four single-skill Health templates.
private func chooseSingleTrainedSkill(
    stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext
) -> [Skill]? {
    let pool = visitor.skills.filter { context.trainedSkills.contains($0) }
    guard !pool.isEmpty else { return nil }
    return [pool[stream.draw(0, pool.count - 1)]]
}

private func wholeMinutes(_ minutes: Double) -> Int {
    guard minutes.isFinite, minutes > 0 else { return 0 }
    return Int(minutes.rounded(.down))
}

/// "Sit with the llama for {n} minutes in one sitting."
struct EventMindfulSittingTemplate: RandomEventTemplate {
    let id: RandomEventTemplateID = .mindfulSitting
    let path: RandomEventJudgingPath = .deviceHealth

    func chooseSkills(stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext, rules: RandomEventRules) -> [Skill]? {
        chooseSingleTrainedSkill(stream: &stream, visitor: visitor, context: context)
    }

    func parameters(skills: [Skill], targetLevel: Int, context: RandomEventContext, rules: RandomEventRules) -> RandomEventParameters? {
        guard let skill = skills.first else { return nil }
        let minutes = RandomEventRules.round(rules.ladders.prayerSittingMinutes.value(atLevel: targetLevel), toUnit: 1)
        return RandomEventParameters(skill: skill, target: minutes)
    }

    func conditionText(params: RandomEventParameters) -> String {
        "Sit with \(RandomEventCopy.called(.floatingLlama)) for \(params.target) minutes in one sitting"
    }

    func judge(params: RandomEventParameters, outing: RandomEventOuting) -> RandomEventJudgement {
        guard outing.skill == params.skill else { return .none }
        let minutes = wholeMinutes(outing.minutes)
        return RandomEventJudgement(progress: minutes, satisfied: minutes >= params.target)
    }
}

/// "Cover {d} km in one outing."
struct EventDistanceOutingTemplate: RandomEventTemplate {
    let id: RandomEventTemplateID = .distanceOuting
    let path: RandomEventJudgingPath = .deviceHealth

    func chooseSkills(stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext, rules: RandomEventRules) -> [Skill]? {
        chooseSingleTrainedSkill(stream: &stream, visitor: visitor, context: context)
    }

    func parameters(skills: [Skill], targetLevel: Int, context: RandomEventContext, rules: RandomEventRules) -> RandomEventParameters? {
        guard let skill = skills.first else { return nil }
        let metres = RandomEventRules.round(
            rules.ladders.enduranceOutingMetres.value(atLevel: targetLevel), toUnit: rules.distanceRoundingMetres
        )
        return RandomEventParameters(skill: skill, target: metres)
    }

    func conditionText(params: RandomEventParameters) -> String {
        "Cover \(RandomEventCopy.kilometres(metres: params.target)) km in one outing"
    }

    func judge(params: RandomEventParameters, outing: RandomEventOuting) -> RandomEventJudgement {
        guard outing.skill == params.skill, let distance = outing.distanceMetres, distance.isFinite, distance > 0 else {
            return .none
        }
        let metres = Int(distance.rounded(.down))
        return RandomEventJudgement(progress: metres, satisfied: metres >= params.target)
    }
}

/// "Cover 5 km inside {m} minutes." Only from `pacedDistanceMinimumLevel`:
/// below it the distance ladder itself sits under the paced distance.
struct EventPacedDistanceTemplate: RandomEventTemplate {
    let id: RandomEventTemplateID = .pacedDistance
    let path: RandomEventJudgingPath = .deviceHealth

    func chooseSkills(stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext, rules: RandomEventRules) -> [Skill]? {
        let pool = visitor.skills.filter {
            context.trainedSkills.contains($0) && context.level(of: $0) >= rules.pacedDistanceMinimumLevel
        }
        guard !pool.isEmpty else { return nil }
        return [pool[stream.draw(0, pool.count - 1)]]
    }

    func parameters(skills: [Skill], targetLevel: Int, context: RandomEventContext, rules: RandomEventRules) -> RandomEventParameters? {
        guard let skill = skills.first, targetLevel >= rules.pacedDistanceMinimumLevel else { return nil }
        let minutes = RandomEventRules.round(rules.ladders.pacedDistanceMinutes.value(atLevel: targetLevel), toUnit: 1)
        return RandomEventParameters(skill: skill, target: rules.pacedDistanceMetres, limitMinutes: minutes)
    }

    func conditionText(params: RandomEventParameters) -> String {
        "Cover \(RandomEventCopy.kilometres(metres: params.target)) km inside \(params.limitMinutes) minutes"
    }

    /// Progress is the distance; satisfaction needs the distance *and* the
    /// clock. An outing longer than the cap never satisfies, however far it
    /// went, and a longer outing's pace is not extrapolated to 5 km.
    func judge(params: RandomEventParameters, outing: RandomEventOuting) -> RandomEventJudgement {
        guard outing.skill == params.skill, let distance = outing.distanceMetres, distance.isFinite, distance > 0,
              outing.minutes.isFinite, outing.minutes > 0
        else { return .none }
        let metres = Int(distance.rounded(.down))
        let satisfied = metres >= params.target && outing.minutes <= Double(params.limitMinutes)
        return RandomEventJudgement(progress: metres, satisfied: satisfied)
    }
}

/// "Give the stoker {n} minutes of Conditioning in one outing."
struct EventConditioningOutingTemplate: RandomEventTemplate {
    let id: RandomEventTemplateID = .conditioningOuting
    let path: RandomEventJudgingPath = .deviceHealth

    func chooseSkills(stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext, rules: RandomEventRules) -> [Skill]? {
        chooseSingleTrainedSkill(stream: &stream, visitor: visitor, context: context)
    }

    func parameters(skills: [Skill], targetLevel: Int, context: RandomEventContext, rules: RandomEventRules) -> RandomEventParameters? {
        guard let skill = skills.first else { return nil }
        let minutes = RandomEventRules.round(rules.ladders.conditioningOutingMinutes.value(atLevel: targetLevel), toUnit: 1)
        return RandomEventParameters(skill: skill, target: minutes)
    }

    func conditionText(params: RandomEventParameters) -> String {
        "Give \(RandomEventCopy.called(.stoker)) \(params.target) minutes of \(params.skill?.displayName ?? "") in one outing"
    }

    func judge(params: RandomEventParameters, outing: RandomEventOuting) -> RandomEventJudgement {
        guard outing.skill == params.skill else { return .none }
        let minutes = wholeMinutes(outing.minutes)
        return RandomEventJudgement(progress: minutes, satisfied: minutes >= params.target)
    }
}

/// "Give the withy {n} minutes of Flexibility in one outing."
struct EventFlexibilityOutingTemplate: RandomEventTemplate {
    let id: RandomEventTemplateID = .flexibilityOuting
    let path: RandomEventJudgingPath = .deviceHealth

    func chooseSkills(stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext, rules: RandomEventRules) -> [Skill]? {
        chooseSingleTrainedSkill(stream: &stream, visitor: visitor, context: context)
    }

    func parameters(skills: [Skill], targetLevel: Int, context: RandomEventContext, rules: RandomEventRules) -> RandomEventParameters? {
        guard let skill = skills.first else { return nil }
        let minutes = RandomEventRules.round(rules.ladders.flexibilityOutingMinutes.value(atLevel: targetLevel), toUnit: 1)
        return RandomEventParameters(skill: skill, target: minutes)
    }

    func conditionText(params: RandomEventParameters) -> String {
        "Give \(RandomEventCopy.called(.willow)) \(params.target) minutes of \(params.skill?.displayName ?? "") in one outing"
    }

    func judge(params: RandomEventParameters, outing: RandomEventOuting) -> RandomEventJudgement {
        guard outing.skill == params.skill else { return .none }
        let minutes = wholeMinutes(outing.minutes)
        return RandomEventJudgement(progress: minutes, satisfied: minutes >= params.target)
    }
}

/// The Drystone Waller's group pick, shared by its three templates: a group with
/// enough trained skills, then, for the single-skill shapes, one trained
/// skill inside it (further filtered by `eligibleSkill`).
private func chooseQuarrymanSkills(
    stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext,
    rules: RandomEventRules, wholeGroup: Bool, eligibleSkill: (Skill) -> Bool = { _ in true }
) -> [Skill]? {
    let groups = RandomEventLiftingGroup.allCases.filter { group in
        let trained = group.skills.filter { visitor.skills.contains($0) && context.trainedSkills.contains($0) }
        let usable = trained.filter(eligibleSkill)
        return wholeGroup ? trained.count >= rules.minimumTrainedSkillsForGroup : !usable.isEmpty
    }
    guard !groups.isEmpty else { return nil }
    let group = groups[stream.draw(0, groups.count - 1)]
    if wholeGroup { return group.skills }
    let pool = group.skills.filter { visitor.skills.contains($0) && context.trainedSkills.contains($0) && eligibleSkill($0) }
    guard !pool.isEmpty else { return nil }
    return [pool[stream.draw(0, pool.count - 1)]]
}

/// "Lift {weight} kg for {reps} reps in one set on a {skill} exercise." One
/// working set, not a whole sitting's tonnage (Ollie, 2026-09-24: the
/// total-weight goal "is dumb and hard to deliberately do" — this one is a
/// target a lifter can plan for and set out to hit, on whatever exercise
/// they choose for the muscle group). The weight is an e1RM ratio (a
/// multiple of body mass) — the same body-mass-ratio idea `StrengthStandards`
/// already uses — converted to the target rep count with the Epley formula
/// `LiftingXP.estimatedOneRepMax` already inverts, then rounded to a
/// loadable plate step. A small skill reads a lighter multiple and more
/// reps, so the ask stays sane for an isolation movement. Judged only
/// against a set whose *main* attributed muscle is the target skill
/// (`RandomEventSession.bestWeightKilograms`), not one that merely also
/// credits it, so the goal cannot be met by accident on a different lift.
/// Ineligible without a body mass, exactly as the total-weight challenge it
/// replaces was.
struct EventStrengthGoalTemplate: RandomEventTemplate {
    let id: RandomEventTemplateID = .strengthGoal
    let path: RandomEventJudgingPath = .serverTrace

    func chooseSkills(stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext, rules: RandomEventRules) -> [Skill]? {
        guard let mass = context.bodyMassKilograms, mass.isFinite, mass > 0 else { return nil }
        return chooseQuarrymanSkills(stream: &stream, visitor: visitor, context: context, rules: rules, wholeGroup: false) {
            rules.strengthGoalSkills.contains($0)
        }
    }

    func parameters(skills: [Skill], targetLevel: Int, context: RandomEventContext, rules: RandomEventRules) -> RandomEventParameters? {
        guard let skill = skills.first, rules.strengthGoalSkills.contains(skill),
              let mass = context.bodyMassKilograms, mass.isFinite, mass > 0
        else { return nil }
        let isLarge = rules.largeSkills.contains(skill)
        var ratio = rules.ladders.strengthGoalBodyMassRatio.value(atLevel: targetLevel)
        if !isLarge { ratio *= rules.strengthGoalSmallSkillShare }
        let reps = isLarge ? rules.strengthGoalRepsLarge : rules.strengthGoalRepsSmall
        let repsFactor = 1 + Double(reps) / LiftingXP.Constants.default.epleyRepetitionDivisor
        guard repsFactor.isFinite, repsFactor > 0 else { return nil }
        let estimatedOneRepMax = ratio * mass
        let weightKilograms = estimatedOneRepMax / repsFactor
        guard weightKilograms.isFinite else { return nil }
        let deciKilograms = RandomEventRules.round(weightKilograms * 10, toUnit: rules.strengthGoalRoundingDeciKilograms)
        return RandomEventParameters(skill: skill, target: deciKilograms, reps: reps)
    }

    func conditionText(params: RandomEventParameters) -> String {
        "Lift \(RandomEventCopy.kilograms(deciKilograms: params.target)) kg for \(params.reps) reps in one set " +
            "on a \(params.skill?.displayName ?? "") exercise"
    }

    func judge(params: RandomEventParameters, session: RandomEventSession) -> RandomEventJudgement {
        guard let skill = params.skill else { return .none }
        let bestWeight = session.bestWeightKilograms(for: skill, atLeastReps: params.reps)
        let deciKilograms = Int((bestWeight * 10).rounded(.down))
        return RandomEventJudgement(progress: deciKilograms, satisfied: deciKilograms >= params.target)
    }
}

/// "Log {n} scored efforts for {skill} in one sitting." Worded "efforts",
/// never the banned count word, as clue scrolls already chose.
struct EventEffortsOnSkillTemplate: RandomEventTemplate {
    let id: RandomEventTemplateID = .effortsOnSkill
    let path: RandomEventJudgingPath = .serverTrace

    func chooseSkills(stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext, rules: RandomEventRules) -> [Skill]? {
        if visitor.id == .quarryman {
            return chooseQuarrymanSkills(stream: &stream, visitor: visitor, context: context, rules: rules, wholeGroup: false)
        }
        return chooseSingleTrainedSkill(stream: &stream, visitor: visitor, context: context)
    }

    func parameters(skills: [Skill], targetLevel: Int, context: RandomEventContext, rules: RandomEventRules) -> RandomEventParameters? {
        guard let skill = skills.first, skill.isLifting else { return nil }
        let ladder = rules.largeSkills.contains(skill) ? rules.ladders.effortsOnLargeSkill : rules.ladders.effortsOnSmallSkill
        return RandomEventParameters(skill: skill, target: RandomEventRules.round(ladder.value(atLevel: targetLevel), toUnit: 1))
    }

    func conditionText(params: RandomEventParameters) -> String {
        "Log \(params.target) scored efforts for \(params.skill?.displayName ?? "") in one sitting"
    }

    func judge(params: RandomEventParameters, session: RandomEventSession) -> RandomEventJudgement {
        guard let skill = params.skill else { return .none }
        let count = session.effortCount(for: skill)
        return RandomEventJudgement(progress: count, satisfied: count >= params.target)
    }
}

/// "Log {n} scored efforts across {group} in one sitting." Counts distinct
/// scored sets touching any skill of the group, so a set feeding two of them
/// is one effort, not two.
struct EventEffortsAcrossGroupTemplate: RandomEventTemplate {
    let id: RandomEventTemplateID = .effortsAcrossGroup
    let path: RandomEventJudgingPath = .serverTrace

    func chooseSkills(stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext, rules: RandomEventRules) -> [Skill]? {
        chooseQuarrymanSkills(stream: &stream, visitor: visitor, context: context, rules: rules, wholeGroup: true)
    }

    func parameters(skills: [Skill], targetLevel: Int, context: RandomEventContext, rules: RandomEventRules) -> RandomEventParameters? {
        guard skills.count >= 2, skills.allSatisfy(\.isLifting) else { return nil }
        let target = RandomEventRules.round(rules.ladders.effortsAcrossGroup.value(atLevel: targetLevel), toUnit: 1)
        return RandomEventParameters(skills: skills, target: target)
    }

    func conditionText(params: RandomEventParameters) -> String {
        "Log \(params.target) scored efforts across \(RandomEventCopy.list(params.skills)) in one sitting"
    }

    func judge(params: RandomEventParameters, session: RandomEventSession) -> RandomEventJudgement {
        let count = session.effortCount(touchingAnyOf: Set(params.skills))
        return RandomEventJudgement(progress: count, satisfied: count >= params.target)
    }
}

/// "Hold for {s} seconds in total across Core efforts in one sitting." Only
/// when the window shows the player already logs held Core efforts, so the
/// challenge is never one the trace could not record.
struct EventCoreHoldTemplate: RandomEventTemplate {
    let id: RandomEventTemplateID = .coreHold
    let path: RandomEventJudgingPath = .serverTrace

    func chooseSkills(stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext, rules: RandomEventRules) -> [Skill]? {
        guard context.coreHoldSeenInWindow, visitor.skills.contains(.core), context.trainedSkills.contains(.core) else {
            return nil
        }
        return [.core]
    }

    func parameters(skills: [Skill], targetLevel: Int, context: RandomEventContext, rules: RandomEventRules) -> RandomEventParameters? {
        guard skills == [.core] else { return nil }
        let seconds = RandomEventRules.round(rules.ladders.coreHoldSeconds.value(atLevel: targetLevel), toUnit: rules.holdRoundingSeconds)
        return RandomEventParameters(skill: .core, target: seconds)
    }

    func conditionText(params: RandomEventParameters) -> String {
        "Hold for \(params.target) seconds in total across \(params.skill?.displayName ?? "") efforts in one sitting"
    }

    func judge(params: RandomEventParameters, session: RandomEventSession) -> RandomEventJudgement {
        guard let skill = params.skill else { return .none }
        let seconds = Int(session.holdSeconds(for: skill).rounded(.down))
        return RandomEventJudgement(progress: seconds, satisfied: seconds >= params.target)
    }
}

/// The registry, in `RandomEventTemplateID` order.
public enum RandomEventTemplates {
    public static let all: [any RandomEventTemplate] = [
        EventMindfulSittingTemplate(),
        EventDistanceOutingTemplate(),
        EventPacedDistanceTemplate(),
        EventConditioningOutingTemplate(),
        EventFlexibilityOutingTemplate(),
        EventStrengthGoalTemplate(),
        EventEffortsOnSkillTemplate(),
        EventEffortsAcrossGroupTemplate(),
        RookMatchTemplate(),
        EventCoreHoldTemplate()
    ]

    /// Safe by construction: every `RandomEventTemplateID` case has exactly
    /// one entry in `all`; `RandomEventsTests` proves it.
    public static func template(for id: RandomEventTemplateID) -> any RandomEventTemplate {
        // swiftlint:disable:next force_unwrapping
        all.first { $0.id == id }!
    }
}

/// Small rendering helpers shared by the condition texts.
public enum RandomEventCopy {
    /// "the stoker", or the name of a visitor who has one.
    public static func called(_ id: RandomEventVisitorID) -> String {
        RandomEventVisitorNames.called(RandomEventVisitorNames.name(of: id))
    }

    /// "5", "7.5" or "10" for a metre count, never a trailing ".0".
    public static func kilometres(metres: Int) -> String {
        if metres % 1_000 == 0 { return String(metres / 1_000) }
        return String(format: "%.1f", Double(metres) / 1_000)
    }

    /// "25", "57.5" or "90" for a tenths-of-a-kilogram count, never a
    /// trailing ".0". `strength_goal`'s own rendering, the same shape as
    /// `kilometres` above.
    public static func kilograms(deciKilograms: Int) -> String {
        if deciKilograms % 10 == 0 { return String(deciKilograms / 10) }
        return String(format: "%.1f", Double(deciKilograms) / 10)
    }

    /// "Quads, Hamstrings, Glutes and Calves" in grid order.
    public static func list(_ skills: [Skill]) -> String {
        let names = Skill.allCases.filter { skills.contains($0) }.map(\.displayName)
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}

// MARK: - Generation

/// One generated visit, before it is stamped with an id and dates — the
/// server's store adds those.
public struct GeneratedRandomEvent: Sendable, Equatable {
    public let visitorID: RandomEventVisitorID
    public let templateID: RandomEventTemplateID
    public let path: RandomEventJudgingPath
    public let pitch: RandomEventPitch
    /// The level the challenge was set at: the player's, plus the stretch.
    public let targetLevel: Int
    public let params: RandomEventParameters
    public let conditionText: String
    public let lampGrade: RandomEventLampGrade
    /// The visitor's cosmetic when the arrival draw offered it and the
    /// player does not already own it; nil otherwise.
    public let cosmeticItemID: ItemID?

    public var target: Int { params.target }
}

/// Deterministic arrival and generation. One stream per session, named
/// `event:<sourceRef>`, so a retried ingest reproduces the identical visit
/// and a `UNIQUE (user_id, source_ref)` row makes a second write a no-op.
/// The seed is `FNV1a64.hash(user.rawValue.utf8)`, the caller's to supply.
public enum RandomEventGenerator {
    public static func stream(seed: UInt64, sourceRef: String) -> SeededStream {
        SeededStream(seed: seed, name: "event:\(sourceRef)")
    }

    /// Whether a visitor arrives with this session. Always consumes exactly
    /// one draw when the gates are open, so the theme draws that follow are
    /// the same whether or not the caller checked the gates itself first.
    public static func arrives(
        stream: inout SeededStream,
        liveEventCount: Int,
        lastArrivalAt: Date?,
        now: Date,
        rules: RandomEventRules = .default
    ) -> Bool {
        guard liveEventCount < rules.maximumLiveEvents else { return false }
        if let lastArrivalAt {
            let gap = now.timeIntervalSince(lastArrivalAt)
            guard gap >= rules.minimumDaysBetweenArrivals * RandomEventRules.secondsPerDay else { return false }
        }
        return stream.passes(percent: rules.arrivalChancePercent)
    }

    /// The level a challenge is set at: the floor of the mean current level
    /// across `skills`, plus `stretchLevels` for a stretch, clamped to the
    /// curve. An empty list reads level 1.
    public static func targetLevel(
        skills: [Skill], context: RandomEventContext, pitch: RandomEventPitch, rules: RandomEventRules = .default
    ) -> Int {
        guard !skills.isEmpty else { return LevelCurve.minimumLevel }
        let mean = Double(skills.reduce(0) { $0 + context.level(of: $1) }) / Double(skills.count)
        var level = Int(mean.rounded(.down))
        if pitch == .stretch { level += rules.stretchLevels }
        return min(max(level, LevelCurve.minimumLevel), LevelCurve.maximumLevel)
    }

    /// The visitors the context can be offered: a judging path the caller
    /// has, and at least one themed skill trained inside the window.
    public static func eligibleVisitors(context: RandomEventContext, rules: RandomEventRules = .default) -> [RandomEventVisitor] {
        RandomEventVisitors.all.filter { visitor in
            context.availablePaths.contains(visitor.path)
                && visitor.skills.contains { context.trainedSkills.contains($0) }
        }
    }

    public static func visitorTickets(ordinary: [RandomEventVisitor], rookEligible: Bool,
                                      consecutiveRookVisits: Int) -> [RandomEventVisitor] {
        guard rookEligible, ordinary.isEmpty || consecutiveRookVisits < 2 else { return ordinary }
        return ordinary + [RandomEventVisitors.rook, RandomEventVisitors.rook]
    }

    /// Draws the whole visit from `stream`, after `arrives` has been decided:
    /// visitor (one ticket each, two for an eligible rival), pitch, template (equal odds
    /// among the visitor's templates that can choose skills), skills, then
    /// the lamp grade and the cosmetic. Nil when nothing is eligible; the
    /// caller treats that exactly like no arrival.
    public static func generate(
        stream: inout SeededStream,
        context: RandomEventContext,
        rules: RandomEventRules = .default
    ) -> GeneratedRandomEvent? {
        let visitors = eligibleVisitors(context: context, rules: rules)
        guard !visitors.isEmpty else { return nil }
        let visitor = visitors[stream.draw(0, visitors.count - 1)]
        return ordinaryVisit(visitor, stream: &stream, context: context, rules: rules)
    }

    /// The winner of a mixed draw is already known. Never draw a second visitor.
    public static func ordinaryVisit(_ visitor: RandomEventVisitor, stream: inout SeededStream,
                                     context: RandomEventContext, rules: RandomEventRules) -> GeneratedRandomEvent? {
        guard visitor.id != .rook else { return nil }
        let pitch: RandomEventPitch = stream.passes(percent: rules.stretchChancePercent) ? .stretch : .atLevel

        // Each template's skill choice consumes its own draws from a forked
        // stream, so trying one that turns out to have no valid choice does
        // not shift the draws of the one finally used.
        var choices: [(template: any RandomEventTemplate, skills: [Skill])] = []
        for (ordinal, templateID) in visitor.templates.enumerated() {
            let template = RandomEventTemplates.template(for: templateID)
            var fork = SeededStream(seed: stream.next(), name: "choice", ordinals: [Int64(ordinal)])
            if let skills = template.chooseSkills(stream: &fork, visitor: visitor, context: context, rules: rules) {
                choices.append((template, skills))
            }
        }
        guard !choices.isEmpty else { return nil }
        let choice = choices[stream.draw(0, choices.count - 1)]
        let level = targetLevel(skills: choice.skills, context: context, pitch: pitch, rules: rules)
        guard let params = choice.template.parameters(skills: choice.skills, targetLevel: level, context: context, rules: rules) else {
            return nil
        }

        var grade = drawLampGrade(stream: &stream, rules: rules)
        if pitch == .stretch { grade = grade.next }
        let offersCosmetic = stream.passes(percent: rules.cosmeticChancePercent)
        let cosmetic = offersCosmetic && !context.ownedCosmetics.contains(visitor.cosmeticItemID)
            ? visitor.cosmeticItemID : nil

        return GeneratedRandomEvent(
            visitorID: visitor.id,
            templateID: choice.template.id,
            path: choice.template.path,
            pitch: pitch,
            targetLevel: level,
            params: params,
            conditionText: choice.template.conditionText(params: params),
            lampGrade: grade,
            cosmeticItemID: cosmetic
        )
    }

    /// One weighted draw over `lampGradeWeights`. Malformed weights (the
    /// validator refuses them) fall back to Lesser rather than trapping.
    public static func drawLampGrade(stream: inout SeededStream, rules: RandomEventRules = .default) -> RandomEventLampGrade {
        let grades = RandomEventLampGrade.allCases
        guard rules.lampGradeWeights.count == grades.count, rules.lampGradeWeights.allSatisfy({ $0 >= 0 }) else {
            return .lesser
        }
        let total = rules.lampGradeWeights.reduce(0, +)
        guard total > 0 else { return .lesser }
        var roll = stream.draw(1, total)
        for (grade, weight) in zip(grades, rules.lampGradeWeights) {
            roll -= weight
            if roll <= 0 { return grade }
        }
        return .lesser
    }

    /// Arrival and generation together, from a fresh stream: what the score
    /// commit calls once per scored session.
    public static func roll(
        seed: UInt64,
        sourceRef: String,
        context: RandomEventContext,
        liveEventCount: Int,
        lastArrivalAt: Date?,
        now: Date,
        rules: RandomEventRules = .default
    ) -> GeneratedRandomEvent? {
        var stream = stream(seed: seed, sourceRef: sourceRef)
        guard arrives(stream: &stream, liveEventCount: liveEventCount, lastArrivalAt: lastArrivalAt, now: now, rules: rules) else {
            return nil
        }
        return generate(stream: &stream, context: context, rules: rules)
    }

    /// When a visit arriving at `arrivedAt` leaves unattended; nil under a
    /// `windowDays` of nil (it never leaves).
    public static func departure(arrivedAt: Date, rules: RandomEventRules = .default) -> Date? {
        guard let windowDays = rules.windowDays else { return nil }
        return arrivedAt.addingTimeInterval(windowDays * RandomEventRules.secondsPerDay)
    }
}

// MARK: - Records and judging

/// A persisted visit, as the store, the judge and `GET /events` will read it.
public struct RandomEventRecord: Sendable, Equatable {
    public let id: Int64
    public let sourceRef: String
    public let visitorID: RandomEventVisitorID
    public let templateID: RandomEventTemplateID
    public let path: RandomEventJudgingPath
    public let pitch: RandomEventPitch
    public let targetLevel: Int
    public let params: RandomEventParameters
    public let conditionText: String
    public let lampGrade: RandomEventLampGrade
    public let cosmeticItemID: ItemID?
    public let arrivedAt: Date
    public let departsAt: Date?
    public let completedAt: Date?
    public let completedRef: String?

    public init(
        id: Int64,
        sourceRef: String,
        visitorID: RandomEventVisitorID,
        templateID: RandomEventTemplateID,
        path: RandomEventJudgingPath,
        pitch: RandomEventPitch,
        targetLevel: Int,
        params: RandomEventParameters,
        conditionText: String,
        lampGrade: RandomEventLampGrade,
        cosmeticItemID: ItemID?,
        arrivedAt: Date,
        departsAt: Date?,
        completedAt: Date?,
        completedRef: String?
    ) {
        self.id = id
        self.sourceRef = sourceRef
        self.visitorID = visitorID
        self.templateID = templateID
        self.path = path
        self.pitch = pitch
        self.targetLevel = targetLevel
        self.params = params
        self.conditionText = conditionText
        self.lampGrade = lampGrade
        self.cosmeticItemID = cosmeticItemID
        self.arrivedAt = arrivedAt
        self.departsAt = departsAt
        self.completedAt = completedAt
        self.completedRef = completedRef
    }

    public init(id: Int64, sourceRef: String, event: GeneratedRandomEvent, arrivedAt: Date, rules: RandomEventRules = .default) {
        self.init(
            id: id, sourceRef: sourceRef, visitorID: event.visitorID, templateID: event.templateID,
            path: event.path, pitch: event.pitch, targetLevel: event.targetLevel, params: event.params,
            conditionText: event.conditionText, lampGrade: event.lampGrade, cosmeticItemID: event.cosmeticItemID,
            arrivedAt: arrivedAt, departsAt: RandomEventGenerator.departure(arrivedAt: arrivedAt, rules: rules),
            completedAt: nil, completedRef: nil
        )
    }

    /// Live at `now`: arrived, not completed, and not yet departed. Departure
    /// is open at the end, the same boundary treatment the rest of the game
    /// gives a window.
    public func isLive(at now: Date) -> Bool {
        guard completedAt == nil, now >= arrivedAt else { return false }
        if let departsAt { return now < departsAt }
        return true
    }

    /// True once `now` has reached `departsAt` with no completion: the visit
    /// has left unfinished, and the challenge is failed: that is shown once
    /// with the visitor's goodbye, and kept. Never true for a `windowDays` of
    /// `nil`: the design's "never" option means it can never depart.
    public func hasDeparted(at now: Date) -> Bool {
        guard completedAt == nil, let departsAt else { return false }
        return now >= departsAt
    }

    /// What a completed visit pays: the lamp, and the cosmetic if offered.
    public var reward: [ItemStack] {
        var stacks = [ItemStack(itemID: lampGrade.itemID, quantity: 1)]
        if let cosmeticItemID { stacks.append(ItemStack(itemID: cosmeticItemID, quantity: 1)) }
        return stacks
    }
}

/// Scores one attempt against one visit. A lifting sitting judged against a
/// Health challenge, or the reverse, is simply not satisfied; the caller
/// never needs to check the path first.
public enum RandomEventJudge {
    public static func evaluate(templateID: RandomEventTemplateID, params: RandomEventParameters, session: RandomEventSession) -> RandomEventJudgement {
        RandomEventTemplates.template(for: templateID).judge(params: params, session: session)
    }

    public static func evaluate(templateID: RandomEventTemplateID, params: RandomEventParameters, outing: RandomEventOuting) -> RandomEventJudgement {
        RandomEventTemplates.template(for: templateID).judge(params: params, outing: outing)
    }

    public static func evaluate(event: RandomEventRecord, session: RandomEventSession) -> RandomEventJudgement {
        evaluate(templateID: event.templateID, params: event.params, session: session)
    }

    public static func evaluate(event: RandomEventRecord, outing: RandomEventOuting) -> RandomEventJudgement {
        evaluate(templateID: event.templateID, params: event.params, outing: outing)
    }
}
