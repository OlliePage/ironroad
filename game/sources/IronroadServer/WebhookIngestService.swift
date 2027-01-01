import Foundation
import IronroadCore
import Logging

/// The webhook receiver, independent of HTTP.
///
/// The order of operations here is the design, and each step is placed where
/// it is for a reason that append-only XP makes non-negotiable:
///
/// 1. **Authenticate first.** Before parsing, before the ledger. The endpoint
///    is public and the payload is a bare workout ID, so anything that can
///    POST to it could otherwise make the server fetch and score arbitrary
///    workouts — permanently, since there is no recompute to undo it with.
/// 2. **Parse, and archive whatever will not parse.** A body that cannot be
///    understood is a session about to be lost for good.
/// 3. **Claim before acknowledging.** Hevy resends when it does not get a 200
///    within five seconds, so a retry can arrive while the first delivery is
///    still being worked. Claiming after the 200 would leave a window in which
///    both deliveries pass and XP is awarded twice.
/// 4. **Acknowledge, then work.** Everything slow happens after the response.
public struct WebhookIngestService: Sendable {

    public enum Outcome: Sendable, Equatable {
        /// Claimed, and processing has started.
        case accepted(workoutID: String)
        /// Already completed, or in flight. Nothing more to do.
        case duplicate(workoutID: String)
        /// Bad or missing authorization header.
        case rejected(WebhookAuthenticator.Result)
        /// Parsed as neither JSON nor any known shape. Body archived.
        case unparseable(reason: String)
        /// The body was unparseable and could not be archived. Deliberately
        /// not acknowledged: without the archive there is no recovery route.
        case archiveUnavailable(reason: String)
        /// The ledger could not be reached, so idempotency cannot be
        /// guaranteed. Deliberately not acknowledged.
        case ledgerUnavailable(reason: String)

        /// Whether Hevy should consider this delivery finished.
        ///
        /// `unparseable` acknowledges on purpose. Hevy would otherwise resend
        /// a shape this server has already proved it cannot read, forever, and
        /// the archived body is the recovery route instead. Storage failures
        /// do not acknowledge, because there a retry is exactly what should
        /// happen.
        public var isAcknowledged: Bool {
            switch self {
            case .accepted, .duplicate, .unparseable: true
            case .rejected, .archiveUnavailable, .ledgerUnavailable: false
            }
        }
    }

    private let authenticator: WebhookAuthenticator
    private let ledger: any IngestLedger
    private let unclaimedLifts: @Sendable () async throws -> [String]
    private let processor: any WorkoutProcessor
    private let archive: any RawBodyArchive
    private let runner: any BackgroundRunner
    /// The dev server, if one is configured. Off by default: production
    /// runs with `NoDevServer` unless the pair of environment values is
    /// present.
    private let dev: any DevForwarding
    private let logger: Logger
    private let now: @Sendable () -> Date

    public init(
        authenticator: WebhookAuthenticator,
        ledger: any IngestLedger,
        processor: any WorkoutProcessor,
        archive: any RawBodyArchive,
        runner: any BackgroundRunner,
        unclaimedLifts: @escaping @Sendable () async throws -> [String] = { [] },
        dev: any DevForwarding = NoDevServer(),
        logger: Logger = Logger(label: "ironroad.ingest"),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.authenticator = authenticator
        self.ledger = ledger
        self.unclaimedLifts = unclaimedLifts
        self.processor = processor
        self.archive = archive
        self.runner = runner
        self.dev = dev
        self.logger = logger
        self.now = now
    }

    public func receive(
        authorizationHeader: String?,
        body: Data,
        headers: [(name: String, value: String)] = []
    ) async -> Outcome {

        let verification = authenticator.verify(header: authorizationHeader)
        guard verification == .authenticated else {
            // Not archived. A body that failed authentication is unattributed
            // and attacker-controlled, and writing it to disk would turn the
            // archive into somewhere anyone can put bytes.
            logger.warning("Rejected webhook delivery", metadata: [
                "reason": .string(verification == .missing ? "no authorization header" : "header mismatch")
            ])
            return .rejected(verification)
        }

        let payload: WebhookPayload
        do {
            payload = try WebhookPayload.decode(from: body)
        } catch {
            let reason = (error as? WebhookPayloadError)?.description ?? String(describing: error)
            do {
                try await archive.archive(
                    ArchivedBody(
                        receivedAt: now(),
                        reason: reason,
                        body: body,
                        headers: InMemoryRawBodyArchive.safeHeaders(from: headers)
                    )
                )
            } catch {
                let archiveError = String(describing: error)
                logger.critical("Unparseable webhook body could not be archived", metadata: [
                    "reason": .string(reason),
                    "error": .string(archiveError)
                ])
                return .archiveUnavailable(reason: archiveError)
            }
            logger.error("Unparseable webhook body — archived for replay", metadata: [
                "reason": .string(reason)
            ])
            return .unparseable(reason: reason)
        }

        // The confirmed shape is `{"workoutId": "..."}`. Anything else means
        // Hevy has changed the payload and the decoder is running on a
        // fallback — worth knowing before the fallbacks stop covering it too.
        if payload.matchedShape != .topLevelWorkoutID {
            logger.warning("Webhook matched a fallback payload shape", metadata: [
                "shape": .string(payload.matchedShape.rawValue),
                "workoutID": .string(payload.workoutID)
            ])
        }

        return await submit(workoutID: payload.workoutID, isRecovery: false)
    }

    /// Source discovery shares the webhook's durable claim and processor.
    /// It may repair the narrow crash window after an award was committed
    /// but before its ingest marker was completed.
    public func submitDiscoveredWorkout(workoutID: String) async -> Outcome {
        await submit(workoutID: workoutID, isRecovery: true)
    }

    /// A lift logged in Ironroad, which goes through the claim and the processor
    /// that Hevy's go through. The player is watching, so this waits for it to be
    /// scored. One that could not be is left to `FailedWorkoutRetryService`.
    public func submitLogged(workoutID: String) async -> LoggedWorkoutReceipt.State {
        do {
            let waited = try await ledger.status(workoutID: workoutID)?.waitsForWeight ?? false
            // A repeat finds the row claimed, and is told how far the first got.
            if try await ledger.claim(workoutID: workoutID, staleAfter: .greatestFiniteMagnitude) {
                await process(workoutID: workoutID, isRecovery: true, waited: waited)
            }
            if case .completed = try await ledger.status(workoutID: workoutID) { return .scored }
        } catch {
            // The next retry can find a stored lift even if the claim never landed.
            logger.error("Ingest ledger unavailable for a logged workout", metadata: [
                "workoutID": .string(workoutID),
                "error": .string(String(describing: error))
            ])
        }
        return .pending
    }

    /// Whether a workout is left unscored for want of its player's weight alone.
    func waitsForWeight(workoutID: String) async -> Bool {
        (try? await ledger.status(workoutID: workoutID))?.waitsForWeight ?? false
    }

    /// Tries again the lifts logged in Ironroad that could not be scored, one
    /// after another. One that is being scored now is left alone. One that still
    /// waits for its player's weight is tried too, and not told of.
    func retryLogged() async throws -> [String] {
        let left = try await ledger.recoverableWorkoutIDs().filter { LoggedWorkouts.isLoggedHere(workoutID: $0) }
        let waiting = try await stillWaiting(among: left)
        var tried: [String] = []
        for workoutID in left {
            let state = await submitLogged(workoutID: workoutID)
            if state == .scored || !waiting.contains(workoutID) { tried.append(workoutID) }
        }
        tried += try await retryUnclaimedLifts()
        return tried
    }

    /// The same for what came from Hevy, in a queue whose logged lifts are
    /// `retryLogged`'s. Not waited for.
    func retryFromHevy() async throws -> [String] {
        let left = try await ledger.recoverableWorkoutIDs().filter { !LoggedWorkouts.isLoggedHere(workoutID: $0) }
        let waiting = try await stillWaiting(among: left)
        var claimed: [String] = []
        for workoutID in left where try await ledger.claim(workoutID: workoutID, staleAfter: .greatestFiniteMagnitude) {
            claimed.append(workoutID)
        }
        await scheduleRecovery(claimed, waiting: waiting, logMessage: "Retrying failed workout ingest")
        return claimed.filter { !waiting.contains($0) }
    }

    /// Those that nothing is wrong with but a weight not given yet.
    private func stillWaiting(among workoutIDs: [String]) async throws -> Set<String> {
        var waiting: Set<String> = []
        for workoutID in workoutIDs where try await ledger.status(workoutID: workoutID)?.waitsForWeight == true {
            waiting.insert(workoutID)
        }
        return waiting
    }

    private func submit(workoutID: String, isRecovery: Bool) async -> Outcome {
        let claimed: Bool
        do {
            // A slow live fetch is still owned. Only boot recovery, after the
            // old process is gone, can force an in-flight claim with zero.
            claimed = try await ledger.claim(
                workoutID: workoutID, staleAfter: .greatestFiniteMagnitude
            )
        } catch {
            logger.error("Ingest ledger unavailable — asking Hevy to retry", metadata: [
                "workoutID": .string(workoutID),
                "error": .string(String(describing: error))
            ])
            return .ledgerUnavailable(reason: String(describing: error))
        }

        guard claimed else {
            logger.info("Duplicate workout delivery ignored", metadata: [
                "workoutID": .string(workoutID)
            ])
            return .duplicate(workoutID: workoutID)
        }

        await runner.run {
            await process(workoutID: workoutID, isRecovery: isRecovery)
        }

        return .accepted(workoutID: workoutID)
    }

    /// Resume acknowledged work left behind by an earlier process.
    ///
    /// Call this once during boot, before accepting HTTP traffic. Enumeration
    /// is followed by a zero-window claim so each row crosses the same atomic
    /// ownership boundary as a webhook delivery. Claim every row before
    /// scheduling any work: if SQLite becomes unavailable part-way through,
    /// the process can fail boot without having launched a partial batch.
    ///
    /// `isMine` leaves the rest to whatever else fills the same queue.
    @discardableResult
    public func recoverPendingWorkouts(where isMine: @Sendable (String) -> Bool = { _ in true }) async throws -> [String] {
        let candidates = try await ledger.recoverableWorkoutIDs().filter(isMine)
        let waiting = try await stillWaiting(among: candidates)
        var claimed: [String] = []
        claimed.reserveCapacity(candidates.count)

        for workoutID in candidates {
            if try await ledger.claim(workoutID: workoutID, staleAfter: 0) {
                claimed.append(workoutID)
            }
        }

        await scheduleRecovery(
            claimed, waiting: waiting,
            logMessage: "Recovering interrupted workout ingest"
        )

        return claimed
    }

    /// Retry work which failed after its webhook had already been answered.
    ///
    /// This deliberately excludes every in-flight row, however old it is. A
    /// running process cannot distinguish abandoned work from a slow Hevy
    /// request safely; forced in-flight recovery remains a startup-only act,
    /// when the previous owner is known to be gone.
    @discardableResult
    public func retryFailedWorkouts() async throws -> [String] {
        let waiting = try await stillWaiting(among: ledger.recoverableWorkoutIDs())
        let claimed = try await ledger.claimFailedWorkoutIDs()

        await scheduleRecovery(
            claimed, waiting: waiting,
            logMessage: "Retrying failed workout ingest"
        )
        let recovered = try await retryUnclaimedLifts()
        return claimed.filter { !waiting.contains($0) } + recovered
    }

    /// A saved lift can outlive a failed first claim without a ledger row to retry.
    /// Another device may have submitted it since this read. Use the ordinary claim
    /// so an existing score or a live scorer always wins.
    private func retryUnclaimedLifts() async throws -> [String] {
        var scored: [String] = []
        for id in try await unclaimedLifts() where LoggedWorkouts.isLoggedHere(workoutID: id) {
            if await submitLogged(workoutID: id) == .scored { scored.append(id) }
        }
        return scored
    }

    private func scheduleRecovery(
        _ workoutIDs: [String], waiting: Set<String>,
        logMessage: String
    ) async {
        guard !workoutIDs.isEmpty else { return }

        // One ordered job avoids launching an unbounded detached-task herd
        // after an outage and preserves the ledger's oldest-first ordering.
        await runner.run {
            for workoutID in workoutIDs {
                let waited = waiting.contains(workoutID)
                if !waited {
                    logger.warning("\(logMessage)", metadata: [
                        "workoutID": .string(workoutID)
                    ])
                }
                await process(workoutID: workoutID, isRecovery: true, waited: waited)
            }
        }
    }

    /// `waited` says that it was already known to wait for its player's weight,
    /// so that the wait is told of once and not at every try.
    private func process(workoutID: String, isRecovery: Bool = false, waited: Bool = false) async {
        do {
            try await processor.process(workoutID: workoutID)
            await complete(workoutID: workoutID)
        } catch let duplicate as DuplicateXPAppend
            where isRecovery
                && duplicate.workoutID == workoutID
                && duplicate.kind == .earned {
            // The atomic score commit landed before the old process could
            // mark its ledger row completed. The duplicate award is proof the
            // append-only side already succeeded, so repair only this exact
            // earned-workout marker instead of leaving it in a retry loop.
            logger.warning("Recovered workout was already scored; repairing ingest ledger", metadata: [
                "workoutID": .string(workoutID)
            ])
            await complete(workoutID: workoutID)
        } catch WorkoutScoring.Error.bodyMassRequired {
            if !waited {
                logger.info("Workout waits for its player's weight", metadata: ["workoutID": .string(workoutID)])
            }
            await markFailed(workoutID: workoutID, IngestStatus.needsWeight)
        } catch {
            let description = String(describing: error)
            logger.error("Workout ingest failed", metadata: [
                "workoutID": .string(workoutID),
                "error": .string(description)
            ])
            await markFailed(workoutID: workoutID, description)
        }
    }

    private func markFailed(workoutID: String, _ reason: String) async {
        do {
            try await ledger.markFailed(workoutID: workoutID, error: reason)
        } catch {
            // Worse than the original failure: the workout stays claimed,
            // so nothing will retry it until the claim goes stale.
            logger.critical("Could not record ingest failure", metadata: [
                "workoutID": .string(workoutID),
                "error": .string(String(describing: error))
            ])
        }
    }

    /// Fire-and-forget by construction: scheduled, never awaited to
    /// completion here, and `forward` cannot throw. A failure inside the
    /// dev server is its own problem and is logged there.
    private func forwardToDev(workoutID: String) async {
        await runner.run { [dev] in
            await dev.forward(workoutID: workoutID)
        }
    }

    private func complete(workoutID: String) async {
        do {
            try await ledger.markCompleted(workoutID: workoutID)
            logger.info("Workout ingested", metadata: ["workoutID": .string(workoutID)])
            // The workout is scored and the ledger says so. Only now, and on
            // the background runner rather than inline, is a copy offered to
            // the dev server -- so a slow or dead one cannot delay this
            // path, and cannot reach the failure branch below.
            // It asks Hevy for what it is told of, and Hevy never has ours.
            if !LoggedWorkouts.isLoggedHere(workoutID: workoutID) {
                await forwardToDev(workoutID: workoutID)
            }
        } catch {
            // The work is done and the XP is written, but the ledger does not
            // know it. Startup recovery will retry the work; the append-only
            // store's duplicate marker then lets it repair this row safely.
            logger.critical("XP written but ledger not updated", metadata: [
                "workoutID": .string(workoutID),
                "error": .string(String(describing: error))
            ])
        }
    }
}
