import Foundation

/// Runs the post-acknowledgement half of ingest.
///
/// `run` returns once the work has been *started*; whether it also waits for
/// the work to finish is the implementation's choice. That distinction is the
/// whole point of the protocol: production must return immediately to stay
/// inside Hevy's five-second window, while tests want the work finished before
/// they assert, without sleeping and hoping.
public protocol BackgroundRunner: Sendable {
    func run(_ operation: @escaping @Sendable () async -> Void) async
}

/// Production: start the work and return without waiting for it.
///
/// Tasks are tracked so `drain()` can wait for in-flight work during a
/// graceful shutdown. Without that, a deploy lands mid-ingest, the process
/// exits, and the session is never scored — and because the receiver already
/// answered 200, Hevy will not send it again.
///
/// A hard crash leaves the durable ledger row in flight. On the next boot,
/// `WebhookIngestService.recoverPendingWorkouts()` reclaims and schedules it;
/// draining here remains useful because graceful deploys need no replay.
public actor DetachedBackgroundRunner: BackgroundRunner {
    private var inFlight: [UUID: Task<Void, Never>] = [:]
    private var idleWaiters: [UUID: CheckedContinuation<Void, Error>] = [:]
    private var timedDrainWaiters: [UUID: CheckedContinuation<Bool, Never>] = [:]

    public init() {}

    public func run(_ operation: @escaping @Sendable () async -> Void) {
        let id = UUID()
        // Detached, not `Task {}`. A plain `Task` started inside an actor
        // inherits that actor's isolation, which would run every ingest on the
        // runner's executor and serialise them against each other.
        inFlight[id] = Task.detached {
            await operation()
            await self.finish(id)
        }
    }

    private func finish(_ id: UUID) {
        inFlight[id] = nil
        guard inFlight.isEmpty else { return }

        let idle = idleWaiters.values
        idleWaiters.removeAll(keepingCapacity: false)
        for waiter in idle { waiter.resume() }

        let drains = timedDrainWaiters.values
        timedDrainWaiters.removeAll(keepingCapacity: false)
        for waiter in drains { waiter.resume(returning: true) }
    }

    /// Wait for everything currently in flight.
    ///
    /// Re-reads the dictionary each time round rather than iterating a
    /// snapshot, because a task completing removes itself and draining one can
    /// leave others still running.
    public func drain() async {
        while let task = inFlight.values.first {
            await task.value
        }
    }

    /// Waits for the current work to become idle, but remains responsive to
    /// cancellation. Long-running services use this while healthy; on
    /// shutdown they switch to the explicitly bounded `drain(timeout:)`.
    public func waitUntilIdle() async throws {
        guard !inFlight.isEmpty else { return }
        let waiterID = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    idleWaiters[waiterID] = continuation
                }
            }
        } onCancel: {
            Task { await self.cancelIdleWaiter(waiterID) }
        }
    }

    /// Gives already-started operations a grace window without inheriting the
    /// caller's cancelled task state. Returning `false` leaves the caller free
    /// to cancel the tracked tasks and finish process shutdown.
    public func drain(
        timeout: Duration,
        sleep: @escaping @Sendable (Duration) async -> Void = { duration in
            try? await Task.sleep(for: duration)
        }
    ) async -> Bool {
        precondition(timeout > .zero)
        guard !inFlight.isEmpty else { return true }
        let waiterID = UUID()
        return await withCheckedContinuation { continuation in
            timedDrainWaiters[waiterID] = continuation
            Task.detached {
                await sleep(timeout)
                await self.expireTimedDrain(waiterID)
            }
        }
    }

    public func cancelAll() {
        for task in inFlight.values { task.cancel() }
    }

    private func cancelIdleWaiter(_ id: UUID) {
        idleWaiters.removeValue(forKey: id)?.resume(
            throwing: CancellationError()
        )
    }

    private func expireTimedDrain(_ id: UUID) {
        timedDrainWaiters.removeValue(forKey: id)?.resume(returning: false)
    }

    public var inFlightCount: Int { inFlight.count }
}

/// Tests: run the work inline and return only when it is done.
///
/// This makes ingest fully deterministic under test — no sleeps, no polling,
/// no flakiness on a loaded machine.
public struct ImmediateBackgroundRunner: BackgroundRunner {
    public init() {}

    public func run(_ operation: @escaping @Sendable () async -> Void) async {
        await operation()
    }
}
