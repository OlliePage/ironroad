import Foundation

/// The race of a run, by the run's own clock and distance. Whoever moves the
/// run on calls these beside `reach`, `clock.pause` and `clock.resume`.
extension RunBody {
    /// After every reading, and once a second where nothing measures it. While
    /// the first fix is awaited you stand on the road, so that the race begins
    /// where you are and does not jump there.
    @discardableResult
    public mutating func reachRace(at now: Date, isLooking: Bool = false, ahead: [LevelAhead] = [], reached: [(skill: Skill, level: Int)] = []) -> [LevelPassed] {
        guard metres != nil || !isLooking else { return [] }
        let metres = metres, seconds = clock.raceSeconds(at: now), active = clock.activeSeconds(at: now)
        let speed = pace.pace.map { 1_000 / $0 } ?? JourneyKit.kit(for: activity).usualSpeed
        return race?.read(metres: metres, raceSeconds: seconds, activeSeconds: active, speed: speed, measuredAt: measuredAt, ahead: ahead,
                          reached: reached) ?? []
    }

    /// The same, with the levels by the XP on screen.
    @discardableResult
    public mutating func reachRace(at now: Date, isLooking: Bool, worth: RunPreviewFigures?) -> [LevelPassed] {
        guard let worth, let metres else { return reachRace(at: now, isLooking: isLooking) }
        let coming = worth.ahead.isEmpty ? worth.nextLevel.map { [$0] } ?? [] : worth.ahead
        let ahead = coming.map { LevelAhead(skill: $0.skill, level: $0.level, atMetres: metres + $0.metresAway) }
        let reached = (figures?.totalsBefore ?? []).compactMap { row -> (skill: Skill, level: Int)? in
            guard let skill = Skill(rawValue: row.skill) else { return nil }
            // A skill that is no longer paid stands where it did at START, so a level it had reached is taken back.
            let xp = worth.bySkill[skill] ?? 0
            let total = SkillTotals(skill: skill, earned: row.earned, granted: row.granted, decayed: row.decayed, muscleMemory: row.muscleMemory).total
            return (skill, SkillTotals.level(forTotal: total + xp))
        }
        return reachRace(at: now, ahead: ahead, reached: reached.sorted { worth.bySkill[$0.skill] ?? 0 > worth.bySkill[$1.skill] ?? 0 })
    }

    public mutating func pauseRace(at now: Date) {
        let seconds = clock.raceSeconds(at: now)
        race?.pause(atRaceSeconds: seconds)
    }

    public mutating func resumeRace(at now: Date) {
        let seconds = clock.raceSeconds(at: now)
        // You stood still, so the last figure is true until now.
        if measuredAt != nil { measuredAt = seconds }
        race?.resume(atRaceSeconds: seconds)
    }

    public mutating func race(_ ghost: Ghost, at now: Date) {
        let seconds = clock.raceSeconds(at: now)
        race?.choose(ghost, atRaceSeconds: seconds)
    }

    /// "Slower" and "Faster". From a ghost with no pace of its own they start from yours.
    public mutating func stepRace(isFaster: Bool, at now: Date) {
        let average = metres.flatMap { $0 >= 50 ? clock.activeSeconds(at: now) / $0 * 1_000 : nil }
        let present = pace.pace ?? average, seconds = clock.raceSeconds(at: now)
        race?.step(isFaster: isFaster, present: present, atRaceSeconds: seconds)
    }

    /// The strip under the road as it is just now. Nil in a run with no race in it.
    public func strip(at now: Date) -> RunStrip? {
        race.map { $0.strip($0.instant(atRaceSeconds: clock.raceSeconds(at: now)), flagMetres: flagMetres(at: now),
                              done: plannedMetres == nil ? reached(at: now) : nil) }
    }

    /// The line under the figures. Nil with no distance.
    public func raceChart(at now: Date) -> [GapPoint]? {
        guard let race, let metres, metres > 0 else { return nil }
        let seconds = clock.raceSeconds(at: now)
        return chartIsPace
            ? GapChart.paces(yours: track, raceSeconds: seconds, average: clock.activeSeconds(at: now) / metres * 1_000)
            : GapChart.points(yours: track, you: metres, raceSeconds: seconds, race: race.race)
    }

    /// With nobody, or with whoever stays just ahead, that line is your own pace.
    public var chartIsPace: Bool { race?.race.ghost.map { $0.kind == .justAhead } ?? true }

    /// Which medals run along from now on.
    public mutating func race(medals: [MedalGhost]) { race?.race(medals: medals) }

    /// Each medal's line in that chart, gold first. None where the chart has no
    /// ghost to measure by, and none for a medal that the ghost itself holds.
    public func medalLines(at now: Date) -> [MedalLine] {
        guard let race, let metres, metres > 0, let main = race.race.ghost, main.kind != .justAhead else { return [] }
        let seconds = clock.raceSeconds(at: now)
        return race.medals.filter { $0.medal != race.medalWithYou }.map {
            MedalLine(medal: $0.medal, points: GapChart.points(of: $0.ghost, yours: track, you: metres, raceSeconds: seconds, race: race.race))
        }
    }
}
