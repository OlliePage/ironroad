import Foundation

// The race of a row or a ride on the iPhone, for the Watch that helps with it:
// what the iPhone tells, and what the Watch draws until it is told more.

extension BesideState.Race {
    /// Nil for a run and a walk, which have no such page on a Watch that helps,
    /// and until something has said how far it is. Nil in a pause too: nobody
    /// looks at the road then, and there is nothing to tell once a second.
    public init?(_ run: RunBody, at now: Date, strokes: Double? = nil) {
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
                  cadence: run.activity == .cycling ? run.turns?.perMinute(at: now) : strokes,
                  // "Reconnecting", with the last gap, while the machine is out of reach.
                  ghostName: instant.name, ghostMetres: ghost.map { _ in metres - instant.gap }, ghostMetresPerSecond: ghostSpeed,
                  rival: instant.rival, levels: reached + (next.map { [$0] } ?? []), at: metres)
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
    private var rival: Runner?
    private var pedals = TurnCount()
    private var passedAt: Double?, wasPassedAt: Double?
    private var bursts: [Burst] = []
    /// Since when it stands still. A message in a pause has no race in it, so the last one stays.
    private var pausedAt: Double?
    private var heardAt = 0.0

    public init() {}

    /// The newest message, by the Watch's own clock. A row or a ride with no race in it, as an iPad tells it, has its
    /// river or its road with nobody else there. Anything else has none.
    public mutating func take(_ state: BesideState?, at now: Date) {
        guard state != heard else { return }
        let second = now.timeIntervalSinceReferenceDate
        if let state, state.pausedAt != nil, state.workoutID == heard?.workoutID, state.player == heard?.player {
            pausedAt = pausedAt ?? second
            return
        }
        guard let state, let metres = state.metres, state.kind == .row || state.kind == .ride else {
            self = BesideRoad()
            return
        }
        if state.workoutID != heard?.workoutID || state.player != heard?.player { self = BesideRoad() }
        pausedAt = state.pausedAt == nil ? nil : second
        let before = heard, race = state.race
        // Without a race nobody says how fast, so it goes by the last two messages.
        let passed = second - heardAt
        let guessed = before?.metres.map { passed > 0.5 && passed < 10 ? max(0, metres - $0) / passed : 0 } ?? 0
        heardAt = second
        // Where you are when the Watch joins is no distance to catch up.
        if before == nil { you.read(metres: metres, at: second - 1, speed: 0) }
        you.read(metres: metres, at: second, speed: race?.metresPerSecond ?? guessed)
        ghost = race?.ghostMetres.map { Runner(metres: $0, at: second, speed: race?.ghostMetresPerSecond ?? 0, shown: ghost?.drawn(at: second)) }
        rival = race?.rival.map { Runner(metres: $0.metres, at: second, speed: $0.isStanding ? 0 : $0.metresPerSecond, shown: rival?.drawn(at: second)) }
        if let cadence = race?.cadence { pedals.take(cadence, at: now) }
        if let before {
            // It goes back to nothing when another ghost is chosen.
            if state.overtakes != before.overtakes { passedAt = state.overtakes > before.overtakes ? second : nil }
            let fell = state.overtaken ?? 0, had = before.overtaken ?? 0
            if fell != had { wasPassedAt = fell > had ? second : nil }
            let known = before.race?.levels.filter(\.isReached) ?? []
            for mark in race?.levels ?? [] where mark.isReached && !known.contains(where: { $0.skill == mark.skill && $0.level == mark.level }) {
                // Two at once go up one after the other, as on the iPhone.
                bursts.append(Burst(at: max(second, (bursts.last?.at ?? 0) + RaceState.burstSeconds), metres: mark.atMetres))
            }
            bursts.removeAll { second - $0.at > RaceState.burstSeconds }
        }
        heard = state
    }

    /// Nil with no race to draw.
    public func instant(at now: Date) -> RaceInstant? {
        guard let heard, let metres = heard.metres else { return nil }
        let second = min(now.timeIntervalSinceReferenceDate, pausedAt ?? .infinity)
        var instant = RaceInstant(you: you.drawn(at: second))
        instant.rivalBody = heard.rivalBody
        instant.isStanding = pausedAt != nil || !you.isMoving(at: second)
        guard let race = heard.race else { return instant }
        if let ghost, let ghostMetres = race.ghostMetres {
            instant.ghosts = [JourneyGhost(metres: ghost.drawn(at: second), isMain: true, isStanding: pausedAt != nil || ghost.isStanding(at: second))]
            instant.name = race.ghostName
            // As the iPhone tells it, and not as it is drawn.
            instant.gap = metres - ghostMetres
        }
        if let rival, let reading = race.rival {
            instant.rivalName = heard.rivalName
            let age = max(0, second - heardAt)
            let line = race.plannedMetres ?? .infinity
            let at = min(rival.drawn(at: second), line)
            instant.rival = RowRivalInstant(metres: at, gap: reading.gap, metresPerSecond: reading.metresPerSecond,
                                            joinedFor: reading.joinedFor + age, passedFor: reading.passedFor.map { $0 + age },
                                            fellFor: reading.fellFor.map { $0 + age },
                                            isStanding: pausedAt != nil || at >= line || rival.isStanding(at: second))
        }
        instant.stones = race.levels.map { .init(skill: $0.skill, level: $0.level, atMetres: $0.isReached ? $0.atMetres : max($0.atMetres, instant.you)) }
        instant.bursts = bursts.filter { (0..<RaceState.burstSeconds).contains(second - $0.at) }.map { .init(atMetres: $0.metres, seconds: second - $0.at) }
        instant.inFrontFor = passedAt.map { max(0, second - $0) }
        instant.behindFor = wasPassedAt.map { max(0, second - $0) }
        return instant
    }

    /// The level whose fireworks are up, and for how long they have been.
    public func levelUp(at now: Date) -> (mark: BesideState.Race.Mark, seconds: Double)? {
        guard pausedAt == nil, let burst = instant(at: now)?.bursts.first,
              let mark = heard?.race?.levels.first(where: { $0.isReached && $0.atMetres == burst.atMetres }) else { return nil }
        return (mark, burst.seconds)
    }

    /// How much of what was planned is done, 0 to 1. Nil with no end that was set.
    public func share(at now: Date) -> Double? {
        guard let heard, let race = heard.race else { return nil }
        if let seconds = race.plannedSeconds, seconds > 0 {
            let until = min(now.timeIntervalSinceReferenceDate, pausedAt ?? .infinity)
            return min(1, heard.activeSeconds(at: Date(timeIntervalSinceReferenceDate: until)) / seconds)
        }
        guard let metres = race.plannedMetres, metres > 0, let you = instant(at: now)?.you else { return nil }
        return min(1, max(0, you / metres))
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
