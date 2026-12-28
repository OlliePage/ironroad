import Foundation
import IronroadCore

/// Whole careers under the rules the server applies, with each bonus on and
/// off: what a beginner, a mid-game, a lopsided, a returning and a maxed player
/// earn and find, counted in workouts. It reports, and never changes a number.
///
/// `GearPacing` chose option B on dials of its own. This drives what was built
/// from it: the registered scoring versions, the live outfits with the draw
/// saved for each workout, the weekends a server draws and `Comeback.earned`.
public enum EconomyRehearsal {
    // MARK: - What is switched on

    /// The bonuses one server has on. `release` is what `fly.toml` asks for.
    public struct Switches: Sendable, Equatable {
        public let title: String
        public var outfits = false
        public var neglect = false
        public var weekends = false
        public var comeback = false
        /// One switch on the server, `IRONROAD_ITEM_MIXING`, and two here so that each is measured alone.
        public var shakes = false
        public var potions = false
        /// The merchant opens to players and sells outfit pieces. Built, and shut: see `prices`.
        public var merchant = false

        public static let today = Switches(title: "Today")
        public static let outfits = Switches(title: "Outfits only", outfits: true)
        public static let neglect = Switches(title: "Outfits and neglect", outfits: true, neglect: true)
        public static let weekends = Switches(title: "And bonus weekends", outfits: true, neglect: true, weekends: true)
        /// With the comeback bonus, creatine shakes and Bonus XP Potions too.
        public static let release = Switches(title: "The release", outfits: true, neglect: true, weekends: true, comeback: true,
                                             shakes: true, potions: true)
        /// `IRONROAD_GEAR_ENGINE=false`, the way back.
        public static let outfitsOff = Switches(title: "The release, outfits off", neglect: true, weekends: true, comeback: true,
                                                shakes: true, potions: true)

        /// The version new workouts are scored under. No server can switch the
        /// neglect bonus off alone, so without it this is the same version less
        /// that one rule.
        var version: ScoringVersion {
            let live: ScoringVersion = outfits ? .v9 : neglect ? .v8 : .v7
            guard !neglect else { return live }
            return ScoringVersion(
                id: live.id, lifting: live.lifting, levelMultiplierCoefficient: live.levelMultiplierCoefficient,
                strengthExponent: live.strengthExponent, skillsTakingLevelMultiplier: live.skillsTakingLevelMultiplier,
                muscleMemory: live.muscleMemory, decay: live.decay, cardio: live.cardio, activity: live.activity,
                neglect: nil, gearLed: live.gearLed
            )
        }
    }

    // MARK: - Who is playing

    public struct Player: Sendable {
        public let title: String
        public let style: GearPacing.PlayStyle
        /// Lifting levels on the day the release arrives; none for a beginner.
        public var levels: [Skill: Int] = [:]
        /// Workouts already behind them on `GearPacing`'s strength curve.
        public var trained = 0
        /// Days since their last session when they next train.
        public var daysAway = 0.0
        /// Moves two sessions onto every bonus weekend: the most that training
        /// at this rhythm can take from them.
        public var chasesWeekends = false

        public init(title: String, style: GearPacing.PlayStyle, levels: [Skill: Int] = [:], trained: Int = 0,
                    daysAway: Double = 0, chasesWeekends: Bool = false) {
            self.title = title
            self.style = style
            self.levels = levels
            self.trained = trained
            self.daysAway = daysAway
            self.chasesWeekends = chasesWeekends
        }
    }

    // MARK: - Results

    /// Everything is counted in workouts logged since the release arrived.
    public struct Career: Sendable, Equatable {
        /// Levels on the day they next train, after any fading.
        public internal(set) var startingLevels: [Skill: Int] = [:]
        /// When their best lifting skill, and the slowest one they train, first reached each level.
        public internal(set) var workoutsToBest: [Int: Int] = [:]
        public internal(set) var workoutsToAll: [Int: Int] = [:]
        /// When no skill they train was far enough behind for the neglect bonus.
        public internal(set) var workoutsToCatchUp: Int?
        /// When every skill they train was back at its level from before the break.
        public internal(set) var workoutsToRegain: Int?
        /// Lifting XP each workout paid, and the most levels one skill gained from one.
        public internal(set) var paid: [Double] = []
        public internal(set) var biggestJump = 0
        /// Which workouts, counted from 0, fell on a bonus weekend, earned the comeback bonus or used up a drink.
        public internal(set) var weekendWorkouts: [Int] = []
        public internal(set) var comebackWorkouts: [Int] = []
        public internal(set) var shakeWorkouts: [Int] = []
        public internal(set) var potionWorkouts: [Int] = []
        public internal(set) var finds = 0
        public internal(set) var repeats = 0
        public internal(set) var firstWornByGrade: [OutfitGrade: Int] = [:]
        public internal(set) var fullOutfit: [OutfitGrade: Int] = [:]
        /// When a piece they did not own last turned up, and how many different ones they own of each grade.
        public internal(set) var lastNewPiece: Int?
        public internal(set) var pieces: [OutfitGrade: Int] = [:]
        /// Most workouts in a row that found no piece.
        public internal(set) var longestWait = 0
        public internal(set) var movePoints = 0
        /// Forged from XP, one for every 4,000, and spent in the shop.
        public internal(set) var kinetics = 0
        /// Bought from the merchant, in order.
        public internal(set) var bought: [ItemID] = []
    }

    /// When a career has said enough.
    public enum Finish: Sendable, Equatable {
        case best(Int), all(Int), workouts(Int), caughtUp, regained
    }

    // MARK: - Simulation

    /// One player from the day the release arrives, or from their first
    /// workout, wearing the best piece they own and may wear.
    public static func career(player: Player, switches: Switches, seed: Int, finish: Finish = .best(LevelCurve.maximumLevel),
                              ladder: OutfitLadder = .live) throws -> Career {
        let version = switches.version
        let sessions = try player.style.sessions.map { try $0.map(GearPacing.PreparedLift.init) }
        let trained = Set(sessions.joined().flatMap(\.shares).map(\.skill)).filter(\.isLifting)
        guard !trained.isEmpty, seed >= 0, player.trained >= 0, (1..<14).contains(player.style.daysBetween) else {
            throw CalibrationError.invalid("A career needs lifts, a seed and a session at least every two weeks")
        }
        var diary = Diary(rhythm: player.style.daysBetween * 86_400, seed: seed, chasesWeekends: player.chasesWeekends)
        var fold = Projection.Accumulator(versions: [version.id: version])
        var previousEnd: Date?, paidGaps: [Comeback.PaidGap] = []
        if !player.levels.isEmpty {
            let last = diary.date(of: 0).addingTimeInterval(-max(player.daysAway, player.style.daysBetween) * 86_400)
            try fold.append(.workout(history(of: player, lifts: Array(sessions.joined()), at: last, version: version)))
            previousEnd = last.addingTimeInterval(sessionLength)
        }
        // Worth nothing: it only brings fading up to date, so levels are read as the player sees them.
        try fold.append(.grant(.init(id: "away", occurredAt: diary.date(of: 0),
                                     xpBySkill: Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, 0) }))))

        var before = fold.currentTotals
        var career = Career()
        career.startingLevels = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, before[$0]?.level ?? 1) })
        let levelBefore = (best: best(before), slowest: slowest(of: trained, before))
        var isBehind = anyNeglected(trained, before), hasFaded = !isBack(player, trained, before)
        let pieces = OutfitGrade.allCases.flatMap { grade in ladder.pieces(in: grade).map { (item: $0, grade: grade) } }
        let slots = Set(pieces.map(\.item.slot)).count
        var luck = SeededStream(seed: UInt64(seed), name: "gear-pacing")
        var owned: Set<ItemID> = []
        var kitchen = SeededStream(seed: UInt64(seed), name: "creatine-shake")
        var ingredients: [ItemID: Int] = [:]
        var cabinet = SeededStream(seed: UInt64(seed), name: "bonus-xp-potion")
        var potions = 0
        var waiting: WorkoutDrinkPayload?
        var purse = Purse(), sinceFind = 0

        training: for index in 0..<GearPacing.horizon {
            let workout = index + 1, date = diary.date(of: index)
            var outfit: OutfitAtIngest?
            if switches.outfits {
                let levels = before.mapValues(\.peakLevel)
                // Pieces run from the weakest grade to the strongest, so the last to fit a slot is the best.
                let worn: [WornSlot: ItemID] = pieces.map(\.item).reduce(into: [:]) { worn, item in
                    if owned.contains(item.id), ItemCatalog.canEquip(item, levelsBySkill: levels) { worn[item.slot!] = item.id }
                }
                outfit = OutfitAtIngest(
                    worn: ladder.wornPieces(worn, levelsBySkill: levels),
                    draw: ladder.draw(findRoll: luck.nextUnit(), gradeRoll: luck.nextUnit(), pickRoll: luck.nextUnit()))
            }
            let exercises = sessions[index % sessions.count].map { $0.exercise(after: player.trained + index) }
            let comeback = switches.comeback ? Comeback.earned(start: date, previousEnd: previousEnd, paidGaps: paidGaps) : nil
            if let comeback { paidGaps.append(.init(startedAt: comeback.gapStartedAt, endedAt: date)) }
            let used = waiting.flatMap { $0.isUsed(withComeback: comeback == nil ? 1 : Comeback.multiplier) ? $0 : nil }
            let bonus = Bonus(weekend: switches.weekends && diary.isBonusWeekend(date), comeback: comeback != nil, drink: used)
            try fold.append(.workout(entry("workout-\(workout)", at: date, exercises, worn: outfit?.worn ?? [], bonus, version: version)))
            previousEnd = date.addingTimeInterval(sessionLength)

            let after = fold.currentTotals
            career.paid.append(Skill.lifting.reduce(0) { $0 + (after[$1]?.earned ?? 0) - (before[$1]?.earned ?? 0) })
            career.biggestJump = max(career.biggestJump, Skill.lifting.map { (after[$0]?.level ?? 1) - (before[$0]?.level ?? 1) }.max() ?? 0)
            career.movePoints += fold.lastMovePointAward?.movePoints ?? 0
            career.kinetics += try purse.forge(from: before, to: after)
            if bonus.weekend { career.weekendWorkouts.append(index) }
            if bonus.comeback { career.comebackWorkouts.append(index) }
            if let used {
                if used.itemID == potion { career.potionWorkouts.append(index) } else { career.shakeWorkouts.append(index) }
                waiting = nil
            }
            let level = (best: best(after), slowest: slowest(of: trained, after))
            for goal in GearPacing.levels {
                if levelBefore.best < goal, level.best >= goal { note(workout, &career.workoutsToBest[goal]) }
                if levelBefore.slowest < goal, level.slowest >= goal { note(workout, &career.workoutsToAll[goal]) }
            }
            if isBehind, !anyNeglected(trained, after) { career.workoutsToCatchUp = workout; isBehind = false }
            if hasFaded, isBack(player, trained, after) { career.workoutsToRegain = workout; hasFaded = false }

            if switches.merchant {
                let levels = after.mapValues(\.peakLevel), stock = Set(ShopStock.stock(userSeed: diary.seed, day: ShopStock.day(at: date)).map(\.itemID))
                for (item, grade) in pieces.reversed() where stock.contains(item.id) && !owned.contains(item.id)
                    && ItemCatalog.canEquip(item, levelsBySkill: levels) && purse.pay(prices[grade] ?? .max) {
                    owned.insert(item.id)
                    career.bought.append(item.id)
                }
            }
            sinceFind += 1
            career.longestWait = max(career.longestWait, sinceFind)
            if let outfit {
                let worn = outfit.worn.compactMap { piece in pieces.first { $0.item.id == piece.itemID }?.grade.rawValue }
                for grade in OutfitGrade.allCases {
                    if worn.contains(grade.rawValue) { note(workout, &career.firstWornByGrade[grade]) }
                    if worn.count == slots, worn.allSatisfy({ $0 >= grade.rawValue }) { note(workout, &career.fullOutfit[grade]) }
                }
                if let find = fold.lastBaseAward?.outfitFindBasis.flatMap(outfit.draw.find) {
                    career.finds += 1
                    sinceFind = 0
                    if owned.insert(find.itemID).inserted { career.lastNewPiece = workout } else { career.repeats += 1 }
                }
            }
            let work = fold.lastBaseAward?.unmodifiedBaseXP ?? 0
            if switches.shakes {
                for drop in GearDropTable.builtInWithIngredients.entries where recipe.contains(drop.itemID)
                    && kitchen.nextUnit() < GearDropTable.chance(oneIn: drop.oneIn, baseWorkoutXP: work) {
                    ingredients[drop.itemID, default: 0] += 1
                }
            }
            if switches.potions {
                for drop in SessionDropTable.default.entries where drop.itemID == potion
                    && cabinet.nextUnit() < SessionDropTable.chance(entry: drop, baseWorkoutXP: work) { potions += 1 }
            }
            // Only one drink waits at a time, and the stronger goes first.
            if waiting == nil {
                if potions > 0 {
                    potions -= 1
                    waiting = drink(potion)
                } else if recipe.allSatisfy({ ingredients[$0, default: 0] > 0 }) {
                    recipe.forEach { ingredients[$0, default: 0] -= 1 }
                    waiting = drink(shake)
                }
            }
            switch finish {
            case .best(let goal) where level.best >= goal, .all(let goal) where level.slowest >= goal, .workouts(let goal) where workout >= goal:
                break training
            case .caughtUp where !isBehind, .regained where !hasFaded:
                break training
            default:
                before = after
            }
        }
        career.pieces = Dictionary(grouping: pieces.filter { owned.contains($0.item.id) }, by: \.grade).mapValues(\.count)
        return career
    }

    public static func careers(player: Player, switches: Switches, count: Int,
                               finish: Finish = .best(LevelCurve.maximumLevel)) throws -> [Career] {
        try GearPacing.inParallel(count) { try career(player: player, switches: switches, seed: $0, finish: finish) }
    }

    /// The XP one session of the player's style pays each lifting skill in a
    /// full outfit of `grade`. `stacked` puts everything that multiplies XP on
    /// it at once: a bonus weekend, the comeback bonus, a shake and fresh legs.
    /// A potion would wait for a session without the comeback bonus.
    public static func session(_ index: Int, player: Player, switches: Switches, wearing grade: OutfitGrade?,
                               stacked: Bool) throws -> [Skill: Double] {
        let version = switches.version, ladder = OutfitLadder.live, date = Date(timeIntervalSince1970: 1_790_000_000)
        let sessions = try player.style.sessions.map { try $0.map(GearPacing.PreparedLift.init) }
        let outfit = (grade.map(ladder.pieces) ?? []).reduce(into: [WornSlot: ItemID]()) { $0[$1.slot!] = $1.id }
        let bonus = Bonus(weekend: stacked, comeback: stacked, drink: stacked ? drink(shake) : nil, freshLegs: stacked)
        var fold = Projection.Accumulator(versions: [version.id: version])
        try fold.append(.workout(history(of: player, lifts: Array(sessions.joined()), at: date.addingTimeInterval(-86_400), version: version)))
        let before = fold.currentTotals
        try fold.append(.workout(entry("session", at: date, sessions[index].map { $0.exercise(after: player.trained) },
                                       worn: ladder.wornPieces(outfit, levelsBySkill: player.levels), bonus, version: version)))
        let after = fold.currentTotals
        return Skill.lifting.reduce(into: [:]) { paid, skill in
            let xp = (after[skill]?.earned ?? 0) - (before[skill]?.earned ?? 0)
            if xp > 0 { paid[skill] = xp }
        }
    }

    /// What a piece costs in whole Kinetics: gear sells for 2, 4 or 8 and the
    /// shop charges four times that (Ollie, 22 December 2026). The content file
    /// prices every piece by its grade, which `EconomyRehearsalTests` checks.
    static let prices: [OutfitGrade: Int64] = [.early: 8, .mid: 16, .late: 32]

    /// What forges is the XP a workout added, regained levels included.
    private struct Purse {
        private var units: Int64 = 0

        mutating func forge(from before: [Skill: SkillTotals], to after: [Skill: SkillTotals]) throws -> Int {
            func xp(_ totals: [Skill: SkillTotals]) -> Double { totals.values.reduce(0) { $0 + $1.earned + $1.muscleMemory } }
            let receipt = try Kinetics.forge(xp: max(0, xp(after) - xp(before)), bankedUnits: units)
            units += receipt.eligibleUnits
            return Int(receipt.forged)
        }

        mutating func pay(_ price: Int64) -> Bool {
            guard units / Kinetics.unitsPerCoin >= price else { return false }
            units -= price * Kinetics.unitsPerCoin
            return true
        }
    }

    private struct Bonus {
        var weekend = false
        var comeback = false
        var drink: WorkoutDrinkPayload?
        var freshLegs = false
    }

    private static let shake: ItemID = "creatine_shake", potion: ItemID = "bonus_xp_potion"
    /// One `ItemRecipeBook` way to a shake.
    private static let recipe: [ItemID] = ["creatine_salts", "whey_shake"]

    private static func drink(_ item: ItemID) -> WorkoutDrinkPayload? {
        ItemDrinking.multiplier(for: item).map { WorkoutDrinkPayload(itemID: item, multiplier: $0) }
    }

    private static func entry(_ id: String, at date: Date, _ exercises: [LiftingXP.Exercise], worn: [WornOutfitPiece], _ bonus: Bonus,
                              version: ScoringVersion) -> WorkoutEntry {
        WorkoutEntry(
            id: id, occurredAt: date, scoringVersion: version.id, exercises: exercises,
            energyMultiplier: bonus.freshLegs ? RecoveryEnergyXPRules.default.freshLegsMultiplier.value : 1,
            bodyMassKilograms: GearPacing.bodyMassKilograms, deleted: false,
            modifiersByExerciseID: OutfitAtIngest.modifiers(worn: worn, exercises: exercises, over: [:], version: version),
            trainingMultiplier: bonus.weekend ? BonusWeekend.multiplier : 1, comebackMultiplier: bonus.comeback ? Comeback.multiplier : 1,
            drinkMultiplier: bonus.drink?.multiplier ?? 1)
    }

    private static let sessionLength: TimeInterval = 3_600

    private static func note(_ workout: Int, _ first: inout Int?) { first = first ?? workout }

    /// Everything before the release as one recorded workout: the levels, and
    /// the bests their next session is judged against.
    private static func history(of player: Player, lifts: [GearPacing.PreparedLift], at date: Date, version: ScoringVersion) -> WorkoutEntry {
        let known = Dictionary(lifts.map { ($0.id, $0) }) { first, _ in first }.values.sorted { $0.id < $1.id }
        return WorkoutEntry(
            id: "before", occurredAt: date, scoringVersion: version.id, exercises: known.map { $0.exercise(after: max(0, player.trained - 1)) },
            energyMultiplier: 1, bodyMassKilograms: GearPacing.bodyMassKilograms, deleted: false,
            frozen: FrozenWorkoutRecord(setXP: [], xpBySkill: player.levels.mapValues { Double(LevelCurve.xp(forLevel: $0)) },
                                        rawMuscleMemoryBonus: [:], baseXPBeforeP: nil, unmodifiedBaseXP: nil))
    }

    /// Best-ever levels, as `GearPacing` counts them.
    private static func best(_ totals: [Skill: SkillTotals]) -> Int { Skill.lifting.map { totals[$0]?.peakLevel ?? 1 }.max() ?? 1 }

    private static func slowest(of trained: Set<Skill>, _ totals: [Skill: SkillTotals]) -> Int {
        trained.map { totals[$0]?.peakLevel ?? 1 }.min() ?? 1
    }

    private static func anyNeglected(_ trained: Set<Skill>, _ totals: [Skill: SkillTotals]) -> Bool {
        let average = NeglectBonus.liftingAverage(totals: totals)
        return trained.contains { NeglectBonus.isNeglected($0, totals: totals, liftingAverage: average, rules: .default) }
    }

    private static func isBack(_ player: Player, _ trained: Set<Skill>, _ totals: [Skill: SkillTotals]) -> Bool {
        trained.allSatisfy { (totals[$0]?.level ?? 1) >= player.levels[$0] ?? 1 }
    }

    /// When each session happens, and the bonus weekends one server drew.
    /// `GearPacing` starts everyone at the same moment; here each seed starts on
    /// its own weekday as well, because a steady rhythm meets the same weekdays
    /// for ever.
    private struct Diary {
        let start: Date
        let rhythm: TimeInterval
        let seed: UInt64
        let chasesWeekends: Bool
        private var weekends: [BonusWeekend] = []
        private var year: Int

        init(rhythm: TimeInterval, seed: Int, chasesWeekends: Bool) {
            start = Date(timeIntervalSince1970: 1_790_000_000 + Double(seed % 7) * 86_400)
            self.rhythm = rhythm
            self.seed = UInt64(seed)
            self.chasesWeekends = chasesWeekends
            year = BonusWeekendSchedule.calendar.component(.year, from: start)
        }

        /// A chaser moves the first two sessions due after a weekend begins to
        /// its Saturday and Sunday. Every other session keeps its day.
        mutating func date(of index: Int) -> Date {
            func due(_ index: Int) -> Date { start.addingTimeInterval(Double(index) * rhythm) }
            guard chasesWeekends, let weekend = weekend(startingAfter: due(index - 2), upTo: due(index)) else { return due(index) }
            return weekend.startsAt.addingTimeInterval(weekend.startsAt > due(index - 1) ? 0.5 * 86_400 : 1.5 * 86_400)
        }

        mutating func isBonusWeekend(_ date: Date) -> Bool {
            weekend(startingAfter: date.addingTimeInterval(-2 * 86_400), upTo: date) != nil
        }

        private mutating func weekend(startingAfter earliest: Date, upTo latest: Date) -> BonusWeekend? {
            while weekends.last.map({ $0.startsAt <= latest }) ?? true {
                weekends += BonusWeekendSchedule.starts(year: year, seed: seed, previousLastStart: weekends.last?.startsAt).map(BonusWeekend.init)
                year += 1
            }
            return weekends.last { $0.startsAt > earliest && $0.startsAt <= latest }
        }
    }
}
