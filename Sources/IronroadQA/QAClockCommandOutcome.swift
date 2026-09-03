import Foundation

/// Interprets what `GET /dev/clock`, `POST /dev/clock/advance` and
/// `POST /dev/clock/set` answered, and composes the exact text
/// `ironroad-qa`'s clock commands print for it.
///
/// Deliberately placed here, in `IronroadQA` — which is unit-tested — rather
/// than in `ironroad-qa`, the executable that actually calls it and carries
/// no automated tests by this rig's own design ("the CLI is a driver, not a
/// thing under test"). That design principle is about not testing process
/// spawning and HTTP transport; it was never a licence to leave *pure*
/// status→message logic untested, and two genuine defects in this exact
/// mapping reached a live server before being caught only by manual review
/// (Task 20 review, Importants 2 and 3):
///
/// - The 503 message named the expiry sweep as the failed subsystem. It
///   never is: `drainSweep` on the server only ever runs *after* a
///   successful clock move, and always answers 502 on its own failure —
///   never 503. A 503 means the *move itself* failed (the clock's state
///   file was unwritable, or the requested seconds were not finite),
///   before any sweep could run at all.
/// - The 502 "do not repeat this command" warning was conditional on the
///   response body decoding as the moved clock's own payload — so a
///   bodyless or undecodable 502 silently dropped the one warning that
///   matters most, even though the *status alone* already carries that
///   meaning in full.
///
/// `interpret` takes only data this type can hold in memory (a status code
/// and a body), and `message` is a pure function of the resulting case —
/// nothing here opens a socket or spawns a process, so both are exercised
/// directly by `QAClockCommandOutcomeTests` rather than only by manually
/// running the CLI against a real or stubbed server.
public enum QAClockCommandOutcome: Equatable, Sendable {
    /// 200 — the request succeeded outright.
    case succeeded(QAClockPayload)
    /// 409 — the requested move was refused; nothing moved. `current` is
    /// the clock's own state at the moment of refusal.
    case refused(current: QAClockPayload)
    /// 502 on `POST /dev/clock/advance` or `POST /dev/clock/set` — the
    /// clock moved, but the expiry sweep at the new instant failed. `moved`
    /// decodes the moved clock's own payload when the response body
    /// carries one, and is `nil` for a bodyless or undecodable 502 —
    /// `message` must read correctly either way, since the "moved; do not
    /// repeat this command" meaning belongs to the status, not the body.
    /// Never produced for `GET /dev/clock`: a read cannot move anything, so
    /// a 502 there is `.other` instead (Task 20 review round 2, Important 1
    /// — attaching this case's machine-readable "a side effect landed"
    /// meaning to a request that had none would make a driving script treat
    /// a failed read as a partial write).
    case sweepFailedAfterMove(moved: QAClockPayload?)
    /// 503 on `POST /dev/clock/advance` or `POST /dev/clock/set` — the move
    /// itself failed before any sweep could run. Safe to retry: nothing
    /// changed. Never produced for `GET /dev/clock`, for the same reason as
    /// `sweepFailedAfterMove` above.
    case moveFailed
    /// 401 — the credential sent does not match the server's.
    case unauthorised
    /// The status carries a `QAClockPayload` in its own contract (200 or
    /// 409) but the body did not decode as one.
    case malformed(method: String, path: String, status: UInt, reason: String)
    /// A status this type does not specifically interpret.
    case other(method: String, path: String, status: UInt, body: String)

    /// The largest raw body text this type will quote back in a message —
    /// applies to `.other`'s `body` only; a synthesised reason string
    /// (`.malformed`'s `reason`) is this client's own text, not
    /// server-controlled, and is not capped.
    private static let maximumQuotedBodyBytes = 1_024

    /// Builds the interpretation from a raw response. Uses `QADevJSON`'s
    /// own decoder, so a caller need not decode `body` itself first — and so
    /// this type's own tests exercise the exact decoder the real client
    /// uses, not a hand-rolled stand-in that could silently drift from it.
    public static func interpret(
        method: String,
        path: String,
        status: UInt,
        body: Data
    ) -> QAClockCommandOutcome {
        switch status {
        case 200:
            switch decode(body) {
            case .success(let payload):
                return .succeeded(payload)
            case .failure(let failure):
                return .malformed(method: method, path: path, status: status, reason: failure.reason)
            }
        case 409:
            switch decode(body) {
            case .success(let payload):
                return .refused(current: payload)
            case .failure(let failure):
                return .malformed(method: method, path: path, status: status, reason: failure.reason)
            }
        case 502:
            // Only a mutating request (`POST`) can have moved the clock in
            // the first place; `GET /dev/clock` cannot, so a 502 there
            // carries none of `sweepFailedAfterMove`'s "moved; do not
            // repeat" meaning — an intermediary or a misbehaving server
            // answering 502 on a read must not make this type claim a side
            // effect landed when the request in question never attempted
            // one (Task 20 review round 2, Important 1).
            guard isMutatingMethod(method) else {
                return otherOutcome(method: method, path: path, status: status, body: body)
            }
            // Unconditional otherwise: whether or not the body decodes,
            // this status alone means "moved; the sweep at the new instant
            // did not finish" (`QADevRoutes.drainSweep`'s own documented
            // contract).
            if case .success(let payload) = decode(body) {
                return .sweepFailedAfterMove(moved: payload)
            }
            return .sweepFailedAfterMove(moved: nil)
        case 503:
            // Same gate as 502, and never the sweep either way — see this
            // type's own top-of-file documentation for why.
            guard isMutatingMethod(method) else {
                return otherOutcome(method: method, path: path, status: status, body: body)
            }
            return .moveFailed
        case 401:
            return .unauthorised
        default:
            return otherOutcome(method: method, path: path, status: status, body: body)
        }
    }

    /// Whether `method` names a request that could plausibly have moved the
    /// clock. Of the three routes this type interprets, only the two
    /// `POST`s (`clock advance`, `clock set`) can; `GET /dev/clock` cannot,
    /// by HTTP's own read-only convention for `GET`.
    ///
    /// Written as `method == "POST"`, not `method != "GET"`: the two read
    /// identically as English ("is it a POST" vs "is it not a GET") but
    /// disagree on every method neither name covers — `HEAD`, `OPTIONS`,
    /// `PUT`, `DELETE`, even a lowercase `"get"`. `!= "GET"` calls every one
    /// of those mutating, which is the *opposite* of failing safe for a
    /// method this type has never seen; only `== "POST"` actually treats an
    /// unrecognised method as read-only. (Task 20 review round 3: an
    /// earlier version of this function used `!= "GET"` with a comment
    /// claiming the fail-safe property this form alone provides —
    /// `unrecognisedMethodFailsSafeOn502And503` in
    /// `QAClockCommandOutcomeTests.swift` is the substituted-unseen-input
    /// check that catches the earlier form.)
    private static func isMutatingMethod(_ method: String) -> Bool {
        method == "POST"
    }

    private static func otherOutcome(method: String, path: String, status: UInt, body: Data) -> QAClockCommandOutcome {
        .other(
            method: method,
            path: path,
            status: status,
            body: String(decoding: body.prefix(maximumQuotedBodyBytes), as: UTF8.self)
        )
    }

    /// Wraps a decode failure's own description as an `Error`, purely so
    /// `decode` below can return a `Result` — `Result`'s failure type must
    /// conform to `Error`, and a bare `String` does not.
    private struct DecodeFailure: Error {
        let reason: String
    }

    private static func decode(_ body: Data) -> Result<QAClockPayload, DecodeFailure> {
        do {
            return .success(try QADevJSON.decoder().decode(QAClockPayload.self, from: body))
        } catch {
            return .failure(DecodeFailure(reason: String(describing: error)))
        }
    }

    /// The exact line `ironroad-qa`'s clock commands print for this
    /// outcome — to stdout for `.succeeded`, to stderr otherwise.
    public var message: String {
        switch self {
        case .succeeded(let payload):
            return Self.formatClockLine(payload)
        case .refused(let current):
            return "Refused: the QA clock cannot move backwards. It is at "
                + "\(Self.formatInstant(current.now)). Only `ironroad-qa reset` goes back."
        case .sweepFailedAfterMove(let moved):
            // This sentence alone — with no reference to `moved` — is the
            // fix for Important 3: it is reachable and complete however the
            // body behaved.
            let warning = "The clock moved, but the QA server's expiry sweep at the new instant "
                + "failed. Do not repeat this command — retry only the sweep with `clock advance 0s`."
            guard let moved else { return warning }
            return warning + " It is now at \(Self.formatInstant(moved.now)) "
                + "(offset +\(Self.formatOffset(moved.offsetSeconds)))."
        case .moveFailed:
            // Names the move, never the sweep — the fix for Important 2.
            return "The QA server could not move the clock — the move itself failed before its "
                + "expiry sweep could run. Nothing changed; it is safe to retry."
        case .unauthorised:
            return "The QA server rejected the credentials for this request (401). Check that "
                + "qa.env's HEVY_WEBHOOK_SECRET matches the running server's — the value itself "
                + "is never printed here."
        case let .malformed(method, path, status, reason):
            return "\(method) \(path) answered \(status) with a body that did not decode as the "
                + "clock's own payload: \(reason)"
        case let .other(method, path, status, body):
            return "\(method) \(path) returned an unexpected status \(status): \(body)"
        }
    }

    // MARK: - Formatting

    /// ISO 8601 without fractional seconds, so a printed instant always
    /// looks like `2026-09-05T10:00:00Z`. A fresh formatter per call, not a
    /// shared `static let`: `ISO8601DateFormatter` is a mutable, non-`Sendable`
    /// Foundation class, so caching one as a static property of a `Sendable`
    /// type fails to build under this package's strict concurrency setting —
    /// confirmed directly rather than assumed, and matching
    /// `QACommandLine.parseISO8601`'s own established choice for the
    /// identical reason.
    private static func formatInstant(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// `0` renders as `"0s"` — `QADuration(seconds: 0).description` would
    /// instead render `"0d"` (the largest unit that divides zero exactly),
    /// which reads oddly for "no simulated time has passed at all".
    private static func formatOffset(_ seconds: TimeInterval) -> String {
        guard seconds != 0 else { return "0s" }
        return QADuration(seconds: seconds).description
    }

    /// `QA instant: <now>  (offset +<offset>; wall clock <wall>)`.
    ///
    /// `wall clock` is derived from the payload itself (`now - offsetSeconds`),
    /// not a fresh `Date()` taken when this is called: the server computed
    /// `now` from its own wall clock at the moment it handled the request,
    /// and deriving the value this way reports exactly that instant,
    /// unaffected by however long the round trip, JSON decode and this
    /// formatting step then took.
    private static func formatClockLine(_ payload: QAClockPayload) -> String {
        let instant = formatInstant(payload.now)
        let wallClock = formatInstant(payload.now.addingTimeInterval(-payload.offsetSeconds))
        let offset = formatOffset(payload.offsetSeconds)
        return "QA instant: \(instant)  (offset +\(offset); wall clock \(wallClock))"
    }
}
