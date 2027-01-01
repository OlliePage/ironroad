import Foundation
import IronroadCore

extension LiveRun {
    /// All that a page of this run is drawn from, or its panel on the Lock Screen.
    /// Nil with no run. `before` is the run the finish is set beside.
    func reading(at now: Date, before: RunHistoryItem? = nil) -> RunReading? {
        guard let body = ending ?? body else { return nil }
        // Saved, the run in hand is gone and its preview with it.
        let answer = body.finishPressedAt == nil ? preview : RunPreview.read(body, at: now)
        var worth: RunWorth?
        if case .figures(let figures) = answer {
            worth = RunWorth(total: figures.total, bySkill: figures.bySkill,
                             next: figures.nextLevel.map { .init(level: $0.level, metres: $0.metresAway) })
        }
        var reading = RunReading(body: body, now: now, signal: signal, heart: heart, heartZone: heartZone, worth: worth, before: before,
                                 isTooFast: answer == .checkDistance)
        reading.cadence = cadence
        if ending == nil { reading.heartRace = racingHeart }
        return reading
    }
}
