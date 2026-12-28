import Foundation
import Logging
import ServiceLifecycle

/// Ends the sign-ins that have run out, and forgets old requests to join and old
/// invitations to be friends, when the server starts and then once a day at the
/// hours `SkillDecayService` keeps
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 3).
///
/// A key that has run out is refused without this. It is for the phones nobody
/// opens again.
public struct AccountUpkeepService: Service {
    typealias Upkeep = @Sendable (_ now: Date) async throws -> AccountUpkeep

    private let upkeep: Upkeep
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private let logger: Logger

    public init(store: any SignInStore, now: @escaping @Sendable () -> Date, logger: Logger) {
        self.init(upkeep: { try await store.upkeep(at: $0) }, now: now, sleep: { try await Task.sleep(for: $0) }, logger: logger)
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
                                    "invitationsForgotten": .stringConvertible(done.invitationsForgotten)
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
