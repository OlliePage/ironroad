import Foundation
import IronroadCore

/// Years of made-up weeks: lifting, outings and quiet sittings together, under
/// the rules the server applies to each of them. `EconomyRehearsal` asks what
/// one bonus does to a lifter's climb. This asks what a whole player has after
/// a year, three and five. It reports, and never changes a number.
public enum CareerYears {
    // MARK: - Weeks

    /// Something recorded in Health, on the same day every week.
    public struct Outing: Sendable {
        let day: Int
        let activity: ActivityType
        let minutes: Double
        /// On the first day. Nil where distance decides nothing.
        var kilometresPerHour: Double?
        /// For activities scored by the heart. Nobody's maximum is measured, so this is against 185, resting at 60.
        var beatsPerMinute: Double?

        init(_ day: Int, _ activity: ActivityType, minutes: Double, kilometresPerHour: Double? = nil, beatsPerMinute: Double? = nil) {
            self.day = day
            self.activity = activity
            self.minutes = minutes
            self.kilometresPerHour = kilometresPerHour
            self.beatsPerMinute = beatsPerMinute
        }
    }

    public struct Life: Sendable {
        public let title: String
        var lifts: [[GearPacing.Lift]] = []
        var liftDays: [Int] = []
        var outings: [Outing] = []
        var sittingDays: [Int] = []
        var sittingMinutes = 10.0
        /// How many of them on each of those days, an hour apart.
        var sittingsADay = 1
        var fading = SkillDecay.Speed.initial

        func fadingAt(_ speed: SkillDecay.Speed) -> Life {
            var life = self
            life.fading = speed
            return life
        }
    }

    public static let lives: [Life] = [
        Life(title: "Lifts three times a week", lifts: GearPacing.regular.sessions, liftDays: [0, 2, 4]),
        Life(title: "Lifts hard, six days a week", lifts: GearPacing.hard.sessions, liftDays: [0, 1, 2, 3, 4, 5]),
        Life(title: "A bit of everything", lifts: GearPacing.regular.sessions, liftDays: [0, 3], outings: [
            Outing(1, .running, minutes: 35, kilometresPerHour: 9), Outing(5, .running, minutes: 60, kilometresPerHour: 8.5),
            Outing(2, .intervals, minutes: 20, beatsPerMinute: 160), Outing(6, .yoga, minutes: 30)
        ], sittingDays: [0, 1, 2, 3, 4]),
        Life(title: "Runs four times a week, never lifts", outings: [
            Outing(0, .running, minutes: 40, kilometresPerHour: 10), Outing(2, .running, minutes: 40, kilometresPerHour: 10),
            Outing(4, .running, minutes: 40, kilometresPerHour: 10), Outing(6, .running, minutes: 90, kilometresPerHour: 9)
        ]),
        Life(title: "Yoga twice a week, quiet every day", outings: [
            Outing(1, .yoga, minutes: 60), Outing(4, .yoga, minutes: 60), Outing(6, .walking, minutes: 60, kilometresPerHour: 5)
        ], sittingDays: [0, 1, 2, 3, 4, 5, 6], sittingMinutes: 20),
        Life(title: "One lift and one walk a week", lifts: GearPacing.short.sessions, liftDays: [1],
             outings: [Outing(5, .walking, minutes: 60, kilometresPerHour: 5)])
    ]

    // MARK: - What somebody has

    public struct Standing: Sendable, Equatable {
        /// As the player sees them that day, after fading, and the best they have been.
        public internal(set) var levels: [Skill: Int] = [:]
        public internal(set) var bestLevels: [Skill: Int] = [:]
        public internal(set) var sessions = 0
        public internal(set) var kinetics = 0
        public internal(set) var movePoints = 0
        public internal(set) var lamps = 0
        public internal(set) var lampXP = 0.0
        public internal(set) var earnedXP = 0.0
        public internal(set) var pets: Set<Skill> = []
        /// Weapons and armour of every kind, and what second copies would sell for.
        public internal(set) var pieces: Set<ItemID> = []
        public internal(set) var repeats = 0
        public internal(set) var repeatsThousandths: Int64 = 0
        public internal(set) var fragments = 0
        public internal(set) var scrolls = 0
        public internal(set) var visits = 0
        public internal(set) var visitsAnswered = 0

        public var totalLevel: Int { levels.values.reduce(0, +) }
        public var levelsFaded: Int { bestLevels.reduce(0) { $0 + $1.value - (levels[$1.key] ?? 1) } }
    }

    public struct Career: Sendable, Equatable {
        /// One for each whole year.
        public internal(set) var years: [Standing] = []
        /// Weeks until each skill's best was first 99.
        public internal(set) var weeksTo99: [Skill: Int] = [:]
        /// Weeks until all five of an outfit for Prayer or Endurance were owned.
        public internal(set) var weeksToOutfit: [String: Int] = [:]
    }

    /// What is turned off to see what it is worth.
    public enum Without: Sendable { case skillGear, lamps }

    static let daysInYear = 364
    /// One planned thing in seven is missed, and about two whole weeks a year.
    static let turnsUp = 0.85, awayWeeks = 1.0 / 26

    public static func careers(_ life: Life, years: Int, count: Int, without: Without? = nil) throws -> [Career] {
        try GearPacing.inParallel(count) { try career(life, years: years, seed: $0, without: without) }
    }

    public static func career(_ life: Life, years: Int, seed: Int, without: Without? = nil) throws -> Career {
        guard years > 0, seed >= 0, !life.lifts.isEmpty || life.liftDays.isEmpty, (1...5).contains(life.sittingsADay) else {
            throw CalibrationError.invalid("A life needs a year, a seed, something to lift on its lifting days and its sittings done by noon")
        }
        var player = try LivedPlayer(life, years: years, seed: seed, without: without)
        var attendance = SeededStream(seed: UInt64(seed), name: "career-weeks")
        var career = Career()
        for week in 0..<(years * daysInYear / 7) {
            let isAway = attendance.nextUnit() < awayWeeks
            for day in 0..<7 {
                // Every plan takes its roll, so the same seed misses the same days whatever else changes.
                func goes() -> Bool { attendance.nextUnit() < turnsUp && !isAway }
                if life.sittingDays.contains(day), goes() { try player.sit(week: week, day: day) }
                for outing in life.outings where outing.day == day && goes() { try player.goOut(outing, week: week) }
                if life.liftDays.contains(day), goes() { try player.lift(week: week, day: day) }
            }
            player.note(week: week + 1, in: &career)
            if (week + 1) % (daysInYear / 7) == 0 { try career.years.append(player.standing(afterWeek: week + 1)) }
        }
        return career
    }
}

/// One player and everything they have, a session at a time, in the order the
/// server works each one out: score, forge, pets, scroll, visitor, then what
/// was found.
private struct LivedPlayer {
    private let life: CareerYears.Life
    private let lifts: [[GearPacing.PreparedLift]]
    private let without: CareerYears.Without?
    private let version = ScoringVersion.v9
    private let start: Date
    private let seed: UInt64
    private let weekends: [BonusWeekend]
    private let ladder = OutfitLadder.live

    private var fold: Projection.Accumulator
    private var has = CareerYears.Standing()
    private var purse = EconomyRehearsal.Purse()
    private var luck, outfitLuck, gearLuck: SeededStream
    private var lifted = 0, wentOut = 0
    private var previousEnd: Date?
    private var paidGaps: [Comeback.PaidGap] = []
    private var potions = 0
    private var ingredients: [ItemID: Int] = [:]
    private var waiting: WorkoutDrinkPayload?
    private var sessions: [(date: Date, lifting: ClueScrollSession)] = []
    private var scroll: (record: ClueScrollRecord, sessions: Int)?
    private var visit: (event: GeneratedRandomEvent, departs: Date?)?
    private var lastArrival: Date?
    private var ownsVisitorCosmetic = false

    init(_ life: CareerYears.Life, years: Int, seed: Int, without: CareerYears.Without?) throws {
        self.life = life
        self.without = without
        self.seed = UInt64(seed)
        lifts = try life.lifts.map { try $0.map(GearPacing.PreparedLift.init) }
        // Midnight, and each seed on its own weekday, as in `EconomyRehearsal`.
        let start = Date(timeIntervalSince1970: 1_789_948_800 + Double(seed % 7) * 86_400)
        self.start = start
        let firstYear = BonusWeekendSchedule.calendar.component(.year, from: start)
        var weekends: [BonusWeekend] = []
        for year in firstYear...(firstYear + years) {
            weekends += BonusWeekendSchedule.starts(year: year, seed: self.seed, previousLastStart: weekends.last?.startsAt)
                .map { BonusWeekend(startsAt: $0) }
        }
        self.weekends = weekends
        luck = SeededStream(seed: self.seed, name: "career-luck")
        outfitLuck = SeededStream(seed: self.seed, name: "career-outfits")
        gearLuck = SeededStream(seed: self.seed, name: "career-gear")
        fold = Projection.Accumulator(versions: [version.id: version])
        fold.decaySpeeds = [.init(startsAt: start, speed: life.fading)]
    }

    private func moment(week: Int, day: Int, hour: Double) -> Date {
        start.addingTimeInterval(Double(week * 7 + day) * 86_400 + hour * 3_600)
    }

    // MARK: Sessions

    mutating func sit(week: Int, day: Int) throws {
        var drawnXP = 0.0
        for sitting in 0..<life.sittingsADay {
            let date = moment(week: week, day: day, hour: 7 + Double(sitting)), before = fold.currentTotals
            let xp = try PrayerCredit.awardXP(sessionMinutes: life.sittingMinutes, dayMinutesBefore: Double(sitting) * life.sittingMinutes,
                                              constants: version.cardio)
            guard xp > 0 else { return }
            // A sitting takes no bonus weekend and no comeback, and ends no break.
            try fold.append(.derivedAward(DerivedAwardEntry(
                id: "sitting-\(week)-\(day)-\(sitting)", occurredAt: date, scoringVersion: version.id, xpBySkill: [.prayer: xp],
                source: "healthkit.mindful-minutes", worn: worn(for: .prayer, activity: nil, totals: before))))
            try settle([.prayer: xp], activity: nil, share: PrayerCredit.undrawnShare(ofSittingXP: xp, afterDrawing: drawnXP),
                       at: date, before: before, rubbedAfter: life.sittingsADay > 1 ? 0.5 : 3)
            drawnXP += xp
        }
    }

    mutating func goOut(_ outing: CareerYears.Outing, week: Int) throws {
        let date = moment(week: week, day: outing.day, hour: 12), before = fold.currentTotals
        // A quarter faster in the end, most of it in the first three hundred outings.
        let metres = outing.kilometresPerHour.map { $0 * (1.25 - 0.25 * exp(-Double(wentOut) / 150)) * 1_000 * outing.minutes / 60 }
        wentOut += 1
        let seconds = outing.minutes * 60
        let base = try ActivityScoring.score(ActivityEvidence(
            activity: outing.activity, source: .health, activeSeconds: seconds, distanceMetres: metres,
            heartRateSegments: outing.beatsPerMinute.map { [CardioXP.HeartRateSegment(beatsPerMinute: $0, duration: seconds)] },
            heartRateReference: .init(maximumHeartRate: 185, restingHeartRate: 60)), version: version).skillShares
        let bonus = bonusEarned(from: date, lasting: seconds, drink: nil)
        try fold.append(.derivedAward(DerivedAwardEntry(
            id: "outing-\(week)-\(outing.day)", occurredAt: date, scoringVersion: version.id, xpBySkill: base, source: "activity",
            trainingMultiplier: bonus.weekend ? BonusWeekend.multiplier : 1, comebackMultiplier: bonus.comeback ? Comeback.multiplier : 1,
            worn: worn(for: .endurance, activity: outing.activity, totals: before), activity: outing.activity)))
        try settle(base, activity: outing.activity, at: date, before: before) { player in
            guard (base[.endurance] ?? 0) > 0 else { return nil }
            return try player.meetVisitor(.init(skill: .endurance, minutes: outing.minutes, distanceMetres: metres),
                                          id: "outing-\(week)-\(outing.day)", at: date)
        }
    }

    mutating func lift(week: Int, day: Int) throws {
        let date = moment(week: week, day: day, hour: 18), before = fold.currentTotals
        let levels = before.mapValues(\.peakLevel), pieces = has.pieces
        // From the weakest grade to the strongest, so the last to fit a slot is the best.
        let worn: [WornSlot: ItemID] = OutfitGrade.allCases.flatMap(ladder.pieces).reduce(into: [:]) { worn, item in
            if let slot = item.slot, pieces.contains(item.id), ItemCatalog.canEquip(item, levelsBySkill: levels) { worn[slot] = item.id }
        }
        let outfit = OutfitAtIngest(
            worn: ladder.wornPieces(worn, levelsBySkill: levels),
            draw: ladder.draw(findRoll: outfitLuck.nextUnit(), gradeRoll: outfitLuck.nextUnit(), pickRoll: outfitLuck.nextUnit()))
        let exercises = lifts[lifted % lifts.count].map { $0.exercise(after: lifted) }
        lifted += 1
        let bonus = bonusEarned(from: date, lasting: EconomyRehearsal.sessionLength, drink: waiting)
        if bonus.drink != nil { waiting = nil }
        try fold.append(.workout(EconomyRehearsal.entry("lift-\(week)-\(day)", at: date, exercises, worn: outfit.worn, bonus, version: version)))
        guard let scored = fold.lastWorkoutScoringResult else { throw CalibrationError.invalid("A workout was not scored") }
        if let find = fold.lastBaseAward?.outfitFindBasis.flatMap(outfit.draw.find) { keep(find.itemID) }
        try settle(scored.unmodified.xpBySkill, activity: nil, at: date, before: before, lifting: Self.scrollSession(exercises))
    }

    private mutating func bonusEarned(from date: Date, lasting seconds: Double, drink: WorkoutDrinkPayload?) -> EconomyRehearsal.Bonus {
        let comeback = Comeback.earned(start: date, previousEnd: previousEnd, paidGaps: paidGaps)
        if let comeback { paidGaps.append(.init(startedAt: comeback.gapStartedAt, endedAt: date)) }
        previousEnd = date.addingTimeInterval(seconds)
        let used = drink.flatMap { $0.isUsed(withComeback: comeback == nil ? 1 : Comeback.multiplier) ? $0 : nil }
        return .init(weekend: weekends.contains { $0.contains(date) }, comeback: comeback != nil, drink: used)
    }

    /// The best piece they own and may wear in each slot, changed before every
    /// session. Lifting has its own (`OutfitLadder`).
    private func worn(for skill: Skill, activity: ActivityType?, totals: [Skill: SkillTotals]) -> [WornSlot: ItemID] {
        guard without != .skillGear else { return [:] }
        return SkillGearRules.live.pieces
            .filter { piece in
                piece.skill == skill && has.pieces.contains(piece.itemID) && (piece.activity == nil || piece.activity == activity)
                    && (totals[piece.requires]?.peakLevel ?? 1) >= piece.level
            }
            .sorted { $0.percent < $1.percent }
            .reduce(into: [:]) { $0[$1.slot] = $1.itemID }
    }

    // MARK: After a session

    /// Everything a recorded session brings besides its XP. `visitor` gives the
    /// lamp somebody at the door pays. Lamps are rubbed so many hours after it, and
    /// before the next session, because everything is booked in order.
    private mutating func settle(
        _ base: [Skill: Double], activity: ActivityType?, share: Double = 1, at date: Date, before: [Skill: SkillTotals],
        rubbedAfter hours: Double = 3, lifting: ClueScrollSession = .init(scoredSetCountBySkill: [:], volumeBySkill: [:]),
        visitor: (inout LivedPlayer) throws -> LampGrade? = { _ in nil }
    ) throws {
        let after = fold.currentTotals
        has.sessions += 1
        has.earnedXP += Skill.allCases.reduce(0) { $0 + (after[$1]?.earned ?? 0) - (before[$1]?.earned ?? 0) }
        has.movePoints += fold.lastMovePointAward?.movePoints ?? 0
        has.kinetics += try purse.forge(from: before, to: after)

        // Copies, because both rolls are taken inside one call.
        var rolls = luck, gearRolls = gearLuck
        let draws = SessionRewardDraws.draw(
            baseXPBySkill: base, activity: activity, share: share, occurredAt: date, clueScrollRules: .default, mixingEnabled: true,
            dropRoll: { rolls.nextUnit() }, gearRoll: { _ in gearRolls.nextUnit() })
        (luck, gearLuck) = (rolls, gearRolls)

        for (skill, roll) in draws.petRolls where !has.pets.contains(skill) {
            let chance = SkillPets.chance(peakEarnedXPBefore: before[skill]?.earned ?? 0, after: after[skill]?.earned ?? 0)
            if SkillPets.wins(roll: roll, chance: chance) { has.pets.insert(skill) }
        }
        try followScroll(lifting, wonAt: draws.clueScrollRoll == nil ? nil : date, at: date)
        var lamps: [LampGrade] = []
        if let paid = try visitor(&self) { lamps.append(paid) }
        for drop in draws.sessionDrops {
            if let lamp = LampGrade(itemID: drop.itemID) {
                lamps += Array(repeating: lamp, count: drop.quantity)
            } else if drop.itemID == EconomyRehearsal.potion {
                potions += drop.quantity
            } else if FragmentSets.all.contains(where: { $0.itemID == drop.itemID }) {
                has.fragments += drop.quantity
            }
        }
        for roll in draws.gearRolls where roll.won {
            if EconomyRehearsal.recipe.contains(roll.itemID) { ingredients[roll.itemID, default: 0] += 1 } else { keep(roll.itemID) }
        }
        pourDrink()
        try rub(lamps, at: date.addingTimeInterval(hours * 3_600))
    }

    private mutating func keep(_ item: ItemID) {
        guard !has.pieces.insert(item).inserted else { return }
        has.repeats += 1
        has.repeatsThousandths += KineticsPrices.sell(item) ?? 0
    }

    /// One drink waits at a time, and the stronger goes first. Only lifting uses one.
    private mutating func pourDrink() {
        guard waiting == nil, !lifts.isEmpty else { return }
        if potions > 0 {
            potions -= 1
            waiting = EconomyRehearsal.drink(EconomyRehearsal.potion)
        } else if EconomyRehearsal.recipe.allSatisfy({ ingredients[$0, default: 0] > 0 }) {
            for item in EconomyRehearsal.recipe { ingredients[item, default: 0] -= 1 }
            waiting = EconomyRehearsal.drink(EconomyRehearsal.shake)
        }
    }

    /// Each lamp goes on the lowest skill they train that is not yet 99.
    private mutating func rub(_ lamps: [LampGrade], at date: Date) throws {
        guard without != .lamps else { return }
        for (index, lamp) in lamps.enumerated() {
            let totals = fold.currentTotals
            let open = Skill.allCases.filter { (totals[$0]?.earned ?? 0) > 0 && (totals[$0]?.level ?? 1) < LevelCurve.maximumLevel }
            guard let skill = open.min(by: { (totals[$0]?.total ?? 0) < (totals[$1]?.total ?? 0) }),
                  let xp = LampSpend.xp(for: lamp, atTotalXP: totals[skill]?.total ?? 0, rules: .default) else { continue }
            try fold.append(.grant(GrantedXPEntry(id: "lamp-\(has.lamps)", occurredAt: date.addingTimeInterval(Double(index)),
                                                  xpBySkill: [skill: Double(xp)])))
            has.lamps += 1
            has.lampXP += Double(xp)
        }
    }

    // MARK: Scrolls and visitors

    /// The open scroll is judged first. A new one comes only when none is open.
    private mutating func followScroll(_ session: ClueScrollSession, wonAt: Date?, at date: Date) throws {
        if var open = scroll {
            open.sessions += 1
            let isDone = ClueScrollJudge.evaluate(scroll: open.record, session: session, sessionsInWindow: open.sessions) >= open.record.target
            if isDone {
                has.scrolls += 1
                has.fragments += open.record.rewardQuantity
            }
            scroll = isDone ? nil : open
        }
        if let wonAt, scroll == nil {
            let reference = "session-\(has.sessions)"
            if let new = ClueScrollGenerator.generate(seed: seed, sourceRef: reference, history: scrollHistory(at: wonAt)) {
                scroll = (record: ClueScrollRecord(
                    id: Int64(has.sessions), source: .session, sourceRef: reference, templateID: new.templateID, params: new.params,
                    conditionText: new.conditionText, target: new.target, issuedAt: wonAt, completedAt: nil, completedWorkoutID: nil,
                    rewardItemID: new.rewardItemID, rewardQuantity: new.rewardQuantity), sessions: 0)
            }
        }
        sessions.append((date: date, lifting: session))
    }

    private mutating func scrollHistory(at date: Date) -> ClueScrollHistory {
        let rules = ClueScrollRules.default
        func since(_ days: Double) -> Date { date.addingTimeInterval(-days * ClueScrollConstants.secondsPerDay) }
        sessions.removeAll { $0.date < since(rules.historyDays) }
        let lifting = sessions.filter { !$0.lifting.skillsTouched.isEmpty }
        let recent = lifting.filter { $0.date >= since(rules.untrainedDays) }
        let skills = Skill.lifting.compactMap { skill -> ClueScrollHistory.SkillHistory? in
            let with = lifting.filter { $0.lifting.skillsTouched.contains(skill) }
            guard !with.isEmpty else { return nil }
            return .init(skill: skill, bestSessionSetCount: with.map { $0.lifting.scoredSetCountBySkill[skill] ?? 0 }.max() ?? 0,
                         bestSessionVolume: with.map { $0.lifting.volumeBySkill[skill] ?? 0 }.max() ?? 0)
        }
        return ClueScrollHistory(liftingSkills: skills, trainedRecentlySkills: recent.reduce(into: []) { $0.formUnion($1.lifting.skillsTouched) },
                                 sessionCount: sessions.count)
    }

    private static func scrollSession(_ exercises: [LiftingXP.Exercise]) -> ClueScrollSession {
        var sets: [Skill: Int] = [:], volume: [Skill: Double] = [:]
        for exercise in exercises {
            let moved = exercise.sets.reduce(0.0) { $0 + $1.weightKilograms * $1.repetitions }
            for share in exercise.attribution {
                sets[share.skill, default: 0] += exercise.sets.count
                volume[share.skill, default: 0] += moved
            }
        }
        return ClueScrollSession(scoredSetCountBySkill: sets, volumeBySkill: volume)
    }

    /// The Roadwarden, who is the only visitor players can meet. Nobody goes
    /// further for him than they would have gone anyway.
    private mutating func meetVisitor(_ outing: RandomEventOuting, id: String, at date: Date) throws -> LampGrade? {
        var lamp: LampGrade?
        if let open = visit {
            let isGone = open.departs.map { date >= $0 } ?? false
            let isAnswered = RandomEventTemplates.template(for: open.event.templateID).judge(params: open.event.params, outing: outing).satisfied
            if !isGone, isAnswered {
                has.visitsAnswered += 1
                lamp = LampGrade(itemID: open.event.lampGrade.itemID)
                if open.event.cosmeticItemID != nil { ownsVisitorCosmetic = true }
            }
            if isGone || isAnswered { visit = nil }
        }
        var stream = RandomEventGenerator.stream(seed: seed, sourceRef: id)
        guard RandomEventGenerator.arrives(stream: &stream, liveEventCount: visit == nil ? 0 : 1, lastArrivalAt: lastArrival, now: date)
        else { return lamp }
        let context = RandomEventContext(
            levelsBySkill: fold.currentTotals.mapValues(\.level), trainedSkills: [.endurance],
            ownedCosmetics: ownsVisitorCosmetic ? [RandomEventVisitors.visitor(for: .roadwarden).cosmeticItemID] : [],
            availablePaths: [.deviceHealth])
        guard let event = RandomEventGenerator.generate(stream: &stream, context: context), event.visitorID == .roadwarden else { return lamp }
        visit = (event: event, departs: RandomEventGenerator.departure(arrivedAt: date))
        lastArrival = date
        has.visits += 1
        return lamp
    }

    // MARK: What they have

    func note(week: Int, in career: inout CareerYears.Career) {
        for (skill, totals) in fold.currentTotals where totals.peakLevel == LevelCurve.maximumLevel && career.weeksTo99[skill] == nil {
            career.weeksTo99[skill] = week
        }
        for outfit in SkillGearRules.live.outfits
        where career.weeksToOutfit[outfit.setID] == nil && has.pieces.isSuperset(of: outfit.itemIDs) {
            career.weeksToOutfit[outfit.setID] = week
        }
    }

    func standing(afterWeek week: Int) throws -> CareerYears.Standing {
        var standing = has
        let totals = try fold.totals(evaluateDecayThrough: moment(week: week, day: 0, hour: 0))
        for skill in Skill.allCases {
            standing.levels[skill] = totals[skill]?.level ?? LevelCurve.minimumLevel
            standing.bestLevels[skill] = totals[skill]?.peakLevel ?? LevelCurve.minimumLevel
        }
        return standing
    }
}
