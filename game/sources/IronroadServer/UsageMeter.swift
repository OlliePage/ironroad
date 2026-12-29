import Foundation
import IronroadCore
import Logging
import ServiceLifecycle

/// What one account has made the server do.
public struct AccountUsage: Sendable, Equatable {
    public var cpuSeconds: Double
    public var requests: Int
    /// Work the server did for the account by itself, such as scoring a
    /// workout or checking its Hevy.
    public var jobs: Int
    /// Reply bodies only. Fly charges for data that leaves, not data that arrives.
    public var sentBytes: Int

    public init(cpuSeconds: Double = 0, requests: Int = 0, jobs: Int = 0, sentBytes: Int = 0) {
        self.cpuSeconds = cpuSeconds
        self.requests = requests
        self.jobs = jobs
        self.sentBytes = sentBytes
    }

    mutating func add(_ other: AccountUsage) {
        cpuSeconds += other.cpuSeconds
        requests += other.requests
        jobs += other.jobs
        sentBytes += other.sentBytes
    }
}

/// What the server has done since the last count was taken.
public struct UsageCount: Sendable, Equatable {
    public var accounts: [UserID: AccountUsage] = [:]
    /// Processor time spent while nothing was being done for anyone: starting
    /// up, health checks, looking for notifications to send.
    public var serverCPUSeconds: Double = 0
    public var runningSeconds: Double = 0

    public init(accounts: [UserID: AccountUsage] = [:], serverCPUSeconds: Double = 0, runningSeconds: Double = 0) {
        self.accounts = accounts
        self.serverCPUSeconds = serverCPUSeconds
        self.runningSeconds = runningSeconds
    }

    mutating func add(_ other: UsageCount) {
        for (user, usage) in other.accounts { accounts[user, default: AccountUsage()].add(usage) }
        serverCPUSeconds += other.serverCPUSeconds
        runningSeconds += other.runningSeconds
    }
}

public protocol UsageStore: Sendable {
    /// Adds a count to the totals of the day `date` falls in, in UTC as Fly's
    /// bills are. A count for an account that no longer exists is dropped.
    func add(_ count: UsageCount, at date: Date) async throws
}

/// Shares the server's processor time out between the accounts it works for.
///
/// Swift moves a piece of work between threads, so its own processor time
/// cannot be read. The whole process's can. It is read each time work for an
/// account starts or ends, and what was used since the last reading is split
/// equally between the accounts being worked for at the time. So the shares and
/// the server's own time always add up to what the process really used. The
/// split is a little unfair when two accounts overlap and one of them is only
/// waiting, for Hevy or for the database.
public final class UsageMeter: Sendable {
    private struct State {
        /// How many pieces of work each account has open.
        var working: [UserID: Int] = [:]
        var count = UsageCount()
        var cpu: Double
        var clock: Double
    }

    private let lock = NSLock()
    // Only ever touched while holding `lock`.
    nonisolated(unsafe) private var state: State
    private let cpuSeconds: @Sendable () -> Double
    private let clockSeconds: @Sendable () -> Double

    public convenience init() {
        self.init(cpuSeconds: { Self.read(CLOCK_PROCESS_CPUTIME_ID) }, clockSeconds: { Self.read(CLOCK_MONOTONIC) })
    }

    /// Lets a test say how much has been used.
    init(cpuSeconds: @escaping @Sendable () -> Double, clockSeconds: @escaping @Sendable () -> Double) {
        self.cpuSeconds = cpuSeconds
        self.clockSeconds = clockSeconds
        state = State(cpu: cpuSeconds(), clock: clockSeconds())
    }

    private static func read(_ clock: clockid_t) -> Double {
        var time = timespec()
        guard clock_gettime(clock, &time) == 0 else { return 0 }
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000
    }

    /// Does a piece of the server's own work for an account.
    public func job<Value>(
        for user: UserID, isolation: isolated (any Actor)? = #isolation, _ work: () async throws -> Value
    ) async rethrows -> Value {
        change { state in
            state.count.accounts[user, default: AccountUsage()].jobs += 1
            state.working[user, default: 0] += 1
        }
        defer { stop(user) }
        return try await work()
    }

    /// Stops counting a job while it rests on purpose, as a long import does
    /// between pages.
    func rest<Value>(
        for user: UserID, isolation: isolated (any Actor)? = #isolation, _ sleep: () async throws -> Value
    ) async rethrows -> Value {
        let wasWorking = change { state in
            guard let open = state.working[user] else { return false }
            state.working[user] = open > 1 ? open - 1 : nil
            return true
        }
        defer { if wasWorking { change { $0.working[user, default: 0] += 1 } } }
        return try await sleep()
    }

    /// Answers an account's request. `sentBytes` reads the size of the answer.
    func request<Value>(
        from user: UserID, sentBytes: (Value) -> Int, _ answer: () async -> Value
    ) async -> Value {
        change { state in
            state.count.accounts[user, default: AccountUsage()].requests += 1
            state.working[user, default: 0] += 1
        }
        defer { stop(user) }
        let value = await answer()
        let bytes = sentBytes(value)
        change { $0.count.accounts[user, default: AccountUsage()].sentBytes += bytes }
        return value
    }

    /// Takes everything counted so far, and starts again from nothing.
    func take() -> UsageCount {
        change { state in
            defer { state.count = UsageCount() }
            return state.count
        }
    }

    /// Returns a count that could not be saved, for the next attempt.
    func putBack(_ count: UsageCount) {
        change { $0.count.add(count) }
    }

    private func stop(_ user: UserID) {
        change { state in
            let left = state.working[user, default: 0] - 1
            state.working[user] = left > 0 ? left : nil
        }
    }

    /// Settles what has been used under the accounts at work until now, and
    /// then makes the change.
    private func change<Value>(_ body: (inout State) -> Value) -> Value {
        lock.withLock {
            let cpu = cpuSeconds(), clock = clockSeconds()
            let used = max(0, cpu - state.cpu)
            state.count.runningSeconds += max(0, clock - state.clock)
            (state.cpu, state.clock) = (cpu, clock)
            if state.working.isEmpty {
                state.count.serverCPUSeconds += used
            } else {
                for user in state.working.keys {
                    state.count.accounts[user, default: AccountUsage()].cpuSeconds += used / Double(state.working.count)
                }
            }
            return body(&state)
        }
    }
}

extension Optional where Wrapped == UsageMeter {
    /// The work alone when nothing is being measured.
    func job<Value>(
        for user: UserID, isolation: isolated (any Actor)? = #isolation, _ work: () async throws -> Value
    ) async rethrows -> Value {
        guard let self else { return try await work() }
        return try await self.job(for: user, isolation: isolation, work)
    }

    func rest<Value>(
        for user: UserID, isolation: isolated (any Actor)? = #isolation, _ sleep: () async throws -> Value
    ) async rethrows -> Value {
        guard let self else { return try await sleep() }
        return try await self.rest(for: user, isolation: isolation, sleep)
    }
}

/// Scores workouts as before, and counts the work as `user`'s.
struct MeteredWorkoutProcessor: WorkoutProcessor {
    let processor: any WorkoutProcessor
    let meter: UsageMeter?
    let user: UserID

    func process(workoutID: String) async throws {
        try await meter.job(for: user) { try await processor.process(workoutID: workoutID) }
    }
}

/// Saves the count every five minutes, and once more when the server stops. A
/// server that is killed loses at most the last five minutes.
struct UsageRecordingService: Service {
    static let interval: Duration = .seconds(300)

    let meter: UsageMeter
    let store: any UsageStore
    var now: @Sendable () -> Date = Date.init
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    let logger: Logger

    func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    try await sleep(Self.interval)
                    await save()
                }
            }
        } catch is CancellationError {
            // The server is stopping. The last save has a task of its own
            // because this one is cancelled, and the database would refuse it.
            await Task.detached { await save() }.value
        }
    }

    /// Never throws: measuring must not stop the server.
    func save() async {
        let count = meter.take()
        do {
            try await store.add(count, at: now())
        } catch {
            meter.putBack(count)
            logger.error("Could not save what each account has used", metadata: [
                "error": .string(String(describing: error))
            ])
        }
    }
}
