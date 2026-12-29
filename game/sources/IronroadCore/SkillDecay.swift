import Foundation

/// Pure per-skill XP decay maths. No I/O, no clock reads, no state: every
/// entry point takes the dates and totals it needs and returns a number.
///
/// `ironroad-app-spec.md`'s *Atrophy* section: "Unlike RuneScape, levels
/// fall. Standing still requires work, which is the whole point." The rate
/// differs by system because detraining does — strength is sticky, aerobic
/// capacity is not — so the spec gives four calibrated rows rather than one
/// constant, and every number from that table lives in `Rules` and nowhere
/// else in this file.
public enum SkillDecay {

    /// One row of the spec's table: how long a skill can go unfed, how fast
    /// it falls once decay starts, and how far it can fall.
    public struct GroupRules: Sendable, Equatable {
        /// Days a skill can go unfed before decay starts.
        public var graceDays: Double
        /// Days for the XP above the floor to halve, once past grace.
        public var halfLifeDays: Double
        /// How many levels below peak the skill can fall, at most.
        public var floorLevelsBelowPeak: Int

        public init(graceDays: Double, halfLifeDays: Double, floorLevelsBelowPeak: Int) {
            self.graceDays = graceDays
            self.halfLifeDays = halfLifeDays
            self.floorLevelsBelowPeak = floorLevelsBelowPeak
        }
    }

    /// The spec's *Atrophy* table, one `GroupRules` per row.
    ///
    /// Lifting's eleven skills share one row. Endurance and conditioning
    /// share `cardio`. Flexibility and prayer are both `Skill.Category
    /// .passive` — `Skill` has no finer-grained category — but the spec
    /// gives them different numbers, so each keeps its own named field
    /// rather than being folded into one "passive" row that would average
    /// them incorrectly.
    public struct Rules: Sendable, Equatable {
        public var lifting: GroupRules
        public var cardio: GroupRules
        public var flexibility: GroupRules
        public var prayer: GroupRules

        public init(
            lifting: GroupRules = GroupRules(
                graceDays: 21, halfLifeDays: 28, floorLevelsBelowPeak: 12
            ),
            cardio: GroupRules = GroupRules(
                graceDays: 7, halfLifeDays: 28, floorLevelsBelowPeak: 25
            ),
            flexibility: GroupRules = GroupRules(
                graceDays: 7, halfLifeDays: 42, floorLevelsBelowPeak: 20
            ),
            prayer: GroupRules = GroupRules(
                graceDays: 14, halfLifeDays: 56, floorLevelsBelowPeak: 15
            )
        ) {
            self.lifting = lifting
            self.cardio = cardio
            self.flexibility = flexibility
            self.prayer = prayer
        }

        public static let `default` = Rules()

        /// Which row governs `skill`. Exhaustive over `Skill`, not
        /// `Skill.Category`, precisely because the category alone cannot
        /// distinguish flexibility from prayer.
        public func group(for skill: Skill) -> GroupRules {
            switch skill {
            case .flexibility: return flexibility
            case .prayer: return prayer
            case .endurance, .conditioning: return cardio
            case .chest, .back, .shoulders, .biceps, .triceps, .forearms,
                 .quads, .hamstrings, .glutes, .calves, .core:
                return lifting
            }
        }
    }

    private static let secondsPerDay: Double = 86_400

    /// The XP `skill` should hold at `evaluatedAt`, given its all-time peak
    /// (`earned + granted` — decay never lowers it) and when it was last fed
    /// by a real session.
    ///
    /// Unchanged inside grace, because nothing decays there — the formula
    /// only ever runs on `peakXP` itself, never on some separately-tracked
    /// "value at grace end", because nothing can have changed `peakXP`
    /// between a session and the moment its own grace ends without also
    /// pushing `lastFedAt` forward and restarting grace. Past grace:
    ///
    /// ```
    /// floor + (peakXP − floor) × 0.5^(daysPastGrace / halfLife)
    /// ```
    ///
    /// `floor` is the XP for `peakLevel − floorLevelsBelowPeak` (clamped to
    /// level 1). Monotonic in elapsed time by construction — `0.5^x` only
    /// shrinks as `x` grows — so the projection is path-independent:
    /// evaluating once at day 30 or once a day for 30 days lands on the same
    /// target, which is what makes a restart or a long QA clock advance safe
    /// to catch up in one go.
    public static func projection(
        peakXP: Double,
        lastFedAt: Date,
        evaluatedAt: Date,
        rules: GroupRules,
        pausedSeconds: Double = 0
    ) -> Double {
        guard peakXP.isFinite, peakXP > 0 else { return 0 }

        // Non-finite or negative input is treated as "no pause" rather than
        // trapped: this is a projection, not a boundary validator, and a
        // stray NaN/negative must never make decay fall in reverse.
        let safePausedSeconds = pausedSeconds.isFinite ? max(0, pausedSeconds) : 0
        let effectiveEvaluatedAt = evaluatedAt.addingTimeInterval(-safePausedSeconds)

        let elapsedSeconds = effectiveEvaluatedAt.timeIntervalSince(lastFedAt)
        let elapsedDays = max(0, elapsedSeconds / secondsPerDay)
        guard elapsedDays > rules.graceDays else { return peakXP }

        let peakLevel = level(forXP: peakXP)
        let floorLevel = max(LevelCurve.minimumLevel, peakLevel - rules.floorLevelsBelowPeak)
        let floorXP = Double(LevelCurve.xp(forLevel: floorLevel))
        guard peakXP > floorXP else { return floorXP }

        let daysPastGrace = elapsedDays - rules.graceDays
        // The half-life base is the definition of "half-life", not a
        // spec-calibrated figure — it is the same `0.5` for every skill, so
        // it is not a field of `Rules`; only `halfLifeDays` (how many days
        // per halving) varies by group and lives there.
        let ratio = pow(0.5, daysPastGrace / rules.halfLifeDays)
        return floorXP + (peakXP - floorXP) * ratio
    }

    /// How much XP `skill` should lose between now and `evaluatedAt`: the
    /// gap between its current total and the projection, never negative.
    ///
    /// A session that raised `peakXP` since the last evaluation already
    /// restores the gap on its own — `currentTotal` is `peakXP` minus
    /// whatever decay has already been appended, and `peakXP` only grows —
    /// so this function needs no separate "decayed so far" input to avoid
    /// double-counting; the caller's `currentTotal` already reflects it.
    public static func amountToRemove(
        currentTotal: Double,
        peakXP: Double,
        lastFedAt: Date,
        evaluatedAt: Date,
        rules: GroupRules,
        pausedSeconds: Double = 0
    ) -> Double {
        let target = projection(
            peakXP: peakXP, lastFedAt: lastFedAt, evaluatedAt: evaluatedAt, rules: rules,
            pausedSeconds: pausedSeconds
        )
        return max(0, currentTotal - target)
    }

    // MARK: - Pause

    /// One stretch of wall-clock time during which no skill's decay clock
    /// advances (the *Pause* toggle, `docs/superpowers/specs/2026-09-15-decay-pause-design.md`).
    /// `end` is `nil` while the pause is still open; storage keeps it exactly
    /// as the person left it, never truncated -- only `effectiveIntervals`
    /// derives the truncated, evaluation-ready version.
    public struct PauseInterval: Sendable, Equatable {
        public let start: Date
        public let end: Date?
        /// The time before the player joined. Nobody chose it, so it uses none
        /// of the year's allowance.
        public let isBeforeJoining: Bool

        public init(start: Date, end: Date?, isBeforeJoining: Bool = false) {
            self.start = start
            self.end = end
            self.isBeforeJoining = isBeforeJoining
        }

        /// No skill fades before its player joined, whatever they had done by then.
        public static func beforeJoining(at joined: Date) -> PauseInterval {
            PauseInterval(start: Date(timeIntervalSince1970: 0), end: joined, isBeforeJoining: true)
        }
    }

    /// The one tunable of Atrophy's *Pause*: how many seconds a person may
    /// spend paused in one UTC calendar year.
    public struct PauseRules: Sendable, Equatable {
        public var allowanceSecondsPerYear: Double

        public init(allowanceSecondsPerYear: Double = 28 * 86_400) {
            self.allowanceSecondsPerYear = allowanceSecondsPerYear
        }

        public static let `default` = PauseRules()
    }

    /// The proleptic-Gregorian day number of `date` since the epoch, in UTC.
    /// Pure integer arithmetic (Howard Hinnant's `days_from_civil`/
    /// `civil_from_days`) rather than `Calendar`/`TimeZone`, so a calendar
    /// year boundary never depends on a container's tzdata being installed --
    /// the same reasoning `SQLiteSkillDecayStore.epochDay` already applies to
    /// day boundaries, extended here to year boundaries.
    private static func epochDay(_ date: Date) -> Int {
        Int((date.timeIntervalSince1970 / secondsPerDay).rounded(.down))
    }

    private static func civilYear(fromEpochDay day: Int) -> Int {
        let z = day + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097 // [0, 146096]
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365 // [0, 399]
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100) // [0, 365]
        let mp = (5 * doy + 2) / 153 // [0, 11]
        let month = mp + (mp < 10 ? 3 : -9) // [1, 12]
        return y + (month <= 2 ? 1 : 0)
    }

    private static func epochDay(fromCivilYear year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400 // [0, 399]
        let mp = (month + 9) % 12 // [0, 11]
        let doy = (153 * mp + 2) / 5 + day - 1 // [0, 365]
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy // [0, 146096]
        return era * 146_097 + doe - 719_468
    }

    /// The UTC calendar year `date` falls in.
    public static func utcYear(of date: Date) -> Int {
        civilYear(fromEpochDay: epochDay(date))
    }

    /// Midnight UTC on 1 January of `year`.
    private static func startOfUTCYear(_ year: Int) -> Date {
        Date(timeIntervalSince1970: Double(epochDay(fromCivilYear: year, month: 1, day: 1)) * secondsPerDay)
    }

    /// Sorted, non-overlapping, closed at `now`, and truncated wherever the
    /// UTC calendar year's allowance runs out. This is the only interval list
    /// any evaluation may use.
    ///
    /// Every raw interval is first closed at `now` (an open one still being
    /// lived through counts only up to the instant being evaluated) and
    /// merged with any it touches or overlaps, then split at each UTC
    /// year boundary it crosses -- so no one segment ever spans two years --
    /// and finally walked in chronological order against a running per-year
    /// budget: a segment that would push a year over its allowance is cut
    /// short there, and the seconds after that cut are simply dropped from
    /// that year, never carried into whatever segment starts the next one.
    /// A segment in a later year always gets that year's own fresh budget,
    /// regardless of how the previous year's ended -- exactly how a pause
    /// that starts in December with only days left keeps going into January
    /// on the new year's own allowance.
    public static func effectiveIntervals(
        _ raw: [PauseInterval], rules: PauseRules, now: Date
    ) -> [PauseInterval] {
        if let before = raw.first(where: \.isBeforeJoining), let joined = before.end {
            let end = min(joined, now)
            // Nobody can pause before they join. The clip keeps the two apart all the same.
            let chosen = raw.filter { !$0.isBeforeJoining && ($0.end ?? .distantFuture) > joined }
                .map { PauseInterval(start: max($0.start, joined), end: $0.end) }
            let first = end > before.start ? [PauseInterval(start: before.start, end: end)] : []
            return first + effectiveIntervals(chosen, rules: rules, now: now)
        }
        let closed: [(start: Date, end: Date)] = raw.compactMap { interval in
            guard interval.start.timeIntervalSince1970.isFinite else { return nil }
            let end = min(interval.end ?? now, now)
            guard end.timeIntervalSince1970.isFinite, end > interval.start else { return nil }
            return (start: interval.start, end: end)
        }.sorted { $0.start < $1.start }

        var merged: [(start: Date, end: Date)] = []
        for interval in closed {
            if let last = merged.last, interval.start <= last.end {
                merged[merged.count - 1].end = max(last.end, interval.end)
            } else {
                merged.append(interval)
            }
        }

        var segments: [(start: Date, end: Date, year: Int)] = []
        for interval in merged {
            var segmentStart = interval.start
            while segmentStart < interval.end {
                let year = utcYear(of: segmentStart)
                let segmentEnd = min(interval.end, startOfUTCYear(year + 1))
                segments.append((start: segmentStart, end: segmentEnd, year: year))
                segmentStart = segmentEnd
            }
        }

        var usedByYear: [Int: Double] = [:]
        var effective: [(start: Date, end: Date)] = []
        for segment in segments {
            let used = usedByYear[segment.year] ?? 0
            let remaining = max(0, rules.allowanceSecondsPerYear - used)
            guard remaining > 0 else { continue }
            let length = segment.end.timeIntervalSince(segment.start)
            let allowed = min(remaining, length)
            guard allowed > 0 else { continue }
            let truncatedEnd = segment.start.addingTimeInterval(allowed)
            usedByYear[segment.year] = used + allowed
            if let last = effective.last, last.end == segment.start {
                effective[effective.count - 1].end = truncatedEnd
            } else {
                effective.append((start: segment.start, end: truncatedEnd))
            }
        }

        return effective.map { PauseInterval(start: $0.start, end: $0.end) }
    }

    /// Seconds of `intervals` (already effective) falling inside `start...end`.
    public static func pausedSeconds(
        in intervals: [PauseInterval], from start: Date, to end: Date
    ) -> Double {
        guard end > start else { return 0 }
        var total = 0.0
        for interval in intervals {
            guard let intervalEnd = interval.end else { continue }
            let overlapStart = max(interval.start, start)
            let overlapEnd = min(intervalEnd, end)
            guard overlapEnd > overlapStart else { continue }
            total += overlapEnd.timeIntervalSince(overlapStart)
        }
        return total
    }

    /// Where grace ends for one skill's decay clock under `pausedIntervals`
    /// (already effective: sorted, non-overlapping, closed): the earliest
    /// wall-clock instant at which effective elapsed time since `lastFedAt`,
    /// wall-clock time minus paused seconds, reaches `graceDays`. One
    /// left-to-right pass: every paused stretch before the answer
    /// contributes no effective time, so the cursor jumps over it; once the
    /// remaining budget fits in the unpaused gap that follows, that gap's
    /// start plus the remainder is the answer. The nightly SQLite store and
    /// the projection fold both call this, so their first decayed day agrees.
    public static func graceEndInstant(
        lastFedAt: Date, graceDays: Double, pausedIntervals: [PauseInterval]
    ) -> Date {
        let target = graceDays * secondsPerDay
        var cursor = lastFedAt
        var elapsed = 0.0
        for interval in pausedIntervals {
            guard let intervalEnd = interval.end, intervalEnd > lastFedAt else { continue }
            let start = max(interval.start, cursor)
            guard start < intervalEnd else { continue }
            let gap = start.timeIntervalSince(cursor)
            if gap > 0 {
                if elapsed + gap >= target {
                    return cursor.addingTimeInterval(target - elapsed)
                }
                elapsed += gap
                cursor = start
            }
            cursor = max(cursor, intervalEnd)
        }
        return cursor.addingTimeInterval(target - elapsed)
    }

    // MARK: - Fading speed

    /// How fast a player has chosen for skills to fade
    /// (`docs/superpowers/specs/2026-12-27-fading-redesign-design.md`). One
    /// wait for every skill. How fast and how far a skill then falls stays its
    /// own, except on Hard.
    public enum Speed: String, Codable, Sendable, CaseIterable, Equatable {
        case easy, normal, hard

        /// What every player starts on.
        public static let initial = Speed.normal

        public var graceDays: Double { self == .easy ? 14 : 7 }

        public func rules(from base: GroupRules) -> GroupRules {
            GroupRules(graceDays: graceDays,
                       halfLifeDays: self == .hard ? base.halfLifeDays / 2 : base.halfLifeDays,
                       floorLevelsBelowPeak: self == .hard ? base.floorLevelsBelowPeak + 3 : base.floorLevelsBelowPeak)
        }
    }

    /// The speed in force from `startsAt` until the next change.
    public struct SpeedChange: Sendable, Equatable {
        public let startsAt: Date
        public let speed: Speed

        public init(startsAt: Date, speed: Speed) {
            self.startsAt = startsAt
            self.speed = speed
        }
    }

    /// The rules in force at `date`: the chosen speed's, or `base` before the
    /// first change.
    public static func rules(at date: Date, base: GroupRules, speeds: [SpeedChange]) -> GroupRules {
        speeds.last { $0.startsAt <= date }?.speed.rules(from: base) ?? base
    }

    /// How much XP a skill loses between `start` and `end`, having lost
    /// `decayedXP` before.
    ///
    /// Up to the first speed change this is the older sum, drawn from the peak
    /// and blind to muscle memory, so nothing already decided moves. From then on the skill fades from the
    /// XP it holds, towards the floor below its peak, whenever its wait is over
    /// under the speed in force. A gentler speed can stop the fading and never
    /// gives XP back. `speeds` is in date order; `pausedIntervals` is effective.
    public static func amountToRemove(
        peakXP: Double, decayedXP: Double, muscleMemoryXP: Double, lastFedAt: Date, from start: Date, to end: Date,
        base: GroupRules, speeds: [SpeedChange], pausedIntervals: [PauseInterval]
    ) -> Double {
        func older(at date: Date) -> Double {
            amountToRemove(currentTotal: max(0, peakXP - decayedXP), peakXP: peakXP, lastFedAt: lastFedAt, evaluatedAt: date, rules: base,
                           pausedSeconds: pausedSeconds(in: pausedIntervals, from: lastFedAt, to: date))
        }
        guard let first = speeds.first, first.startsAt < end else { return older(at: end) }
        let held = peakXP + muscleMemoryXP - decayedXP
        var total = held
        if start < first.startsAt, lastFedAt < first.startsAt { total -= older(at: first.startsAt) }
        for (index, change) in speeds.enumerated() {
            let rules = change.speed.rules(from: base)
            let changesAt = index + 1 < speeds.count ? min(speeds[index + 1].startsAt, end) : end
            let fadesFrom = max(change.startsAt, start,
                                graceEndInstant(lastFedAt: lastFedAt, graceDays: rules.graceDays, pausedIntervals: pausedIntervals))
            guard fadesFrom < changesAt else { continue }
            let floorXP = Double(LevelCurve.xp(forLevel: floorLevel(peakXP: peakXP, rules: rules)))
            guard total > floorXP else { continue }
            let seconds = changesAt.timeIntervalSince(fadesFrom) - pausedSeconds(in: pausedIntervals, from: fadesFrom, to: changesAt)
            total = floorXP + (total - floorXP) * pow(0.5, max(0, seconds) / secondsPerDay / rules.halfLifeDays)
        }
        return max(0, held - total)
    }

    /// The first instant a skill last trained at `lastFedAt` can lose XP.
    public static func fadingStartsAt(
        lastFedAt: Date, base: GroupRules, speeds: [SpeedChange], pausedIntervals: [PauseInterval]
    ) -> Date {
        func waitEnds(_ rules: GroupRules) -> Date {
            graceEndInstant(lastFedAt: lastFedAt, graceDays: rules.graceDays, pausedIntervals: pausedIntervals)
        }
        let older = waitEnds(base)
        guard let first = speeds.first, older >= first.startsAt else { return older }
        for (index, change) in speeds.enumerated() {
            let starts = max(change.startsAt, waitEnds(change.speed.rules(from: base)))
            if index + 1 == speeds.count || starts < speeds[index + 1].startsAt { return starts }
        }
        return older
    }

    /// When the skill loses each level still to go if it goes untrained and
    /// `rules` stay in force, soonest first, down to the lowest it can fall.
    public static func drops(
        currentTotal: Double, peakXP: Double, lastFedAt: Date, now: Date, rules: GroupRules, pausedIntervals: [PauseInterval]
    ) -> [Date] {
        guard currentTotal.isFinite, peakXP.isFinite, currentTotal > 0 else { return [] }
        let level = level(forXP: currentTotal)
        let floor = floorLevel(peakXP: peakXP, rules: rules)
        guard level > floor else { return [] }
        let floorXP = Double(LevelCurve.xp(forLevel: floor))
        let starts = max(now, graceEndInstant(lastFedAt: lastFedAt, graceDays: rules.graceDays, pausedIntervals: pausedIntervals))
        return stride(from: level, to: floor, by: -1).compactMap { lost in
            let days = rules.halfLifeDays * log2((currentTotal - floorXP) / (Double(LevelCurve.xp(forLevel: lost)) - floorXP))
            return days.isFinite ? starts.addingTimeInterval(max(0, days) * secondsPerDay) : nil
        }
    }

    private static func floorLevel(peakXP: Double, rules: GroupRules) -> Int {
        max(LevelCurve.minimumLevel, level(forXP: peakXP) - rules.floorLevelsBelowPeak)
    }

    /// Allowance still unused in the UTC calendar year containing `date`,
    /// given the effective intervals, never negative.
    public static func remainingAllowanceSeconds(
        in intervals: [PauseInterval], forYearContaining date: Date, rules: PauseRules
    ) -> Double {
        let year = utcYear(of: date)
        let used = pausedSeconds(
            in: intervals, from: startOfUTCYear(year), to: startOfUTCYear(year + 1)
        )
        return max(0, rules.allowanceSecondsPerYear - used)
    }

    /// `LevelCurve.level(forXP:)` takes `Int`; a huge-but-finite peak (a
    /// generous grant, a fuzz value) must clamp rather than trap the
    /// `Double` -> `Int` conversion. Mirrors `SkillPayload.init(totals:)`'s
    /// identical guard at the display boundary.
    private static func level(forXP xp: Double) -> Int {
        let maximumLevelXP = Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel))
        if xp >= maximumLevelXP { return LevelCurve.maximumLevel }
        guard xp.isFinite, xp > 0 else { return LevelCurve.minimumLevel }
        return LevelCurve.level(forXP: Int(xp.rounded(.down)))
    }
}
