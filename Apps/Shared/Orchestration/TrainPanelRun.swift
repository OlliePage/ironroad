import Foundation
import IronroadCore

extension TrainPanelState {
    /// The panel of a run at the moment of its reading, in the words of its page.
    ///
    /// The app may be asleep or closed from then on. Going, that shows in two
    /// minutes (`Run.shown`). Paused it need not: the heart, the pace and the
    /// ghost, who runs on, are left out, and only the clocks move.
    static func run(_ reading: RunReading, revision: Int) -> TrainPanelState {
        let body = reading.body, now = reading.now, page = RunNumbers(reading)
        let pausedFor = body.clock.pausedFor(at: now), isGoing = pausedFor == nil
        let ghost = page.gap.map { Run.Ghost(name: $0.name, gap: $0.words, isInFront: $0.isInFront) }
        return TrainPanelState(revision: revision, body: .run(.init(
            distance: page.distance, countsFrom: now.addingTimeInterval(-body.clock.activeSeconds(at: now)),
            pausedAt: pausedFor.map { now.addingTimeInterval(-$0) },
            beats: isGoing ? page.beats : nil,
            // Not known yet, the page has a dash there. The panel leaves it out.
            pace: isGoing && page.pace != RunCopy.noPace ? page.pace : nil,
            ghost: isGoing ? ghost : nil, strip: page.distance == nil ? nil : strip(reading, page, isGoing: isGoing), writtenAt: now,
            activity: [.rowing, .cycling].contains(body.activity) ? body.activity : nil)))
    }

    private static func strip(_ reading: RunReading, _ page: RunNumbers, isGoing: Bool) -> Run.Strip? {
        guard let strip = reading.body.strip(at: reading.now), let xp = page.xp else { return nil }
        // The newest behind you and the nearest ahead: what is sent has a limit.
        let marks = strip.levels.filter(\.isPassed).suffix(6) + strip.levels.filter { !$0.isPassed }.prefix(4)
        // There are no coins here, so a ghost that holds a medal has the mark of any other.
        let medal = reading.body.race?.medalWithYou, ghost = strip.ghost ?? strip.medals.first { $0.medal == medal }?.at
        return .init(xp: xp, next: page.next, progress: short(strip.you), ghost: isGoing ? ghost.map(short) : nil,
                     marks: marks.map { .init(skill: $0.skill, at: short($0.at), isReached: $0.isPassed) }, hasFlag: strip.hasFlag)
    }

    /// Finer than any screen, and short enough to send.
    private static func short(_ place: Double) -> Double { (place * 10_000).rounded() / 10_000 }
}
