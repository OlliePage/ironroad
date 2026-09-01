import Foundation
import HevyKit

/// The half of ingest that happens after the 200.
///
/// Hevy expects an HTTP 200 within five seconds and resends otherwise, so the
/// receiver acknowledges first and does the real work behind this protocol.
/// Everything slow lives here: fetching the workout, fetching exercise
/// templates, attributing muscle groups, scoring, and writing XP.
///
/// It is a protocol because what happens at the end of that chain is still
/// undecided. Where XP is written — CloudKit or a server-side database — is an
/// open question, and so is how an unrecognised Hevy set type should score.
/// Both sit behind this seam rather than being guessed at here.
public protocol WorkoutProcessor: Sendable {
    /// Throwing is how a workout gets marked failed and re-claimable, so throw
    /// on anything that a later retry could plausibly fix.
    func process(workoutID: String) async throws
}

/// Fetches the completed workout from Hevy and hands it on.
///
/// The webhook payload carries only a workout ID, so this fetch is unavoidable
/// and is also the first place a bad API key shows up. `HevyClient` already
/// distinguishes an expired key from a transient 503 and retries only the
/// latter, so letting its error propagate is what makes the failure loud
/// rather than silent.
///
/// Scoring is deliberately not done here. It is passed to `sink` so the
/// fetch-and-fail-loudly path can be finished, deployed and observed while the
/// XP-writing decisions are still open.
public struct HevyWorkoutProcessor: WorkoutProcessor {
    private let client: HevyClient
    private let sink: @Sendable (HevyWorkout) async throws -> Void

    public init(
        client: HevyClient,
        sink: @escaping @Sendable (HevyWorkout) async throws -> Void
    ) {
        self.client = client
        self.sink = sink
    }

    public func process(workoutID: String) async throws {
        let workout = try await client.workout(id: workoutID)
        try await sink(workout)
    }
}
