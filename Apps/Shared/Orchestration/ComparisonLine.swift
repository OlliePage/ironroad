import Foundation
import IronroadCore

/// One line on how a workout in the Log stands beside the last one. Better and worse are the same size and in the same
/// place, and only their colour differs.
///
/// Ollie, 29 December 2026: an app that shows only the wins "hides the fact of losing, which is just a true infraction".
public struct ComparisonLine: Equatable, Sendable, Identifiable {
    public enum Tone: Equatable, Sendable { case better, worse, same }

    public struct Part: Equatable, Sendable {
        /// Named apart from every other `words`: these can hold a comma, so they are drawn with `wordsText`.
        public let besideWords: String
        public let tone: Tone
    }

    public let parts: [Part]
    public var id: String { besideWords }
    public var besideWords: String { parts.map(\.besideWords).joined() }

    /// - Parameter now: today, on the workout's own page, which also says the day of the last one.
    public static func lines(_ comparison: WorkoutComparison?, now: Date? = nil, calendar: Calendar = .current) -> [ComparisonLine] {
        guard let comparison else { return [] }
        var lines: [ComparisonLine] = []
        func add(_ besideWords: String, _ tone: Tone) { lines.append(ComparisonLine(parts: [Part(besideWords: besideWords, tone: tone)])) }
        if let gain = comparison.gain {
            let day = now.flatMap { now in comparison.lastEndedAt.map { WorkoutLogCopy.shortDate($0, now: now, calendar) } }
            add(WorkoutLogCopy.xpInLog(gain, day: day), gain > 0 ? .better : gain < 0 ? .worse : .same)
        }
        if comparison.setsShort > 0 {
            let beat = WorkoutLogCopy.setsBeat(comparison.setsBeaten) + ", "
            lines.append(ComparisonLine(parts: [Part(besideWords: beat, tone: comparison.setsBeaten > 0 ? .better : .same),
                                                Part(besideWords: WorkoutLogCopy.setsShort(comparison.setsShort), tone: .worse)]))
        } else if comparison.setsBeaten > 0 {
            add(WorkoutLogCopy.setsBeat(comparison.setsBeaten), .better)
        }
        if let done = comparison.setsDone, let planned = comparison.setsPlanned, done < planned {
            add(WorkoutLogCopy.setsDone(done, of: planned), .worse)
        }
        if let stopped = comparison.stopped { add(RunCopy.stopped(stopped), .worse) }
        return lines
    }
}
