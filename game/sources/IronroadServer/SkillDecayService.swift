import Foundation
import IronroadCore
import Logging
import ServiceLifecycle

/// Every tunable the nightly decay evaluation uses.
public struct SkillDecayPolicy: Sendable, Equatable {
    /// How often the service wakes to check whether the UTC day has turned
    /// over. Independent of `evaluationHourUTC`: this is the polling
    /// cadence, that is the gate on when a new day's first check may act.
    public let scanInterval: Duration
    /// The UTC hour a new day's evaluation may run at or after. Keeps the
    /// nightly sweep off the exact UTC midnight boundary, matching the
    /// spec's "evaluated nightly" without pinning it to a moment a real
    /// deploy's other midnight jobs might also want.
    public let evaluationHourUTC: Int

    public init(
        scanInterval: Duration = .seconds(60 * 60),
        evaluationHourUTC: Int = 3
    ) {
        precondition(scanInterval > .zero, "Skill decay scan interval must be positive.")
        precondition(
            (0...23).contains(evaluationHourUTC),
            "Skill decay evaluation hour must be a valid UTC hour."
        )
        self.scanInterval = scanInterval
        self.evaluationHourUTC = evaluationHourUTC
    }

    public static let `default` = SkillDecayPolicy()
}

/// Evaluates Atrophy once a day, in `RecoveryEnergyXPTimeoutService`'s own
/// style: injected `now`/`sleep`, one evaluation immediately at process
/// start, later ones on the configured cadence.
///
/// Unlike the Energy timeout sweep — deliberately not user-scoped, because
/// it must drain every account's expired outcomes — decay is scoped to one
/// account, because `SkillDecayStore.evaluate` itself is: this deployment
/// resolves its single owner once, at composition time, and this service
/// evaluates only that account on every tick.
public struct SkillDecayService: Service {
    public typealias Evaluate = @Sendable (_ now: Date, _ player: UserID) async throws -> SkillDecayBatch
    typealias EvaluateDigest = @Sendable (Date, UserID) async throws -> Void
    typealias KeepXPLogs = @Sendable (XPCheckOccasion, Date, UserID) async -> Void
    typealias Clock = @Sendable () -> Date
    typealias Sleep = @Sendable (Duration) async throws -> Void

    private let interval: Duration
    private let evaluationHourUTC: Int
    private let players: EveryPlayer
    private let evaluate: Evaluate
    private let evaluateDigest: EvaluateDigest?
    private let keepXPLogs: KeepXPLogs?
    private let now: Clock
    private let sleep: Sleep
    private let logger: Logger

    public init(
        store: any SkillDecayStore,
        digest: (any DecayDigestStore)? = nil,
        xpLogs: (any XPLogStore)? = nil,
        players: EveryPlayer,
        policy: SkillDecayPolicy = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        logger: Logger = Logger(label: "ironroad.skill-decay")
    ) {
        // Written out by itself: inside the call below the compiler cannot work out its type.
        let keepXPLogs: KeepXPLogs?
        if let xpLogs {
            keepXPLogs = { await xpLogs.keepAndCompare($0, at: $1, for: $2, logger: logger) }
        } else {
            keepXPLogs = nil
        }
        self.init(
            interval: policy.scanInterval,
            evaluationHourUTC: policy.evaluationHourUTC,
            players: players,
            evaluate: { try await store.evaluate(at: $0, for: $1) },
            evaluateDigest: { _ = try await digest?.evaluate(at: $0, for: $1) },
            keepXPLogs: keepXPLogs,
            now: now,
            sleep: { try await Task.sleep(for: $0) },
            logger: logger
        )
    }

    /// Injectable seams make timing deterministic in unit tests without
    /// sleeping or depending on wall-clock time.
    init(
        interval: Duration,
        evaluationHourUTC: Int,
        players: EveryPlayer = EveryPlayer(.owner),
        evaluate: @escaping Evaluate,
        evaluateDigest: EvaluateDigest? = nil,
        keepXPLogs: KeepXPLogs? = nil,
        now: @escaping Clock,
        sleep: @escaping Sleep,
        logger: Logger = Logger(label: "ironroad.skill-decay")
    ) {
        precondition(interval > .zero)
        precondition((0...23).contains(evaluationHourUTC))
        self.interval = interval
        self.evaluationHourUTC = evaluationHourUTC
        self.players = players
        self.evaluate = evaluate
        self.evaluateDigest = evaluateDigest
        self.keepXPLogs = keepXPLogs
        self.now = now
        self.sleep = sleep
        self.logger = logger
    }

    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                // Each player's own, so that one whose decay keeps failing
                // neither stops nor repeats anybody else's.
                var lastEvaluatedEpochDay: [UserID: Int] = [:]
                var isFirstPass = true
                while true {
                    try Task.checkCancellation()
                    let instant = now()
                    // A transient database failure must not terminate the HTTP
                    // server, and must not advance `lastEvaluatedEpochDay` —
                    // leaving it unset for today means the very next tick tries
                    // again, rather than waiting a full day.
                    try await players.each("Could not evaluate skill decay", logger) { player in
                        if Self.shouldEvaluate(
                            at: instant,
                            lastEvaluatedEpochDay: lastEvaluatedEpochDay[player],
                            evaluationHourUTC: evaluationHourUTC
                        ) {
                            let isStart = lastEvaluatedEpochDay[player] == nil
                            let batch = try await evaluate(instant, player)
                            lastEvaluatedEpochDay[player] = Self.epochDay(instant)
                            if batch.appendedRowCount > 0 || batch.totalXPRemoved > 0 {
                                logger.info("Evaluated skill decay", metadata: [
                                    "appendedRows": .stringConvertible(batch.appendedRowCount),
                                    "xpRemoved": .stringConvertible(batch.totalXPRemoved)
                                ])
                            }
                            // The books have their fading up to this very second,
                            // so the two logs can be compared in full.
                            await keepXPLogs?(isStart ? .start : .day, instant, player)
                        }

                        // Checked every tick once today's decay has evaluated,
                        // not once a day (`nt-decay-warning-ux`, answer g: the
                        // tile's arrow and the push should read as the same
                        // warning, not one appearing up to a day ahead of the
                        // other). The tile's forecast is live — a client can see
                        // the arrow the instant the 48-hour crossing is true —
                        // while this loop only reached that instant once a day
                        // before. `evaluateDigest` (`SQLiteDecayDigestStore
                        // .evaluate`) already owns both the invariants this must
                        // not break: `.tooSoon` enforces the at-most-weekly
                        // floor, and an empty forecast returns `.silent`, so
                        // asking every `interval` (an hour, by default) rather
                        // than once a day only tightens how soon a genuinely due
                        // digest is caught — it can never issue an extra one.
                        // Retried independently of the day's already-successful
                        // decay, exactly as before: a failed attempt leaves
                        // nothing to reset, since there is no longer a
                        // "done for today" flag to have set.
                        let day = Self.epochDay(instant)
                        if lastEvaluatedEpochDay[player] == day {
                            do {
                                try await evaluateDigest?(instant, player)
                            } catch is CancellationError {
                                throw CancellationError()
                            } catch {
                                logger.error("Could not evaluate decay digest", metadata: [
                                    "error": .string(String(describing: error))
                                ])
                            }
                        }
                    }
                    if isFirstPass, keepXPLogs != nil {
                        // `tools/scripts/snapshot_rehearsal.py` waits for these words.
                        logger.info("Compared the XP logs")
                    }
                    isFirstPass = false
                    try await sleep(interval)
                }
            }
        } catch is CancellationError {
            // Normal task cancellation and graceful shutdown end the service.
        }
    }

    /// A new UTC day, at or after the configured hour, evaluates once. The
    /// very first tick of a fresh process (`lastEvaluatedEpochDay == nil`)
    /// always evaluates immediately, matching the Energy timeout service's
    /// "the first sweep runs immediately at process start" — a restart is
    /// itself the QA affordance for catching up after time has passed
    /// underneath a stopped server.
    static func shouldEvaluate(
        at instant: Date,
        lastEvaluatedEpochDay: Int?,
        evaluationHourUTC: Int
    ) -> Bool {
        guard let lastEvaluatedEpochDay else { return true }
        let day = epochDay(instant)
        guard day != lastEvaluatedEpochDay else { return false }
        return utcHour(of: instant) >= evaluationHourUTC
    }

    static func epochDay(_ date: Date) -> Int {
        Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    private static func utcHour(of date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .init(secondsFromGMT: 0)!
        return calendar.component(.hour, from: date)
    }
}
