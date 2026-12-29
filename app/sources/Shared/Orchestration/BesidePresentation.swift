import Foundation
import IronroadCore

extension RunNumbers {
    /// A row or a ride on the iPhone, on the wrist of a Watch that helps with it.
    /// The iPhone does the measuring; the heart and its zones are the Watch's own.
    /// Nil with no race in the message.
    public init?(_ state: BesideState, now: Date, beats: Int? = nil, zone: Int? = nil, zoneSeconds: [Double] = []) {
        guard let race = state.race, let metres = state.metres, let kind = state.recording else { return nil }
        let unit = JourneyKit.kit(for: kind.activity).pace
        title = kind.name
        distance = RunCopy.distance(metres, kind.activity)
        distanceHead = RunCopy.distanceHead(kind.activity)
        (isLooking, lookingWords, isReconnecting) = (false, RunCopy.lookingForYou, false)
        clock = WorkoutLogCopy.clock(state.activeSeconds(at: now))
        planned = nil
        isTimed = race.plannedSeconds != nil
        ofTime = race.plannedSeconds.map { RunCopy.of(RunCopy.minutes($0)) }
        (line, paused) = (nil, nil)
        let seconds = race.metresPerSecond.flatMap { $0 > 0 ? 1_000 / $0 : nil }, usual = race.usualSpeed.flatMap { $0 > 0 ? 1_000 / $0 : nil }
        pace = seconds.map(unit.figure) ?? RunCopy.noPace
        self.unit = unit
        paceHead = RunCopy.head(unit)
        paceMark = RunCopy.mark(unit)
        isFast = if let seconds, let usual { unit.isAsQuick(seconds, as: usual) } else { false }
        average = nil
        cadence = race.cadence.map { String(Int($0.rounded())) }
        cadenceHead = RunCopy.rpm
        gap = if let name = race.ghostName, let ghost = race.ghostMetres {
            Gap(words: RaceWords.gap(metres - ghost), name: name, isInFront: (metres - ghost).rounded() >= 0)
        } else { nil }
        xp = nil
        let ahead = race.levels.first { !$0.isReached }.map { RunWorth.Next(level: $0.level, metres: $0.atMetres - metres) }
        let reached = race.levels.last(where: \.isReached).map { (level: $0.level, atMetres: $0.atMetres) }
        next = Self.level(next: ahead, reached: reached, at: metres, planned: race.plannedMetres, kind.activity)
        (skills, levelsUp) = ([], nil)
        self.beats = beats.map { String($0) }
        zones = beats == nil ? [] : Self.zones(zoneSeconds, now: zone)
        splits = []
    }

    /// Slower than whoever you race. With nobody there is nothing to be slow by.
    public var isSlow: Bool { gap != nil && !isFast && pace != nil && pace != RunCopy.noPace }
}

extension RunCopy {
    /// "km", or "m" of a row, beside `distance`.
    static func distanceHead(_ activity: ActivityType) -> String { activity == .rowing ? metresHead : kilometresHead }
}
