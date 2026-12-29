import Foundation
import IronroadCore

public enum ActivityTrackSaving: Sendable, Equatable {
    case recorded
    /// The very same bytes again.
    case duplicate
    /// Another track is kept for that run, and stands.
    case conflict
    case noSuchRun
    /// More than 5 per cent from the distance the run was recorded with.
    case distanceDisagrees
}

/// Gold, silver and bronze for the three fastest at each distance. Read from
/// what has been recorded, by the one rule (`Medals`), and never stored.
public protocol MedalReading: Sendable {
    /// By entry in the Log, the best first. An entry with none is not there.
    func medals(among entryIDs: [String], for user: UserID) async throws -> [String: [MedalHolder]]
    /// What an activity has won, by the ID its receipt has.
    func win(ofActivity id: String, _ activity: ActivityType, for user: UserID) async throws -> MedalWin?
}

/// How far a run had gone at every ten seconds, beside the run itself. Nothing
/// here pays or changes any XP.
public protocol ActivityTrackStore: MedalReading {
    /// `submission` has passed `validate()`. It is kept under the ID the run is
    /// recorded by, which is another one when Apple Health's own copy came first.
    func save(_ submission: ActivityTrackSubmission, body: Data, receivedAt: Date, for user: UserID) async throws -> ActivityTrackSaving
    /// Who won runs that are kept already. One that is known to have been won stands, and one that is not there is passed over.
    func keep(_ races: [RaceWinnersSubmission.Race], for user: UserID) async throws
    func track(recordID: String, for user: UserID) async throws -> ActivityTrackPayload?
    /// By entry in the Log, those that ended before the target set for them. One with no target is not there.
    func stoppedShort(among entryIDs: [String], for user: UserID) async throws -> [String: StoppedShort]
    /// Nil when `before` names nothing of this player's.
    func history(kind: ActivityType, limit: Int, before: String?, for user: UserID) async throws -> RunHistoryPayload?
}
