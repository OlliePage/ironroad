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
/// That closes the shutdown window, not the crash window. A hard crash still
/// loses in-flight work, and the ledger's stale-claim recovery cannot help,
/// because nothing will re-deliver the webhook. Closing it properly needs a
/// durable queue, which is bound up with the canonical-store decision.
public actor DetachedBackgroundRunner: BackgroundRunner {
    private var inFlight: [UUID: Task<Void, Never>] = [:]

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
