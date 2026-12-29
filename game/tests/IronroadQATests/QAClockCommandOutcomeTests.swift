import Foundation
import Testing

@testable import IronroadQA

/// Pins the status→message mapping Task 20 review moved out of the
/// (untested) `ironroad-qa` executable and into this library, specifically
/// because it is pure data-in/text-out logic — no process, no socket, no
/// HTTP client — and two real defects in it (Importants 2 and 3) reached a
/// live server undetected precisely because nothing exercised it in
/// isolation before.
@Suite("QA clock command outcome")
struct QAClockCommandOutcomeTests {

    /// 2027-01-01T00:00:00Z, hand-verified against the same epoch value
    /// `QACommandLineTests.clockSetWholeSeconds` already establishes for
    /// this codebase, so this test does not lean on the formatter under
    /// test to also produce its own expected value.
    private static let knownInstant = Date(timeIntervalSince1970: 1_798_761_600)
    private static let twoDaysInSeconds: TimeInterval = 172_800
    /// `knownInstant` minus two days: 2027-01-01 minus two days is
    /// 2026-12-30T00:00:00Z — plain calendar subtraction, independent of the
    /// formatter under test.
    private static let knownWallClockISO = "2026-12-30T00:00:00Z"
    private static let knownInstantISO = "2027-01-01T00:00:00Z"

    private static func encode(_ payload: QAClockPayload) -> Data {
        try! QADevJSON.encoder().encode(payload)
    }

    // MARK: - 200

    @Test("200 with a decodable body succeeds")
    func succeeds() {
        let payload = QAClockPayload(now: Self.knownInstant, offsetSeconds: Self.twoDaysInSeconds)
        let outcome = QAClockCommandOutcome.interpret(
            method: "GET", path: "/dev/clock", status: 200, body: Self.encode(payload)
        )
        #expect(outcome == .succeeded(payload))
    }

    @Test("The success message names the instant, the offset and the derived wall clock")
    func succeededMessage() {
        let payload = QAClockPayload(now: Self.knownInstant, offsetSeconds: Self.twoDaysInSeconds)
        let outcome = QAClockCommandOutcome.succeeded(payload)
        #expect(
            outcome.message
                == "QA instant: \(Self.knownInstantISO)  (offset +2d; wall clock \(Self.knownWallClockISO))"
        )
    }

    @Test("A zero offset renders as +0s, not +0d")
    func succeededMessageZeroOffset() {
        // `QADuration(seconds: 0).description` would render "0d" (the
        // largest unit that divides zero exactly) — this pins that the
        // outcome's own formatting overrides that specifically for zero.
        let payload = QAClockPayload(now: Self.knownInstant, offsetSeconds: 0)
        #expect(QAClockCommandOutcome.succeeded(payload).message.contains("offset +0s"))
    }

    @Test("A 200 with an undecodable body is malformed, not silently treated as success")
    func status200Malformed() {
        let outcome = QAClockCommandOutcome.interpret(
            method: "GET", path: "/dev/clock", status: 200, body: Data("not json".utf8)
        )
        guard case let .malformed(method, path, status, reason) = outcome else {
            Issue.record("Expected .malformed, got \(outcome)")
            return
        }
        #expect(method == "GET")
        #expect(path == "/dev/clock")
        #expect(status == 200)
        #expect(!reason.isEmpty)
    }

    // MARK: - 409 (refused)

    @Test("409 with the current clock's payload is refused")
    func refused() {
        let payload = QAClockPayload(now: Self.knownInstant, offsetSeconds: Self.twoDaysInSeconds)
        let outcome = QAClockCommandOutcome.interpret(
            method: "POST", path: "/dev/clock/set", status: 409, body: Self.encode(payload)
        )
        #expect(outcome == .refused(current: payload))
    }

    @Test("The refusal message names the current instant and points at reset")
    func refusedMessage() {
        let payload = QAClockPayload(now: Self.knownInstant, offsetSeconds: Self.twoDaysInSeconds)
        let outcome = QAClockCommandOutcome.refused(current: payload)
        #expect(
            outcome.message
                == "Refused: the QA clock cannot move backwards. It is at \(Self.knownInstantISO). "
                    + "Only `ironroad-qa reset` goes back."
        )
    }

    // MARK: - 502 (Important 3: the warning must not depend on the body)

    @Test("502 with a decodable body reports the moved clock's own state")
    func sweepFailedAfterMoveWithBody() {
        let moved = QAClockPayload(now: Self.knownInstant, offsetSeconds: Self.twoDaysInSeconds)
        let outcome = QAClockCommandOutcome.interpret(
            method: "POST", path: "/dev/clock/advance", status: 502, body: Self.encode(moved)
        )
        #expect(outcome == .sweepFailedAfterMove(moved: moved))
        // The do-not-repeat warning is present ...
        #expect(outcome.message.contains("Do not repeat this command"))
        #expect(outcome.message.contains("clock advance 0s"))
        // ... and the body enriches it with exactly where the clock ended up.
        #expect(outcome.message.contains(Self.knownInstantISO))
        #expect(outcome.message.contains("+2d"))
    }

    @Test("A bodyless 502 still carries the do-not-repeat warning")
    func sweepFailedAfterMoveBodyless() {
        // This is the exact live reproduction from Task 20 review,
        // Important 3: a stub server answering 502 with an empty body.
        let outcome = QAClockCommandOutcome.interpret(
            method: "POST", path: "/dev/clock/advance", status: 502, body: Data()
        )
        #expect(outcome == .sweepFailedAfterMove(moved: nil))
        // The "moved; do not repeat" meaning is carried by the status
        // alone — deleting the body-presence check that gated this warning
        // before the fix would make this fail, since the outcome's `moved`
        // is genuinely nil here.
        #expect(outcome.message.contains("Do not repeat this command"))
        #expect(outcome.message.contains("clock advance 0s"))
    }

    @Test("A 502 with an undecodable (not merely absent) body still carries the warning")
    func sweepFailedAfterMoveUndecodable() {
        let outcome = QAClockCommandOutcome.interpret(
            method: "POST", path: "/dev/clock/advance", status: 502, body: Data("<html>502</html>".utf8)
        )
        #expect(outcome == .sweepFailedAfterMove(moved: nil))
        #expect(outcome.message.contains("Do not repeat this command"))
    }

    // MARK: - 503 (Important 2: must not blame the sweep)

    @Test("503 is the move itself failing, never the sweep")
    func moveFailed() {
        let outcome = QAClockCommandOutcome.interpret(
            method: "POST", path: "/dev/clock/set", status: 503, body: Data()
        )
        #expect(outcome == .moveFailed)
    }

    @Test("The 503 message names the move as the failed subsystem and says retrying is safe")
    func moveFailedMessage() {
        let message = QAClockCommandOutcome.moveFailed.message
        // The bug this pins: the original message said "the QA server's
        // expiry sweep failed" for this exact status — but `drainSweep`
        // only ever runs *after* a successful move and always answers 502
        // on its own failure, never 503. A 503 message that claims the
        // sweep failed would be exactly the regression this test exists to
        // catch.
        #expect(!message.contains("sweep failed"))
        #expect(message.contains("the move itself failed"))
        #expect(message.contains("safe to retry"))
    }

    // MARK: - 401

    @Test("401 is unauthorised")
    func unauthorised() {
        let outcome = QAClockCommandOutcome.interpret(
            method: "GET", path: "/dev/clock", status: 401, body: Data()
        )
        #expect(outcome == .unauthorised)
        #expect(outcome.message.contains("401"))
        #expect(outcome.message.contains("HEVY_WEBHOOK_SECRET"))
    }

    // MARK: - anything else

    @Test("A status this type does not otherwise interpret carries the method, path and body through")
    func other() {
        let outcome = QAClockCommandOutcome.interpret(
            method: "POST", path: "/dev/clock/advance", status: 418, body: Data("I'm a teapot".utf8)
        )
        #expect(outcome == .other(method: "POST", path: "/dev/clock/advance", status: 418, body: "I'm a teapot"))
        #expect(outcome.message.contains("418"))
        #expect(outcome.message.contains("I'm a teapot"))
        #expect(outcome.message.contains("/dev/clock/advance"))
    }

    // MARK: - GET cannot have a side effect (Task 20 review round 2)

    @Test("A 502 on the read-only GET route is not interpreted as a moved clock")
    func status502OnGETIsNotSweepFailure() {
        // `GET /dev/clock` cannot move anything, so an intermediary
        // answering 502 on it must not attach the "moved; do not repeat"
        // meaning — that would tell a driving script a write happened when
        // the request in question was never a write.
        let payload = QAClockPayload(now: Self.knownInstant, offsetSeconds: Self.twoDaysInSeconds)
        let outcome = QAClockCommandOutcome.interpret(
            method: "GET", path: "/dev/clock", status: 502, body: Self.encode(payload)
        )
        guard case .other(let method, let path, let status, _) = outcome else {
            Issue.record("Expected .other for a 502 on GET, got \(outcome)")
            return
        }
        #expect(method == "GET")
        #expect(path == "/dev/clock")
        #expect(status == 502)
    }

    @Test("A 503 on the read-only GET route is not interpreted as a failed move")
    func status503OnGETIsNotMoveFailure() {
        let outcome = QAClockCommandOutcome.interpret(
            method: "GET", path: "/dev/clock", status: 503, body: Data()
        )
        guard case .other(let method, let path, let status, _) = outcome else {
            Issue.record("Expected .other for a 503 on GET, got \(outcome)")
            return
        }
        #expect(method == "GET")
        #expect(path == "/dev/clock")
        #expect(status == 503)
    }

    @Test("502 and 503 on the mutating clock routes are unaffected by the GET gate")
    func status502And503StillInterpretedOnMutatingRoutes() {
        let advanceOutcome = QAClockCommandOutcome.interpret(
            method: "POST", path: "/dev/clock/advance", status: 502, body: Data()
        )
        #expect(advanceOutcome == .sweepFailedAfterMove(moved: nil))

        let setOutcome = QAClockCommandOutcome.interpret(
            method: "POST", path: "/dev/clock/set", status: 503, body: Data()
        )
        #expect(setOutcome == .moveFailed)
    }

    @Test("An unrecognised method fails safe on 502/503, not toward treating it as mutating")
    func unrecognisedMethodFailsSafeOn502And503() {
        // Task 20 review round 3: the gate was written as `method != "GET"`,
        // which is `true` — "mutating" — for any method it has never seen,
        // the opposite of the fail-safe behaviour its own comment claimed.
        // `HEAD` is never one of the three (method, path) pairs
        // `QAServerClient` actually calls `interpret` with, which is exactly
        // why it is the right probe for this: substituting an unseen input
        // is what the buggy predicate could not survive.
        let outcome502 = QAClockCommandOutcome.interpret(
            method: "HEAD", path: "/dev/clock", status: 502, body: Data()
        )
        guard case .other = outcome502 else {
            Issue.record("Expected .other for a 502 on an unrecognised method, got \(outcome502)")
            return
        }

        let outcome503 = QAClockCommandOutcome.interpret(
            method: "HEAD", path: "/dev/clock", status: 503, body: Data()
        )
        guard case .other = outcome503 else {
            Issue.record("Expected .other for a 503 on an unrecognised method, got \(outcome503)")
            return
        }
    }

    @Test("A 409 with an undecodable body is malformed, not silently treated as a refusal with no instant")
    func status409Malformed() {
        let outcome = QAClockCommandOutcome.interpret(
            method: "POST", path: "/dev/clock/set", status: 409, body: Data("garbage".utf8)
        )
        guard case let .malformed(method, path, status, reason) = outcome else {
            Issue.record("Expected .malformed, got \(outcome)")
            return
        }
        #expect(method == "POST")
        #expect(path == "/dev/clock/set")
        #expect(status == 409)
        #expect(!reason.isEmpty)
    }
}
