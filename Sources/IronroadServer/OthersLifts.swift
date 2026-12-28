import IronroadCore
import Logging

/// Scores the lifts that anybody but the server's own player logs in Ironroad
/// (`sh-train-friends`), each by that player's own weight, bests and totals.
///
/// Every player has one queue, made when it is first needed and kept, because a
/// queue is what stops two workouts of one player being scored at once.
public actor OthersLifts {
    private let servers: UserID
    private let everybody: EveryPlayer
    private let workouts: (any LoggedWorkoutStore)?
    private let runner: any BackgroundRunner
    private let logger: Logger
    private let makeQueue: @Sendable (UserID) -> WebhookIngestService
    private var queues: [UserID: WebhookIngestService] = [:]

    /// `servers` is the player whose Hevy the server reads: theirs go with it.
    init(servers: UserID, everybody: EveryPlayer, workouts: (any LoggedWorkoutStore)?, runner: any BackgroundRunner, logger: Logger,
         makeQueue: @escaping @Sendable (UserID) -> WebhookIngestService) {
        self.servers = servers
        self.everybody = everybody
        self.workouts = workouts
        self.runner = runner
        self.logger = logger
        self.makeQueue = makeQueue
    }

    /// Nil for the server's own player.
    func queue(for user: UserID) -> WebhookIngestService? {
        guard user != servers else { return nil }
        if let queue = queues[user] { return queue }
        let queue = makeQueue(user)
        queues[user] = queue
        return queue
    }

    /// Once, before the server opens: what the one before it was scoring, or had
    /// kept and not begun to score, when it stopped.
    func recover() async throws {
        try await everybody.each("Could not go on with a player's lifts", logger) { user in
            guard let queue = queue(for: user) else { return }
            try await queue.recoverPendingWorkouts(where: { LoggedWorkouts.isLoggedHere(workoutID: $0) })
            guard let unclaimed = try await workouts?.unclaimed(for: user), !unclaimed.isEmpty else { return }
            await runner.run { for workoutID in unclaimed { _ = await queue.submitLogged(workoutID: workoutID) } }
        }
    }

    /// Those that could not be scored, tried again. One waits here, untold, for
    /// a player who has not said what they weigh.
    func retry() async throws -> [String] {
        var tried: [String] = []
        try await everybody.each("Could not try a player's lifts again", logger) { user in
            tried += try await queue(for: user)?.retryLogged() ?? []
        }
        return tried
    }
}
