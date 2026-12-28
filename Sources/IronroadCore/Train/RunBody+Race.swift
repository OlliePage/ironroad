import Foundation

/// The race of a run, by the run's own clock and distance. Whoever moves the
/// run on calls these beside `reach`, `clock.pause` and `clock.resume`.
extension RunBody {
    /// After every reading, and once a second where nothing measures it.
    @discardableResult
    public mutating func reachRace(at now: Date, ahead: [LevelAhead] = [], reached: [(skill: Skill, level: Int)] = []) -> [LevelPassed] {
        race?.read(metres: metres, raceSeconds: clock.raceSeconds(at: now), activeSeconds: clock.activeSeconds(at: now),
                   speed: pace.pace.map { 1_000 / $0 } ?? JourneyKit.kit(for: activity).usualSpeed, ahead: ahead, reached: reached) ?? []
    }

    public mutating func pauseRace(at now: Date) { race?.pause(atRaceSeconds: clock.raceSeconds(at: now)) }
    public mutating func resumeRace(at now: Date) { race?.resume(atRaceSeconds: clock.raceSeconds(at: now)) }
    public mutating func race(_ ghost: Ghost, at now: Date) { race?.choose(ghost, atRaceSeconds: clock.raceSeconds(at: now)) }

    /// "Slower" and "Faster". From a ghost with no pace of its own they start from yours.
    public mutating func stepRace(isFaster: Bool, at now: Date) {
        let average = metres.flatMap { $0 >= 50 ? clock.activeSeconds(at: now) / $0 * 1_000 : nil }
        race?.step(isFaster: isFaster, present: pace.pace ?? average, atRaceSeconds: clock.raceSeconds(at: now))
    }

    /// The line under the figures. Nil with no distance.
    public func raceChart(at now: Date) -> [GapPoint]? {
        guard let race, let metres, metres > 0 else { return nil }
        let seconds = clock.raceSeconds(at: now)
        return race.race.ghost.map { $0.kind != .justAhead } ?? false
            ? GapChart.points(yours: track, you: metres, raceSeconds: seconds, race: race.race)
            : GapChart.paces(yours: track, raceSeconds: seconds, average: clock.activeSeconds(at: now) / metres * 1_000)
    }
}
