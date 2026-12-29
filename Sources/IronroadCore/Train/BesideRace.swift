import Foundation

// The race of a row or a ride on the iPhone, for the Watch that helps with it:
// what the iPhone tells, and what the Watch draws until it is told more.

extension BesideState.Race {
    /// Nil for a run and a walk, which have no such page on a Watch that helps,
    /// and until something has said how far it is. Nil in a pause too: nobody
    /// looks at the road then, and there is nothing to tell once a second.
    public init?(_ run: RunBody, at now: Date) {
        guard run.activity == .rowing || run.activity == .cycling, !run.clock.isPaused, let metres = run.metres,
              let race = run.race, race.isMeasured else { return nil }
        let seconds = run.clock.raceSeconds(at: now), active = run.clock.activeSeconds(at: now)
        let instant = race.instant(atRaceSeconds: seconds), ghost = race.race.ghost
        let speed = run.pace.pace.map { 1_000 / $0 }
        // As long to settle as on the iPhone's own page.
        let own = metres >= 50 && active >= 15 ? metres / active : nil
        let usual = ghost.flatMap { $0.kind == .justAhead ? nil : 1_000 / $0.secondsPerKilometre } ?? own

        var ghostSpeed: Double?
        if race.isCutOff || ghost?.kind == .justAhead {
            ghostSpeed = speed
        } else if !race.race.isStanding(atRaceSeconds: seconds), let here = race.race.metres(atRaceSeconds: seconds, you: metres),
                  let there = race.race.metres(atRaceSeconds: seconds + 1, you: metres) {
            ghostSpeed = max(0, there - here)
        }

        let next = race.stones.ahead.first.map { Mark(skill: $0.skill, level: $0.level, atMetres: $0.atMetres, isReached: false) }
        let reached = race.stones.passed.suffix(BesideState.mostLevels - 1).map { Mark(skill: $0.skill, level: $0.level, atMetres: $0.atMetres, isReached: true) }
        self.init(plannedMetres: run.flagMetres(at: now), plannedSeconds: run.plannedSeconds, metresPerSecond: speed, usualSpeed: usual,
                  cadence: run.activity == .cycling ? run.turns?.perMinute(at: now) : nil,
                  // "Reconnecting", with the last gap, while the machine is out of reach.
                  ghostName: instant.name, ghostMetres: ghost.map { _ in metres - instant.gap }, ghostMetresPerSecond: ghostSpeed,
                  levels: reached + (next.map { [$0] } ?? []), at: metres)
    }
}

extension BesideState {
    /// What it is, for its units and its figure on the road. A lift has none of either.
    public var activity: ActivityType? { recording?.activity }
}

/// The road on the wrist between one message and the next. Everybody runs on at
/// the pace they were going, for three seconds and no longer, and waits there
/// until the iPhone says more. It is for the picture alone and is kept nowhere.
public struct BesideRoad: Equatable, Sendable {
    /// Whoever you race. Unlike you they may be put down further back, when another is chosen.
    private struct Runner: Equatable, Sendable {
        let metres: Double, at: Double, speed: Double
        /// How far the drawing was from the message when it came.
        let error: Double

        init(metres: Double, at: Double, speed: Double, shown: Double?) {
            (self.metres, self.at, self.speed) = (metres, at, max(0, speed))
            let error = shown.map { $0 - metres } ?? 0
            self.error = abs(error) > RoadGlide.farBehind ? 0 : error
        }

        func drawn(at second: Double) -> Double {
            let since = max(0, second - at)
            return metres + speed * min(since, RoadGlide.runsOn) + error * (1 - min(since, 1))
        }
        func isStanding(at second: Double) -> Bool { speed < 0.5 || second - at >= RoadGlide.runsOn }
    }

    private struct Burst: Equatable, Sendable { let at: Double, metres: Double }

    private var heard: BesideState?
    private var you = RoadGlide()
    private var ghost: Runner?
    private var pedals = TurnCount()
    private var passedAt: Double?, wasPassedAt: Double?
    private var bursts: [Burst] = []

    public init() {}

    /// The newest message, by the Watch's own clock. One with no race in it leaves no road.
    public mutating func take(_ state: BesideState?, at now: Date) {
        guard state != heard else { return }
        guard let state, let race = state.race, let metres = state.metres else {
            self = BesideRoad()
            return
        }
        if state.workoutID != heard?.workoutID { self = BesideRoad() }
        let second = now.timeIntervalSinceReferenceDate, before = heard
        // Where you are when the Watch joins is no distance to catch up.
        if before == nil { you.read(metres: metres, at: second - 1, speed: 0) }
        you.read(metres: metres, at: second, speed: race.metresPerSecond ?? 0)
        ghost = race.ghostMetres.map { Runner(metres: $0, at: second, speed: race.ghostMetresPerSecond ?? 0, shown: ghost?.drawn(at: second)) }
        if let cadence = race.cadence { pedals.take(cadence, at: now) }
        if let before {
            // It goes back to nothing when another ghost is chosen.
            if state.overtakes != before.overtakes { passedAt = state.overtakes > before.overtakes ? second : nil }
            let fell = state.overtaken ?? 0, had = before.overtaken ?? 0
            if fell != had { wasPassedAt = fell > had ? second : nil }
            let known = before.race?.levels.filter(\.isReached) ?? []
            for mark in race.levels where mark.isReached && !known.contains(where: { $0.skill == mark.skill && $0.level == mark.level }) {
                // Two at once go up one after the other, as on the iPhone.
                bursts.append(Burst(at: max(second, (bursts.last?.at ?? 0) + RaceState.burstSeconds), metres: mark.atMetres))
            }
            bursts.removeAll { second - $0.at > RaceState.burstSeconds }
        }
        heard = state
    }

    /// Nil with no race to draw.
    public func instant(at now: Date) -> RaceInstant? {
        guard let heard, let race = heard.race, let metres = heard.metres else { return nil }
        let second = now.timeIntervalSinceReferenceDate
        var instant = RaceInstant(you: you.drawn(at: second))
        instant.isStanding = !you.isMoving(at: second)
        if let ghost, let ghostMetres = race.ghostMetres {
            instant.ghosts = [JourneyGhost(metres: ghost.drawn(at: second), isMain: true, isStanding: ghost.isStanding(at: second))]
            instant.name = race.ghostName
            // As the iPhone tells it, and not as it is drawn.
            instant.gap = metres - ghostMetres
        }
        instant.stones = race.levels.map { .init(skill: $0.skill, level: $0.level, atMetres: $0.isReached ? $0.atMetres : max($0.atMetres, instant.you)) }
        instant.bursts = bursts.filter { (0..<RaceState.burstSeconds).contains(second - $0.at) }.map { .init(atMetres: $0.metres, seconds: second - $0.at) }
        instant.inFrontFor = passedAt.map { max(0, second - $0) }
        instant.behindFor = wasPassedAt.map { max(0, second - $0) }
        return instant
    }

    /// How often the pedals have gone round, where the bike says. Else they go by the metres.
    public func turns(at now: Date) -> Double? { heard?.race?.cadence == nil ? nil : pedals.count(at: now) }

    /// The line at the foot, from the same metres as the picture.
    public func strip(at now: Date) -> RunStrip? {
        guard let race = heard?.race, let activity = heard?.activity, let instant = instant(at: now) else { return nil }
        let every = JourneyKit.kit(for: activity).splitMetres
        let passed = race.levels.filter(\.isReached).map { LevelPassed(skill: $0.skill, level: $0.level, atMetres: $0.atMetres) }
        let ahead = race.levels.filter { !$0.isReached }.map { LevelAhead(skill: $0.skill, level: $0.level, atMetres: $0.atMetres) }
        // With no end that was set it goes on by a stretch at a time, or as far as the next level.
        let end = max(((instant.you / every).rounded(.down) + 1) * every, ahead.first?.atMetres ?? 0)
        return RunStrip(you: instant.you, ghosts: instant.ghosts, plannedMetres: race.plannedMetres,
                        stones: LevelStones(passed: passed, ahead: ahead, end: end), every: every)
    }
}
