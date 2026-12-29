import Foundation

public struct RunPreviewFigures: Sendable, Equatable {
    public struct NextLevel: Sendable, Equatable {
        public let skill: Skill
        public let level: Int
        /// If the rest goes at the pace of the last half minute. What is done stays as it was done.
        public let metresAway: Double
    }

    public let total: Double
    public let bySkill: [Skill: Double]
    /// Endurance or Conditioning: the one this run is mostly paid to. A stretch has only Flexibility.
    public let lead: Skill
    /// The nearest level, wherever it is.
    public let nextLevel: NextLevel?
    /// Every level from here to the end that was set, the nearest first. Empty with no end.
    public let ahead: [NextLevel]

    init(total: Double, bySkill: [Skill: Double], lead: Skill, nextLevel: NextLevel? = nil, ahead: [NextLevel] = []) {
        self.total = total
        self.bySkill = bySkill
        self.lead = lead
        self.nextLevel = nextLevel
        self.ahead = ahead
    }
}

/// What a run pays so far, by the rules the server pays it by.
public enum RunPreview {
    public enum Answer: Sendable, Equatable {
        case figures(RunPreviewFigures)
        /// "XP waiting": the server's figures are not here, or this app is too old for them.
        case waiting
        /// Nothing has said how far it went.
        case noDistance
        /// The pace is not a person's.
        case checkDistance
    }

    /// What Finish would pay now, so it falls when the player slows or stands
    /// still. Metres come in steps, and the time since the last one is held
    /// against them only once it is more than a wait (`RunBody.secondsPaid`).
    public static func read(_ body: RunBody, at now: Date) -> Answer {
        let isFinished = body.finishPressedAt != nil
        // On the way a ride indoors needs no distance, once anything has said its
        // watts. From Finish on it needs neither, a stretch never does, and nothing else is worth anything without.
        guard isFinished ? !body.needsDistance : body.distance != nil || body.stretches != nil || body.isPaidByPower && body.averageWatts != nil
        else { return .noDistance }
        let metres = body.distance ?? 0
        guard let player = body.figures, let version = ScoringVersion.supported(id: player.scoringVersion) else { return .waiting }
        // A ride paid by its watts is paid for every second of them, and a stretch for what was held.
        let seconds = isFinished || body.isPaidByPower || body.stretches != nil ? body.paidSeconds(at: body.end(at: now)) : body.secondsPaid(at: now)
        let paid: Paid
        do {
            guard let answer = try pay(body, metres: metres, seconds: seconds, player: player, version: version) else {
                // The first seconds can read faster than anybody runs. That is not the player's to mend, nor
                // anything lost: what was last shown stands until the pace is a person's again.
                return isFinished ? .checkDistance
                    : .figures(.init(total: body.highestTotal, bySkill: body.highestXP, lead: body.lead ?? .endurance, nextLevel: nil))
            }
            paid = answer
        } catch {
            return .waiting
        }
        guard !isFinished else {
            return .figures(.init(total: paid.total, bySkill: paid.xp, lead: paid.lead, nextLevel: nil))
        }
        let ahead = levelsAhead(body, metres: metres, seconds: seconds, paid: paid, player: player, version: version)
        return .figures(.init(total: paid.total, bySkill: paid.xp, lead: paid.lead, nextLevel: ahead.next, ahead: ahead.all))
    }

    /// What so many seconds of a guided stretch pay. Nil while the server's figures are not here.
    public static func held(_ body: RunBody, seconds: Double) -> Double? {
        guard let player = body.figures, let version = ScoringVersion.supported(id: player.scoringVersion) else { return nil }
        guard seconds > 0 else { return 0 }
        return (try? pay(body, metres: 0, seconds: seconds, player: player, version: version))?.total
    }

    private struct Paid {
        let xp: [Skill: Double]
        let lead: Skill
        var total: Double { xp.total }
    }

    /// Nil when the scorer refuses it. `whole` is the run that these metres are part of. With none it is foretold from them.
    private static func pay(_ body: RunBody, metres: Double, seconds: Double, whole course: (metres: Double, seconds: Double)? = nil,
                            player: TrainPlayerFigures, version: ScoringVersion) throws -> Paid? {
        let activity = body.evidence(metres: metres, activeSeconds: seconds).activity
        func score(_ metres: Double, _ seconds: Double) throws -> ActivityScore? {
            var evidence = body.evidence(metres: metres, activeSeconds: seconds)
            evidence.flexibilityMinutesEarlierToday = player.flexibilityMinutesEarlierToday
            let score = try ActivityScoring.score(evidence, version: version)
            return switch score.method {
            case .performanceDistance, .performancePower, .flexibilityMinutes: score
            // By its time, with nothing better to go by.
            case .durationEstimate where body.isPaidByPower || body.finishPressedAt != nil: score
            default: nil
            }
        }
        guard seconds > 0, metres > 0 || body.isPaidByPower || body.stretches != nil || body.finishPressedAt != nil else {
            return body.finishPressedAt == nil ? Paid(xp: [:], lead: body.lead ?? .endurance) : nil
        }
        guard let now = try score(metres, seconds) else { return nil }
        var base = now.skillShares
        // A run that is planned longer than ten minutes trains Endurance from its first step.
        if body.finishPressedAt == nil, metres > 0, let course = course ?? wholeRun(body, metres: metres, seconds: seconds),
           let whole = try score(course.metres, course.seconds), whole.baseXP > 0 {
            base = whole.skillShares.mapValues { $0 * now.baseXP / whole.baseXP }
        }
        let totals = Dictionary(player.totalsBefore.compactMap { row in
            Skill(rawValue: row.skill).map { skill in
                (skill, SkillTotals(skill: skill, earned: row.earned, granted: row.granted, decayed: row.decayed, muscleMemory: row.muscleMemory))
            }
        }) { first, _ in first }
        // A run from Health has no Energy and no drink on it.
        let factor = (player.trainingMultiplier ?? 1) * (player.comebackMultiplier ?? 1)
        let graded = try WorkoutScoring.grade(baseXPBySkill: base, version: version, totalsBefore: totals, creditedMultiplier: factor,
                                              gear: player.skillGear?.multipliers(in: activity) ?? [:])
        let xp = graded.progressionBeforeEnergy.merging(graded.rawMuscleMemoryBonus, uniquingKeysWith: +).mapValues { $0 * factor }
        let lead: Skill = body.stretches != nil ? .flexibility : (base[.conditioning] ?? 0) > (base[.endurance] ?? 0) ? .conditioning : .endurance
        return Paid(xp: xp, lead: lead)
    }

    /// What this will be at the pace of the whole of it so far. Nil with no end that was set, and past it.
    private static func wholeRun(_ body: RunBody, metres: Double, seconds: Double) -> (metres: Double, seconds: Double)? {
        guard metres > 0, let planned = body.wholeMetres(metres: metres, seconds: seconds), planned > metres else { return nil }
        // The time set is taken as it is. Worked out again from the metres it can come to a hair over ten minutes, which is Endurance.
        return (planned, body.plannedMetres == nil ? body.plannedSeconds ?? seconds : seconds * planned / metres)
    }

    /// The skills that this trains, before it has gone far enough to be paid. Empty where nobody can say.
    public static func trained(by body: RunBody) -> Set<Skill> {
        let usual = JourneyKit.kit(for: body.activity).usualSpeed, metres = body.plannedMetres ?? body.plannedSeconds.map { $0 * usual } ?? 1_000
        return Set(xp(body, metres: metres, seconds: body.plannedSeconds ?? metres / usual).filter { $0.value > 0 }.keys)
    }

    /// What it would pay at this distance after this time, for the map to look ahead by. Empty where nobody can say.
    static func xp(_ body: RunBody, metres: Double, seconds: Double) -> [Skill: Double] {
        guard let player = body.figures, let version = ScoringVersion.supported(id: player.scoringVersion),
              let paid = try? pay(body, metres: metres, seconds: seconds, player: player, version: version) else { return [:] }
        return paid.xp
    }

    /// Into so many parts the rest is cut, with a straight line across each.
    private static let parts = 24

    /// The levels that going on as in the last half minute brings: all of them up to the end that was set, and the nearest wherever it is.
    private static func levelsAhead(_ body: RunBody, metres: Double, seconds: Double, paid: Paid, player: TrainPlayerFigures,
                                    version: ScoringVersion) -> (next: RunPreviewFigures.NextLevel?, all: [RunPreviewFigures.NextLevel]) {
        // The first metres are too few to foretell anything by.
        // Of a ride with no watts nobody can say where it brings a level, for its XP goes by time alone.
        guard metres >= 50, !body.isPaidByPower || seconds >= 60 && body.averageWatts != nil else { return (nil, []) }
        // Standing still, there is only the whole of it to go by.
        let each = body.pace.pace.map { $0 / 1_000 } ?? seconds / metres
        // One whole for all of it, or a run of about ten minutes would change what it trains from one second to the next.
        let whole = wholeRun(body, metres: metres, seconds: seconds)
        func later(_ further: Double) -> [Skill: Double]? {
            let after = try? pay(body, metres: metres + further, seconds: seconds + further * each, whole: whole, player: player, version: version)
            return after?.lead == paid.lead ? after?.xp : nil
        }
        let start = Dictionary(player.totalsBefore.compactMap { row in
            Skill(rawValue: row.skill).map { skill in
                (skill, SkillTotals(skill: skill, earned: row.earned, granted: row.granted, decayed: row.decayed, muscleMemory: row.muscleMemory).total)
            }
        }) { first, _ in first }
        /// Those between two places, on the straight line from one to the other.
        func levels(_ skill: Skill, from: (metres: Double, xp: Double), to: (metres: Double, xp: Double), above reached: Int, upTo top: Int)
            -> [RunPreviewFigures.NextLevel] {
            guard to.xp > from.xp, top > reached else { return [] }
            return (reached + 1...top).map { level in
                let share = (Double(LevelCurve.xp(forLevel: level)) - (start[skill] ?? 0) - from.xp) / (to.xp - from.xp)
                return .init(skill: skill, level: level, metresAway: from.metres + max(0, share) * (to.metres - from.metres))
            }
        }
        func level(_ skill: Skill, _ xp: Double) -> Int { min(LevelCurve.maximumLevel, SkillTotals.level(forTotal: (start[skill] ?? 0) + xp)) }
        func nearestFirst(_ one: RunPreviewFigures.NextLevel, _ other: RunPreviewFigures.NextLevel) -> Bool {
            (one.metresAway, one.skill.rawValue, one.level) < (other.metresAway, other.skill.rawValue, other.level)
        }

        var all: [RunPreviewFigures.NextLevel] = [], reached = paid.xp.reduce(into: [Skill: Int]()) { $0[$1.key] = level($1.key, $1.value) }
        let rest = body.plannedMetres.map { $0 - metres } ?? body.plannedSeconds.map { ($0 - seconds) / each } ?? 0
        if rest > 0 {
            var before = (metres: 0.0, xp: paid.xp)
            for part in 1...parts {
                let further = rest * Double(part) / Double(parts)
                guard let xp = later(further) else { break }
                for (skill, now) in xp {
                    let top = level(skill, now), had = reached[skill] ?? level(skill, 0)
                    all += levels(skill, from: (before.metres, before.xp[skill] ?? 0), to: (further, now), above: had, upTo: top)
                    reached[skill] = max(had, top)
                }
                before = (further, xp)
            }
            all.sort(by: nearestFirst)
        }
        if let first = all.first { return (first, all) }
        let step = 100.0
        guard let after = later(step) else { return (nil, []) }
        let next = paid.xp.flatMap { skill, xp in
            let own = level(skill, xp)
            return levels(skill, from: (0, xp), to: (step, after[skill] ?? 0), above: own, upTo: min(LevelCurve.maximumLevel, own + 1))
        }.min(by: nearestFirst)
        return (next, [])
    }
}
