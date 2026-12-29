import Foundation
import IronroadCore
import Logging
import ServiceLifecycle

/// Reads the Hevy of every player who has given their own key: as each comes and
/// goes, their set of readers is started and stopped
/// (`docs/superpowers/plans/2026-12-22-next-features/hevysync.md`).
///
/// Nobody waits for anybody else here. Each set has its own way to Hevy, and the
/// player's own queue and background work (`OthersLifts`), so one that hangs, is
/// throttled or fails holds up its own player and no other. The owner's Hevy is
/// not among them: `ServerComposition` starts that by itself, before the server
/// opens.
actor HevyPlayersService: Service {
    typealias Sleep = @Sendable (Duration) async throws -> Void
    /// Makes one player's set. It is thrown away when it stops.
    typealias MakeWork = @Sendable (HevyConnections.Reader) async throws -> PlayerHevyWork

    /// How often it looks for keys that a command, and not a request, took away.
    static let interval: Duration = .seconds(60)
    /// Between one player's start and the next, so that a server coming up does
    /// not ask Hevy for everybody at once.
    static let spacing: Duration = .seconds(5)

    private struct Running {
        /// Nil while a refused key is being tried again.
        let line: HevyLine?
        let task: Task<Void, Never>
        var isStopping = false
    }

    private let connections: HevyConnections
    private let makeWork: MakeWork
    private let sleep: Sleep
    private let logger: Logger
    private var running: [UserID: Running] = [:]

    init(connections: HevyConnections, makeWork: @escaping MakeWork,
         sleep: @escaping Sleep = { try await Task.sleep(for: $0) }, logger: Logger) {
        self.connections = connections
        self.makeWork = makeWork
        self.sleep = sleep
        self.logger = logger
    }

    /// Never returns or throws before the server stops, because either would
    /// stop it. By then every set has finished what it was scoring.
    func run() async throws {
        let (connections, sleep) = (self.connections, self.sleep)
        do {
            try await cancelWhenGracefulShutdown {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    group.addTask {
                        while true {
                            connections.lookAgain()
                            try await sleep(Self.interval)
                        }
                    }
                    group.addTask {
                        for await _ in connections.changes { await self.look() }
                        throw CancellationError()
                    }
                    for try await _ in group {}
                }
            }
        } catch is CancellationError {
            // The server is stopping.
        }
        for user in running.keys { stop(user) }
        for task in running.values.map(\.task) { await task.value }
    }

    /// Starts and stops whatever has changed since the last look.
    func look() async {
        let due: [HevyConnections.Due]
        do {
            due = try await connections.due()
        } catch {
            guard !(error is CancellationError) else { return }
            logger.error("Could not look up whose Hevy to read; trying again in a minute",
                         metadata: ["errorType": .string(String(reflecting: type(of: error)))])
            return
        }
        var lines: [UserID: HevyLine] = [:]
        for case .read(let reader) in due { lines[reader.user] = reader.line }
        for (user, now) in running where now.line.map({ $0 !== lines[user] }) ?? false { stop(user) }

        var started = 0
        for item in due {
            // One that is still stopping starts when it has stopped, so that no
            // two sets ever hold the same player's workouts.
            switch item {
            case .read(let reader) where running[reader.user] == nil:
                let wait = Self.spacing * started
                started += 1
                start(reader.user, line: reader.line) { [makeWork, sleep] in
                    try await sleep(wait)
                    try await makeWork(reader).run()
                }
            case .tryAgain(let user) where running[user] == nil:
                start(user, line: nil) { [connections] in try await connections.tryAgain(user) }
            case .read, .tryAgain:
                break
            }
        }
    }

    private func start(_ user: UserID, line: HevyLine?, _ work: @escaping @Sendable () async throws -> Void) {
        let task = Task {
            var finished = false
            do {
                try await work()
                finished = true
            } catch is CancellationError {
                // The key went, or the server is stopping.
            } catch {
                // Not the error's own words: this is another part of the server's.
                logger.error("Reading a player's own Hevy stopped; it starts again within a minute", metadata: [
                    "account": .string(user.rawValue), "errorType": .string(String(reflecting: type(of: error)))
                ])
            }
            ended(user, finished: finished)
        }
        running[user] = Running(line: line, task: task)
    }

    private func stop(_ user: UserID) {
        guard let now = running[user], !now.isStopping else { return }
        running[user]?.isStopping = true
        now.task.cancel()
    }

    private func ended(_ user: UserID, finished: Bool) {
        guard let was = running.removeValue(forKey: user) else { return }
        // One that was told to stop, or that found Hevy takes the key again, may
        // have a reader waiting to start.
        if was.isStopping || (was.line == nil && finished) { connections.lookAgain() }
    }
}

/// Everything the server runs for one player who gave their own Hevy key.
struct PlayerHevyWork: Sendable {
    let scoring: HevyScoring
    let user: UserID
    /// The first is the one that connects, before any of the others looks.
    let connect: @Sendable () async throws -> Void
    let services: [any Service]
    let logger: Logger

    /// Runs until it is cancelled or something in it breaks, and then finishes
    /// the workouts it has begun to score.
    func run() async throws {
        do {
            // The set before this one has stopped, so what it left is nobody's.
            // A lift logged here may be on its way through the queue now.
            let recovered = try await scoring.ingest.recoverPendingWorkouts(where: { !LoggedWorkouts.isLoggedHere(workoutID: $0) })
            if !recovered.isEmpty {
                logger.warning("Scheduled a player's interrupted workout ingests", metadata: [
                    "account": .string(user.rawValue), "count": .stringConvertible(recovered.count)
                ])
            }
            try await connect()
            try await withThrowingTaskGroup(of: Void.self) { group in
                for service in services { group.addTask { try await service.run() } }
                // The first to break stops the others with it.
                for try await _ in group {}
            }
        } catch {
            await scoring.runner.drain()
            throw error
        }
        await scoring.runner.drain()
    }
}
