import Foundation

public struct RunPreviewFigures: Sendable, Equatable {
    public struct NextLevel: Sendable, Equatable {
        public let skill: Skill
        public let level: Int
        /// At the pace, or the watts, of the run so far.
        public let metresAway: Double
    }

    public let total: Double
    public let bySkill: [Skill: Double]
    /// Endurance or Conditioning: the one this run is mostly paid to. A stretch has only Flexibility.
    public let lead: Skill
    /// The nearest level.
    public let nextLevel: NextLevel?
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
        return .figures(.init(total: paid.total, bySkill: paid.xp, lead: paid.lead,
                              nextLevel: nextLevel(body, metres: metres, seconds: seconds, paid: paid, player: player, version: version)))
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

    /// Nil when the scorer refuses it.
    private static func pay(_ body: RunBody, metres: Double, seconds: Double, player: TrainPlayerFigures,
                            version: ScoringVersion) throws -> Paid? {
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
        if body.finishPressedAt == nil, metres > 0, let planned = body.wholeMetres(metres: metres, seconds: seconds), planned > metres,
           // The time set is taken as it is. Worked out again from the metres it can come to a hair over ten minutes, which is Endurance.
           let whole = try score(planned, body.plannedMetres == nil ? body.plannedSeconds ?? seconds : seconds * planned / metres), whole.baseXP > 0 {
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

    /// What it would pay at this distance after this time, for the map to look ahead by. Empty where nobody can say.
    static func xp(_ body: RunBody, metres: Double, seconds: Double) -> [Skill: Double] {
        guard let player = body.figures, let version = ScoringVersion.supported(id: player.scoringVersion),
              let paid = try? pay(body, metres: metres, seconds: seconds, player: player, version: version) else { return [:] }
        return paid.xp
    }

    /// The first level that running on at the same pace brings.
    private static func nextLevel(_ body: RunBody, metres: Double, seconds: Double, paid: Paid, player: TrainPlayerFigures,
                                  version: ScoringVersion) -> RunPreviewFigures.NextLevel? {
        let step = 100.0
        // The first metres are too few to foretell anything by.
        // Of a ride with no watts nobody can say where it brings a level, for its XP goes by time alone.
        guard metres >= 50, !body.isPaidByPower || seconds >= 60 && body.averageWatts != nil,
              let after = try? pay(body, metres: metres + step, seconds: seconds * (metres + step) / metres, player: player, version: version),
              after.lead == paid.lead else { return nil }
        return paid.xp.compactMap { skill, xp -> RunPreviewFigures.NextLevel? in
            let row = player.totalsBefore.first { $0.skill == skill.rawValue }
            let total = SkillTotals(skill: skill, earned: row?.earned ?? 0, granted: row?.granted ?? 0, decayed: row?.decayed ?? 0,
                                    muscleMemory: row?.muscleMemory ?? 0).total + xp
            let level = SkillTotals.level(forTotal: total) + 1, rate = ((after.xp[skill] ?? 0) - xp) / step
            guard level <= LevelCurve.maximumLevel, rate > 0 else { return nil }
            return .init(skill: skill, level: level, metresAway: (Double(LevelCurve.xp(forLevel: level)) - total) / rate)
        }.min { ($0.metresAway, $0.skill.rawValue) < ($1.metresAway, $1.skill.rawValue) }
    }
}
