import Foundation

/// Failure modes of the Hevy API, kept distinct because the spec's "fail
/// loudly" rule needs them distinguished: an expired key demands your
/// attention, a 503 just needs a retry, and confusing the two is how levels
/// quietly stop moving for a fortnight.
public enum HevyError: Error, Equatable, Sendable {
    /// 401/403. The key is wrong, revoked, or the Pro subscription lapsed.
    /// Never retried — retrying an expired key just burns quota silently.
    case unauthorised(status: UInt)

    /// 429. Carries the advertised retry delay where Hevy supplies one.
    case rateLimited(retryAfter: TimeInterval?)

    /// 5xx. Transient by assumption, so worth retrying.
    case serverError(status: UInt, body: String)

    /// 4xx other than auth and rate limiting. A bug in this client, not a
    /// transient fault, so it is surfaced rather than retried.
    case badRequest(status: UInt, body: String)

    /// Reached Hevy but could not decode the response. Treated as loud
    /// because a schema change that silently drops workouts is exactly the
    /// failure this app must never have.
    case decodingFailed(underlying: String, body: String)

    /// Never reached Hevy.
    case transport(underlying: String)

    /// A webhook fired for a workout the API then refused to return.
    case workoutNotFound(id: String)

    /// True where a retry could plausibly succeed. Auth failures and bad
    /// requests are deliberately excluded.
    public var isRetryable: Bool {
        switch self {
        case .rateLimited, .serverError, .transport:
            true
        case .unauthorised, .badRequest, .decodingFailed, .workoutNotFound:
            false
        }
    }

    /// Whether this should reach you rather than sit in a log. Retryable
    /// faults become loud only after retries are exhausted; the rest are loud
    /// immediately.
    public var demandsAttention: Bool { !isRetryable }
}

extension HevyError: CustomStringConvertible {
    /// Ends in the log and in `ingest.error`, so it says how long Hevy's own words
    /// were and never what they were: nobody knows what Hevy may put in them.
    public var description: String {
        switch self {
        case .unauthorised(let status):
            "Hevy rejected the API key (HTTP \(status)). Check the key at hevy.com/settings?developer and that Hevy Pro is still active."
        case .rateLimited(let retryAfter):
            if let retryAfter {
                "Hevy rate limit reached. Retry after \(Int(retryAfter))s."
            } else {
                "Hevy rate limit reached."
            }
        case .serverError(let status, let body):
            "Hevy server error (HTTP \(status), \(body.utf8.count) bytes)."
        case .badRequest(let status, let body):
            "Hevy rejected the request (HTTP \(status), \(body.utf8.count) bytes)."
        case .decodingFailed(let underlying, _):
            "Could not decode the Hevy response — the API schema may have changed: \(underlying)"
        case .transport(let underlying):
            "Could not reach Hevy: \(underlying)"
        case .workoutNotFound(let id):
            "Hevy has no workout \(id), though a webhook fired for it."
        }
    }
}
