import Foundation
import IronroadCore
import Logging
import ServiceLifecycle

/// No advance notice: the idempotent start decision is recorded only while live.
public struct BonusWeekendService: Service {
    let store: any BonusWeekendStore
    let user: UserID
    let now: @Sendable () -> Date
    let meter: UsageMeter?
    let logger: Logger
    public init(
        store: any BonusWeekendStore, user: UserID, now: @escaping @Sendable () -> Date = Date.init,
        meter: UsageMeter? = nil, logger: Logger
    ) {
        self.store = store; self.user = user; self.now = now; self.meter = meter; self.logger = logger
    }
    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    try Task.checkCancellation()
                    do { try await meter.job(for: user) { try await store.recordStart(at: now(), for: user) } }
                    catch is CancellationError { throw CancellationError() }
                    catch { logger.error("Could not record bonus weekend start", metadata: ["error": .string(String(describing: error))]) }
                    try await Task.sleep(for: .seconds(60))
                }
            }
        } catch is CancellationError { return }
    }
}
