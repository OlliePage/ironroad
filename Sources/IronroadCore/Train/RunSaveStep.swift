import Foundation

/// How far a finished run has come on its way to Health and the server. Each
/// step is on the disk before the next begins, so a run that was interrupted
/// goes on from there and nothing is done twice.
public enum RunSaveStep: Codable, Sendable, Equatable {
    case running
    /// Finish was pressed, and Save was not.
    case finished
    case saving
    case healthAnswered(WorkoutRecorderSave)
    /// The exact bytes that are sent, every time.
    case submissionWritten(Data)
    /// The server has it under this record.
    case accepted(recordID: String)
    case trackSent
    case done
}

/// How the last of a paid run has been turned away: its track, and then its
/// place in the diary, each with its own. A refused key says nothing of either,
/// so what it holds up is kept with no end.
public struct TurnedAway: Codable, Sendable, Equatable {
    /// A server that was away on this many days, and for this long after the
    /// run, will not take it. A phone that lay in a drawer has not asked yet.
    private static let mostDays = 10, longest: TimeInterval = 30 * 86_400

    private var daysAway = 0
    private var awayAt: Date?
    private var refusedAt: Date?
    /// The sign-in that was refused (`SkillsAPIClient.signInMark`).
    private var refusedMark: String?

    public init() {}

    public mutating func serverWasAway(at now: Date, calendar: Calendar = .current) {
        if awayAt.map({ calendar.isDate($0, inSameDayAs: now) }) != true { daysAway += 1 }
        awayAt = now
    }

    public mutating func keyWasRefused(_ mark: String, at now: Date) { (refusedAt, refusedMark) = (now, mark) }

    /// A refused key is tried again once a day, and another one at once.
    public func mayAsk(with mark: String, at now: Date, calendar: Calendar = .current) -> Bool {
        guard let refusedAt, refusedMark == mark else { return true }
        return !calendar.isDate(refusedAt, inSameDayAs: now)
    }

    public func isLetGo(ranAt end: Date, now: Date) -> Bool { daysAway >= Self.mostDays && now.timeIntervalSince(end) >= Self.longest }
}
