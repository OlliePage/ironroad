import Foundation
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
        /// The ledger could not be reached, so idempotency cannot be
        /// guaranteed. Deliberately not acknowledged.
        case ledgerUnavailable(reason: String)

        /// Whether Hevy should consider this delivery finished.
        ///
        /// `unparseable` acknowledges on purpose. Hevy would otherwise resend
        /// a shape this server has already proved it cannot read, forever, and
        /// the archived body is the recovery route instead. `ledgerUnavailable`
        /// does not acknowledge, because there a retry is exactly what should
        /// happen.
        public var isAcknowledged: Bool {
            switch self {
            case .accepted, .duplicate, .unparseable: true
            case .rejected, .ledgerUnavailable: false
            }
        }
    }

    private let authenticator: WebhookAuthenticator
    private let ledger: any IngestLedger
    private let processor: any WorkoutProcessor
    private let archive: any RawBodyArchive
    private let runner: any BackgroundRunner
    private let logger: Logger
    private let now: @Sendable () -> Date

    public init(
        authenticator: WebhookAuthenticator,
        ledger: any IngestLedger,
        processor: any WorkoutProcessor,
        archive: any RawBodyArchive,
        runner: any BackgroundRunner,
        logger: Logger = Logger(label: "fitness-xp.ingest"),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.authenticator = authenticator
        self.ledger = ledger
        self.processor = processor
        self.archive = archive
        self.runner = runner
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
            await archive.archive(
                ArchivedBody(
                    receivedAt: now(),
                    reason: reason,
                    body: body,
                    headers: InMemoryRawBodyArchive.safeHeaders(from: headers)
                )
            )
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

        let claimed: Bool
        do {
            claimed = try await ledger.claim(workoutID: payload.workoutID)
        } catch {
            logger.error("Ingest ledger unavailable — asking Hevy to retry", metadata: [
                "workoutID": .string(payload.workoutID),
                "error": .string(String(describing: error))
            ])
            return .ledgerUnavailable(reason: String(describing: error))
        }

        guard claimed else {
            logger.info("Duplicate webhook delivery ignored", metadata: [
                "workoutID": .string(payload.workoutID)
            ])
            return .duplicate(workoutID: payload.workoutID)
        }

        let workoutID = payload.workoutID
        await runner.run {
            await process(workoutID: workoutID)
        }

        return .accepted(workoutID: workoutID)
    }

    private func process(workoutID: String) async {
        do {
            try await processor.process(workoutID: workoutID)
            do {
                try await ledger.markCompleted(workoutID: workoutID)
                logger.info("Workout ingested", metadata: ["workoutID": .string(workoutID)])
            } catch {
                // The work is done and the XP is written, but the ledger does
                // not know it. Loud, because the record and the reality have
                // diverged and only the ledger prevents a second award.
                logger.critical("XP written but ledger not updated", metadata: [
                    "workoutID": .string(workoutID),
                    "error": .string(String(describing: error))
                ])
            }
        } catch {
            let description = String(describing: error)
            logger.error("Workout ingest failed", metadata: [
                "workoutID": .string(workoutID),
                "error": .string(description)
            ])
            do {
                try await ledger.markFailed(workoutID: workoutID, error: description)
            } catch {
                // Worse than the original failure: the workout stays claimed,
                // so nothing will retry it until the claim goes stale.
                logger.critical("Could not record ingest failure", metadata: [
                    "workoutID": .string(workoutID),
                    "error": .string(String(describing: error))
                ])
            }
        }
    }
}
