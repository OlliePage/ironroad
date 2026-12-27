import Foundation
import IronroadCore
import Logging
import ServiceLifecycle

/// No advance notice: the idempotent start decision is recorded only while live.
public struct BonusWeekendService: Service {
    let store: any BonusWeekendStore
    let players: EveryPlayer
    let now: @Sendable () -> Date
    let logger: Logger
    public init(
        store: any BonusWeekendStore, players: EveryPlayer,
        now: @escaping @Sendable () -> Date = Date.init, logger: Logger
    ) {
        self.store = store; self.players = players; self.now = now; self.logger = logger
    }
    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    try Task.checkCancellation()
                    try await players.each("Could not record bonus weekend start", logger) { player in
                        try await store.recordStart(at: now(), for: player)
                    }
                    try await Task.sleep(for: .seconds(60))
                }
            }
        } catch is CancellationError { return }
    }
}
