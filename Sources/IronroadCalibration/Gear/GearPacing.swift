import Dispatch
import Foundation
import HevyKit
import IronroadCore

/// How far XP-raising gear carries a lifter, counted in workouts logged
/// (decision 40 and EP12: never in days, and no assumed schedule).
///
/// Offline only. The scoring arithmetic is the released `Projection` fold and
/// the exercise shares are the authored table; the item strengths and drop
/// odds are inputs. Nothing here is a released rule.
public enum GearPacing {
    // MARK: - Training

    public struct Lift: Sendable {
        public let templateID: String
        public let sets: Int
        /// Best single as a multiple of body mass, once fully trained.
        public let strength: Double
        public let isBarbell: Bool

        public init(_ templateID: String, sets: Int, strength: Double, barbell: Bool = false) {
            self.templateID = templateID
            self.sets = sets
            self.strength = strength
            isBarbell = barbell
        }
    }

    public struct PlayStyle: Sendable {
        public let title: String
        public let sessions: [[Lift]]
        /// Only decay and muscle memory read this. Results are never given in days.
        public let daysBetween: Double

        public init(title: String, sessions: [[Lift]], daysBetween: Double) {
            self.title = title
            self.sessions = sessions
            self.daysBetween = daysBetween
        }
    }

    // MARK: - Gear

    public enum Grade: Int, CaseIterable, Sendable {
        case early, mid, late, end
    }

    public enum Slot: Int, CaseIterable, Sendable {
        case head, body, legs, hands, feet, weapon
    }

    public struct Piece: Sendable, Equatable {
        public let id: String
        public let slot: Slot
        public let grade: Grade
        /// Best-ever level needed to wear it (EP13): in `needs`, or in the
        /// player's best lifting skill when that is nil.
        public let level: Int
        public var needs: Skill?
        public let multiplier: Double
        /// The skills it raises; nil raises every lifting skill.
        public var skills: Set<Skill>?
        public var barbellOnly = false
        /// Drops once in this many full-size workouts. Nil follows the live Barbell curve.
        public var oneIn: Double?
        public var outfit: String?
    }

    public struct Outfit: Sendable, Equatable {
        public let id: String
        public let fullBonus: Double
    }

    public enum Drops: Sendable, Equatable {
        /// Each piece rolls on its own odds against pre-gear XP, as the live tables do.
        case perPiece
        /// One roll a workout for some piece of lifting gear, this many times as
        /// likely as today's Ironbound Barbell. Harder workouts roll better
        /// (EP3), the XP gear adds counts (EP4), and most drops come from the
        /// grade the player has reached, rarely one above it (EP5).
        case oneRoll(barbellOdds: Double)
    }

    public struct Rules: Sendable {
        /// XP for the same set, as a share of today's.
        public let xpRate: Double
        /// The automatic bonus at level 99: 10 today, 1 for none.
        public let bonusAt99: Double
        public let pieces: [Piece]
        public let outfits: [Outfit]
        public let drops: Drops
        public let wearsGear: Bool

        public init(xpRate: Double, bonusAt99: Double, pieces: [Piece] = [], outfits: [Outfit] = [],
                    drops: Drops = .perPiece, wearsGear: Bool = true) {
            self.xpRate = xpRate
            self.bonusAt99 = bonusAt99
            self.pieces = pieces
            self.outfits = outfits
            self.drops = drops
            self.wearsGear = wearsGear
        }

        /// The live rules with only the two dials moved, so every other
        /// constant stays the released one.
        public var version: ScoringVersion {
            let live = ScoringVersion.current
            var lifting = live.lifting
            lifting.workingSetScale *= xpRate
            return ScoringVersion(id: 1_000, lifting: lifting, levelMultiplierCoefficient: bonusAt99 - 1,
                                  strengthExponent: live.strengthExponent,
                                  skillsTakingLevelMultiplier: live.skillsTakingLevelMultiplier,
                                  muscleMemory: live.muscleMemory, decay: live.decay, cardio: live.cardio,
                                  activity: live.activity)
        }
    }

    // MARK: - Results

    public struct Career: Sendable, Equatable {
        /// Best lifting level straight after the first workout.
        public internal(set) var firstWorkoutLevel = 1
        /// Workouts logged when the first lifting skill reached each level; absent if never.
        public internal(set) var workoutsToLevel: [Int: Int] = [:]
        /// Workouts logged when any piece, and one of each grade, was first worn.
        public internal(set) var firstWorn: Int?
        public internal(set) var firstWornByGrade: [Grade: Int] = [:]
        /// Workouts logged when all five outfit slots held this grade or better.
        public internal(set) var fullOutfit: [Grade: Int] = [:]
        /// Share of all lifting XP that gear added.
        public internal(set) var gearShare = 0.0
        /// Pieces found, repeats included.
        public internal(set) var finds = 0
        /// Most workouts between two levels, for the first skill to reach 99.
        public internal(set) var slowestLevel: Int?
        /// XP the first workout paid before gear and the automatic bonus, on today's scale.
        public internal(set) var firstWorkoutEffort = 0.0
    }

    public static let levels = [20, 45, 70, 90, 99]
    public static let bodyMassKilograms = 80.0
    /// Nobody is followed for more workouts than this.
    static let horizon = 5_000

    // MARK: - Simulation

    /// One lifter from their first workout to their first level 99, or to `horizon` workouts.
    public static func career(style: PlayStyle, rules: Rules, seed: Int, horizon: Int) throws -> Career {
        let version = rules.version
        let sessions = try style.sessions.map { try $0.map(PreparedLift.init) }
        guard !sessions.isEmpty, horizon > 0, seed >= 0, style.daysBetween > 0, rules.xpRate > 0 else {
            throw CalibrationError.invalid("A career needs sessions, a horizon, a seed, a rhythm and an XP rate")
        }
        var career = Career()
        var fold = Projection.Accumulator(versions: [version.id: version])
        var stream = SeededStream(seed: UInt64(seed), name: "gear-pacing")
        var owned = Set<Int>()
        var paid = 0.0
        var paidWithoutGear = 0.0
        var levelUps: [Skill: [Int]] = [:]
        let start = Date(timeIntervalSince1970: 1_790_000_000)

        for index in 0..<horizon {
            let workout = index + 1
            let lifts = sessions[index % sessions.count]
            let before = fold.currentTotals
            let worn = rules.wearsGear ? loadout(rules: rules, owned: owned) { before[$0]?.peakLevel ?? 1 } : []
            note(worn: worn.map { rules.pieces[$0] }, workout: workout, in: &career)

            var modifiers: [String: [Skill: Double]] = [:]
            if !worn.isEmpty {
                for lift in lifts {
                    modifiers[lift.id] = Dictionary(uniqueKeysWithValues: lift.shares.map {
                        ($0.skill, multiplier(rules: rules, worn: worn, skill: $0.skill, barbell: lift.isBarbell))
                    })
                }
            }
            try fold.append(.workout(.init(id: "workout-\(workout)",
                occurredAt: start.addingTimeInterval(Double(index) * style.daysBetween * 86_400),
                scoringVersion: version.id, exercises: lifts.map { $0.exercise(after: index) }, energyMultiplier: 1,
                bodyMassKilograms: bodyMassKilograms, deleted: false, modifiersByExerciseID: modifiers)))
            guard let score = fold.lastWorkoutScoringResult else {
                throw CalibrationError.invalid("Workout \(workout) was not scored")
            }

            let effort = total(score.unmodified) / rules.xpRate
            if index == 0 { career.firstWorkoutEffort = effort }
            for skill in Skill.lifting {
                guard let final = score.progressionBeforeEnergy.xpBySkill[skill],
                      let geared = score.baseBeforeP.xpBySkill[skill], geared > 0,
                      let plain = score.unmodified.xpBySkill[skill] else { continue }
                paid += final
                paidWithoutGear += final * plain / geared
            }

            let after = fold.currentTotals
            for skill in Skill.lifting {
                let gained = (after[skill]?.peakLevel ?? 1) - (before[skill]?.peakLevel ?? 1)
                if gained > 0 { levelUps[skill, default: []].append(contentsOf: repeatElement(workout, count: gained)) }
            }
            let best = bestLiftingLevel { after[$0]?.peakLevel ?? 1 }
            if index == 0 { career.firstWorkoutLevel = best }
            for level in levels where best >= level && career.workoutsToLevel[level] == nil {
                career.workoutsToLevel[level] = workout
            }

            // Odds follow the work done, so a lower XP rate never means fewer drops.
            for find in roll(rules: rules, effort: effort, withGear: total(score.baseBeforeP) / rules.xpRate,
                             bestLevel: best, stream: &stream) {
                owned.insert(find)
                career.finds += 1
            }

            if best == LevelCurve.maximumLevel {
                let winner = Skill.lifting.first { after[$0]?.peakLevel == LevelCurve.maximumLevel }
                let ups = winner.flatMap { levelUps[$0] } ?? []
                career.slowestLevel = zip(ups, ups.dropFirst()).map { $1 - $0 }.max()
                break
            }
        }
        career.gearShare = 1 - paidWithoutGear / paid
        return career
    }

    public static func careers(style: PlayStyle, rules: Rules, count: Int, horizon: Int) throws -> [Career] {
        try inParallel(count) { try career(style: style, rules: rules, seed: $0, horizon: horizon) }
    }

    /// Every seed is independent and results return in seed order, so the
    /// number of workers can never change a figure.
    static func inParallel<Value: Sendable>(_ count: Int, _ career: @Sendable (Int) throws -> Value) throws -> [Value] {
        let box = Box<Value>(count: count)
        DispatchQueue.concurrentPerform(iterations: count) { seed in
            box.store(Result { try career(seed) }, at: seed)
        }
        return try box.values()
    }

    // MARK: - Wearing

    /// One loadout a workout: the wearable piece that does most good in each slot.
    static func loadout(rules: Rules, owned: Set<Int>, peak: (Skill) -> Int) -> [Int] {
        let bestLevel = bestLiftingLevel(peak)
        func worth(_ index: Int) -> Double {
            let piece = rules.pieces[index]
            return log(piece.multiplier) * Double(piece.skills?.count ?? Skill.lifting.count)
        }
        var chosen: [Slot: Int] = [:]
        for index in owned.sorted() where (rules.pieces[index].needs.map(peak) ?? bestLevel) >= rules.pieces[index].level {
            let slot = rules.pieces[index].slot
            if let held = chosen[slot], worth(held) >= worth(index) { continue }
            chosen[slot] = index
        }
        return Slot.allCases.compactMap { chosen[$0] }
    }

    /// What a loadout multiplies one skill's XP by on one lift.
    static func multiplier(rules: Rules, worn: [Int], skill: Skill, barbell: Bool) -> Double {
        let pieces = worn.map { rules.pieces[$0] }
        var product = pieces.reduce(1) { product, piece in
            let helps = (piece.skills?.contains(skill) ?? true) && (barbell || !piece.barbellOnly)
            return helps ? product * piece.multiplier : product
        }
        for outfit in rules.outfits where pieces.filter({ $0.outfit == outfit.id }).count == 5 {
            product *= outfit.fullBonus
        }
        return product
    }

    private static func note(worn: [Piece], workout: Int, in career: inout Career) {
        guard !worn.isEmpty else { return }
        if career.firstWorn == nil { career.firstWorn = workout }
        for piece in worn where career.firstWornByGrade[piece.grade] == nil { career.firstWornByGrade[piece.grade] = workout }
        let outfit = worn.filter { $0.slot != .weapon }
        guard outfit.count == 5, let lowest = outfit.map(\.grade.rawValue).min() else { return }
        for grade in Grade.allCases where grade.rawValue <= lowest && career.fullOutfit[grade] == nil {
            career.fullOutfit[grade] = workout
        }
    }

    private static func bestLiftingLevel(_ peak: (Skill) -> Int) -> Int {
        Skill.lifting.map(peak).max() ?? LevelCurve.minimumLevel
    }

    // MARK: - Drops

    private static func roll(rules: Rules, effort: Double, withGear: Double, bestLevel: Int,
                             stream: inout SeededStream) -> [Int] {
        switch rules.drops {
        case .perPiece:
            return rules.pieces.indices.filter { index in
                let chance = rules.pieces[index].oneIn.map { GearDropTable.chance(oneIn: $0, baseWorkoutXP: effort) }
                    ?? EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: effort)
                return stream.nextUnit() < chance
            }
        case .oneRoll(let barbellOdds):
            // Always three draws, so one seed's luck lines up between rule sets.
            let (find, gradeRoll, pick) = (stream.nextUnit(), stream.nextUnit(), stream.nextUnit())
            let chance = barbellOdds * EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: withGear)
            guard find < chance else { return [] }
            let current = Grade.allCases.last { grade in
                rules.pieces.contains { $0.grade == grade && $0.level <= bestLevel }
            } ?? .early
            let step = gradeRoll < 0.80 ? 0 : gradeRoll < 0.95 ? -1 : 1
            let grade = Grade(rawValue: current.rawValue + step) ?? current
            let table = rules.pieces.indices.filter { rules.pieces[$0].grade == grade }
            return table.isEmpty ? [] : [table[min(table.count - 1, Int(pick * Double(table.count)))]]
        }
    }

    private static func total(_ result: LiftingXP.Result) -> Double {
        Skill.allCases.reduce(0) { $0 + (result.xpBySkill[$1] ?? 0) }
    }

    /// A lift with its authored skill shares resolved once.
    struct PreparedLift {
        let id: String
        let sets: Int
        let strength: Double
        let isBarbell: Bool
        let shares: [LiftingXP.Attribution]

        init(_ lift: Lift) throws {
            guard let roles = ExerciseAttributionTable.builtIn.roles(for: lift.templateID) else {
                throw CalibrationError.invalid("No authored skill shares for exercise \(lift.templateID)")
            }
            let constants = MuscleGroupAttribution.Constants.default
            id = lift.templateID
            sets = lift.sets
            strength = lift.strength
            isBarbell = lift.isBarbell
            shares = Skill.allCases.compactMap { skill in
                roles[skill].map { .init(skill: skill, share: $0 == .main ? constants.primaryShare : constants.secondaryShare) }
            }
        }

        /// Sets of ten at 75% of the day's best, which starts at 60% of
        /// `strength` and closes most of the gap in the first 300 workouts.
        func exercise(after workouts: Int) -> LiftingXP.Exercise {
            let best = bodyMassKilograms * strength * (1 - 0.4 * exp(-Double(workouts) / 150))
            let set = LiftingXP.Set(weightKilograms: best * 0.75, repetitions: 10, kind: .normal)
            return LiftingXP.Exercise(id: id, sets: Array(repeating: set, count: sets), attribution: shares)
        }
    }

    /// The only unchecked boundary: every access holds the lock.
    private final class Box<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var results: [Result<Value, any Error>?]
        init(count: Int) { results = Array(repeating: nil, count: count) }
        func store(_ result: Result<Value, any Error>, at index: Int) {
            lock.lock()
            defer { lock.unlock() }
            results[index] = result
        }
        func values() throws -> [Value] {
            lock.lock()
            defer { lock.unlock() }
            return try results.map { result in
                guard let result else { throw CalibrationError.invalid("A career did not finish") }
                return try result.get()
            }
        }
    }
}
