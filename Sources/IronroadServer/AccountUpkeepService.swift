import Foundation
import Logging
import ServiceLifecycle

/// Ends the sign-ins that have run out and forgets old requests to join, when
/// the server starts and then once a day at the hours `SkillDecayService` keeps
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 3).
///
/// A key that has run out is refused without this. It is for the phones nobody
/// opens again.
///
/// It also finishes erasing the accounts whose players asked for that
/// (section 8), which a restart may have cut short.
public struct AccountUpkeepService: Service {
    typealias Upkeep = @Sendable (_ now: Date) async throws -> AccountUpkeep

    private let upkeep: Upkeep
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private let logger: Logger

    public init(
        store: any SignInStore, deletions: (any AccountDeletionStore)? = nil,
        now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        self.init(upkeep: Self.upkeep(of: store, deletions: deletions), now: now, sleep: { try await Task.sleep(for: $0) }, logger: logger)
    }

    static func upkeep(of store: any SignInStore, deletions: (any AccountDeletionStore)?) -> Upkeep {
        { date in
            var done = try await store.upkeep(at: date)
            // Last, because it throws if any of them is left, and then the whole
            // pass is made again in an hour.
            done.accountsErased = try await deletions?.eraseRequested(at: date) ?? 0
            return done
        }
    }

    /// Lets a test say what time it is.
    init(
        upkeep: @escaping Upkeep, now: @escaping @Sendable () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void, logger: Logger
    ) {
        self.upkeep = upkeep
        self.now = now
        self.sleep = sleep
        self.logger = logger
    }

    public func run() async throws {
        let policy = SkillDecayPolicy.default
        do {
            try await cancelWhenGracefulShutdown {
                var lastDay: Int?
                while true {
                    try Task.checkCancellation()
                    let instant = now()
                    if SkillDecayService.shouldEvaluate(
                        at: instant, lastEvaluatedEpochDay: lastDay, evaluationHourUTC: policy.evaluationHourUTC
                    ) {
                        do {
                            let done = try await upkeep(instant)
                            lastDay = SkillDecayService.epochDay(instant)
                            if done != AccountUpkeep(signInsEnded: 0, requestsForgotten: 0) {
                                logger.info("Tidied up accounts", metadata: [
                                    "signInsEnded": .stringConvertible(done.signInsEnded),
                                    "requestsForgotten": .stringConvertible(done.requestsForgotten),
                                    "accountsErased": .stringConvertible(done.accountsErased)
                                ])
                            }
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            // The day is not marked as done, so the next hour
                            // tries again.
                            logger.error("Could not tidy up accounts", metadata: [
                                "error": .string(String(describing: error))
                            ])
                        }
                    }
                    try await sleep(policy.scanInterval)
                }
            }
        } catch is CancellationError {
            // The server is shutting down.
        }
    }
}
