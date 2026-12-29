import IronroadCore
import Logging

/// Scores the workouts of anybody but the server's own player, each by that
/// player's own weight, bests and totals: the lifts they log in Ironroad
/// (`sh-train-friends`), and what their own Hevy has (`pl-hevy-per-user`).
///
/// Every player has one queue for both, made when it is first needed and kept,
/// because a queue is what stops two workouts of one player being scored at once.
/// What `HevyPlayersService` starts and stops for a player only fills it.
public actor OthersLifts {
    private let servers: UserID
    private let everybody: EveryPlayer
    private let workouts: (any LoggedWorkoutStore)?
    private let runner: any BackgroundRunner
    private let logger: Logger
    private let makeQueue: @Sendable (UserID) -> HevyScoring
    private var queues: [UserID: HevyScoring] = [:]

    /// `servers` is the player whose Hevy the server reads with its own key:
    /// theirs go with it.
    init(servers: UserID, everybody: EveryPlayer, workouts: (any LoggedWorkoutStore)?, runner: any BackgroundRunner, logger: Logger,
         makeQueue: @escaping @Sendable (UserID) -> HevyScoring) {
        self.servers = servers
        self.everybody = everybody
        self.workouts = workouts
        self.runner = runner
        self.logger = logger
        self.makeQueue = makeQueue
    }

    /// Nil for the server's own player.
    func queue(for user: UserID) -> HevyScoring? {
        guard user != servers else { return nil }
        if let queue = queues[user] { return queue }
        let queue = makeQueue(user)
        queues[user] = queue
        return queue
    }

    /// Once, before the server opens: the lifts logged here that the one before it
    /// was scoring, or had kept and not begun to score, when it stopped. Hevy's
    /// wait for whatever reads that player's Hevy.
    func recover() async throws {
        try await everybody.each("Could not go on with a player's lifts", logger) { user in
            guard let queue = queue(for: user) else { return }
            let recovered = try await queue.ingest.recoverPendingWorkouts(where: { LoggedWorkouts.isLoggedHere(workoutID: $0) })
            // A server that stops waits for its own runner, and so for these.
            if !recovered.isEmpty { await runner.run { await queue.runner.drain() } }
            guard let unclaimed = try await workouts?.unclaimed(for: user), !unclaimed.isEmpty else { return }
            await runner.run { for workoutID in unclaimed { _ = await queue.ingest.submitLogged(workoutID: workoutID) } }
        }
    }

    /// This player has just said what they weigh. What they logged here before
    /// that is paid now, and not at the next round. The weight is kept, so a
    /// fault here only leaves the lifts to that round.
    func weightGiven(by user: UserID) async {
        do { _ = try await queue(for: user)?.ingest.retryLogged() } catch {
            logger.error("Could not pay what waited for a player's weight", metadata: ["error": .string(String(describing: error))])
        }
    }

    /// The lifts logged here that could not be scored, tried again. One waits
    /// here, untold, for a player who has not said what they weigh.
    func retry() async throws -> [String] {
        var tried: [String] = []
        try await everybody.each("Could not try a player's lifts again", logger) { user in
            tried += try await queue(for: user)?.ingest.retryLogged() ?? []
        }
        return tried
    }
}
