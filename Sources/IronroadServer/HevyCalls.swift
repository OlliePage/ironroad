import Foundation
import HevyKit
import IronroadCore

/// Everything the server asks one Hevy account for. The entrypoint makes these,
/// because this library has no HTTP client.
public struct HevyCalls: Sendable {
    public typealias FetchWorkoutEvents = @Sendable (Date, Int, Int) async throws -> HevyPage<HevyWorkoutEvent>
    public typealias FetchExerciseTemplates = @Sendable () async throws -> [HevyExerciseTemplate]

    /// The one small read that tries a key, while its player waits.
    public let newestWorkout: @Sendable () async throws -> HevyWorkout?
    public let workout: WorkoutImportService.FetchWorkout
    public let workouts: WorkoutImportService.FetchPage
    public let workoutEvents: FetchWorkoutEvents
    public let exerciseTemplates: FetchExerciseTemplates
    public let routineLibrary: XPForecastService.FetchLibrary

    public init(newestWorkout: @escaping @Sendable () async throws -> HevyWorkout?,
                workout: @escaping WorkoutImportService.FetchWorkout, workouts: @escaping WorkoutImportService.FetchPage,
                workoutEvents: @escaping FetchWorkoutEvents, exerciseTemplates: @escaping FetchExerciseTemplates,
                routineLibrary: @escaping XPForecastService.FetchLibrary) {
        self.newestWorkout = newestWorkout
        self.workout = workout
        self.workouts = workouts
        self.workoutEvents = workoutEvents
        self.exerciseTemplates = exerciseTemplates
        self.routineLibrary = routineLibrary
    }

    public init(client: HevyClient) {
        self.init(
            newestWorkout: { try await client.workouts(page: 1, pageSize: 1, isAwaited: true).items.first },
            workout: { try await client.workout(id: $0) },
            workouts: { try await client.workouts(page: $0, pageSize: $1) },
            workoutEvents: { try await client.workoutEvents(since: $0, page: $1, pageSize: $2) },
            exerciseTemplates: { try await client.allExerciseTemplates() },
            routineLibrary: { try await client.routineLibrary(fetchedAt: $0) })
    }

    /// The same calls, each allowed or turned away by `line`.
    func on(_ line: HevyLine) -> HevyCalls {
        HevyCalls(
            newestWorkout: { try await line.call { try await newestWorkout() } },
            workout: { id in try await line.call { try await workout(id) } },
            workouts: { page, size in try await line.call { try await workouts(page, size) } },
            workoutEvents: { since, page, size in try await line.call { try await workoutEvents(since, page, size) } },
            exerciseTemplates: { try await line.call { try await exerciseTemplates() } },
            routineLibrary: { date in try await line.call { try await routineLibrary(date) } })
    }
}

/// One player's way to Hevy with one key, which everything that reads for them
/// shares. It stops them all together: when the key is taken back or refused,
/// and for as long as Hevy asks to be left alone.
///
/// A key that is no longer the player's ends a call as cancelled work, which
/// every reader already leaves without writing anything more.
final class HevyLine: Sendable {
    /// For a "too many requests" that does not say how long.
    static let usualWait: TimeInterval = 60
    /// Hevy's word is taken up to a day, which is when a refused key is tried again.
    static let longestWait: TimeInterval = 24 * 60 * 60

    private struct State {
        var isClosed = false
        var wasRefused = false
        var quietUntil: Date?
    }

    private let lock = NSLock()
    // Only ever touched while holding `lock`.
    nonisolated(unsafe) private var state = State()
    private let isTheirs: @Sendable () async throws -> Bool
    private let refused: @Sendable () async -> Void
    private let now: @Sendable () -> Date

    /// - Parameter isTheirs: Whether the player still has this key. It is asked
    ///   before and after each call, so that a key taken back, or an account
    ///   closed or erased by a command, ends what is under way too.
    init(isTheirs: @escaping @Sendable () async throws -> Bool, refused: @escaping @Sendable () async -> Void,
         now: @escaping @Sendable () -> Date) {
        (self.isTheirs, self.refused, self.now) = (isTheirs, refused, now)
    }

    var isClosed: Bool { change { $0.isClosed } }
    var wasRefused: Bool { change { $0.wasRefused } }

    func close() { change { $0.isClosed = true } }

    func call<Answer: Sendable>(_ ask: @Sendable () async throws -> Answer) async throws -> Answer {
        try await check()
        let (wasRefused, quietUntil) = change { ($0.wasRefused, $0.quietUntil) }
        guard !wasRefused else { throw HevyError.unauthorised(status: 401) }
        if let quietUntil, now() < quietUntil {
            throw HevyError.rateLimited(retryAfter: quietUntil.timeIntervalSince(now()))
        }
        do {
            let answer = try await ask()
            try await check()
            return answer
        } catch let error as HevyError {
            switch error {
            case .unauthorised:
                change { $0.wasRefused = true }
                await refused()
            case .rateLimited(let wait):
                let until = now().addingTimeInterval(min(max(wait ?? Self.usualWait, 1), Self.longestWait))
                change { $0.quietUntil = until }
            case .serverError, .badRequest, .decodingFailed, .transport, .workoutNotFound:
                break
            }
            throw error
        }
    }

    private func check() async throws {
        guard !isClosed else { throw CancellationError() }
        guard try await isTheirs() else {
            close()
            throw CancellationError()
        }
    }

    private func change<Value>(_ work: (inout State) -> Value) -> Value { lock.withLock { work(&state) } }
}
