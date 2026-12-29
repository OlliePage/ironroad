import Foundation

/// Interprets the outcome of a `GET /health` probe for `ironroad-qa reset`'s
/// specific purpose: deciding whether it is safe to delete local files.
///
/// This is a narrower question than `QAServerClient.isReachable()` answers.
/// `isReachable()` collapses *every* failure — a genuinely absent server, a
/// TLS handshake that could not complete, a DNS failure, a timeout — to one
/// `false`, which is the right behaviour for a caller that only wants "can I
/// talk to it right now". `reset` cannot use that: "I could not talk to it"
/// is not proof "it is not running", and treating the two as equivalent is
/// exactly what let `reset` delete a live database twice in review (Task 24
/// review, Critical 1) — once behind a `QA_TLS_CERTIFICATE` pointing at a
/// file that does not exist, once because the real server had moved to a
/// non-default `PORT` and the probe never reached it at all. Both attempts
/// to talk to the server failed; in neither case was the server actually
/// down.
///
/// The one failure this type treats as proof of "not running" is the TCP
/// connection being refused outright — nothing answered the SYN at all,
/// which is what happens when nothing is listening on the address being
/// probed. Every other shape of failure (a TLS error, a DNS failure, a
/// timeout, a non-200 status) is `.inconclusive`, since any of them could
/// just as easily mean "the server is running but something else about this
/// probe was wrong".
///
/// **A corroborating signal only, today** — this type classifies the probe
/// precisely, but `ResetCommand`'s own Step 1b consults only `.reachable`
/// (refusing when it holds) and treats `.definitelyNotRunning` exactly like
/// `.inconclusive`: proof of nothing, acted on by neither refusing nor
/// vouching for safety. `QADatabaseLock` remains the sole check that can
/// ever let `reset` proceed. `.definitelyNotRunning` is kept distinct from
/// `.inconclusive` anyway, even with no consumer yet reading that
/// distinction, on the same principle the rest of this rig applies to
/// "could not tell": a fact worth recording precisely now, in case a future
/// caller has a real use for the distinction, rather than discarding
/// information this probe already has for free.
public enum QAHealthProbe: Equatable, Sendable, CustomStringConvertible {
    /// `GET /health` answered 200.
    case reachable
    /// The TCP connection was refused outright — confirmed empirically
    /// (Task 24 review fix, reproduced live): both AsyncHTTPClient's
    /// Network.framework path (`NWPOSIXError`, wrapping
    /// `POSIXErrorCode.ECONNREFUSED`) and the equivalent POSIX-level errno
    /// on Linux render this condition as the literal, OS-supplied
    /// `strerror` text "Connection refused" — a stable string this type
    /// matches on rather than a concrete error type, precisely so this file
    /// needs no Darwin-only import and still compiles on Linux.
    case definitelyNotRunning
    /// Every other outcome. `reason` is a human-readable description of
    /// what actually happened, so a caller can tell the owner why it
    /// refused to guess rather than only that it did.
    case inconclusive(reason: String)

    public var description: String {
        switch self {
        case .reachable:
            return "the QA server answered"
        case .definitelyNotRunning:
            return "the connection was refused outright — nothing is listening"
        case .inconclusive(let reason):
            return reason
        }
    }

    /// Builds a `QAHealthProbe` from the raw outcome of one `GET /health`
    /// attempt: either the HTTP status the server answered with, or the
    /// transport failure's own description when the request could not even
    /// complete. Exactly one of `status`/`transportFailureDescription`
    /// should be non-`nil` — the caller either got a response or it didn't.
    public static func interpret(status: UInt?, transportFailureDescription: String?) -> QAHealthProbe {
        if let status {
            return status == 200
                ? .reachable
                : .inconclusive(reason: "GET /health returned status \(status), not 200")
        }
        guard let transportFailureDescription else {
            return .inconclusive(reason: "the health probe was never attempted")
        }
        return isConnectionRefused(transportFailureDescription)
            ? .definitelyNotRunning
            : .inconclusive(reason: transportFailureDescription)
    }

    /// Whether `transportFailureDescription` — the transport error's own
    /// `String(describing:)` text — describes a connection actively
    /// refused, as opposed to any other transport failure (a TLS error, a
    /// DNS failure, a timeout). Deliberately textual, not type-based: this
    /// module has no dependency on `Network`/`NIOPosix`, and pattern
    /// matching a concrete error type from either would not compile on
    /// Linux, where the QA targets must still build. `"Connection refused"`
    /// is POSIX's own `strerror` text for `ECONNREFUSED`, identical across
    /// platforms and libc implementations, so this is not fragile in the
    /// way matching on a full error message would otherwise be.
    static func isConnectionRefused(_ transportFailureDescription: String) -> Bool {
        transportFailureDescription.lowercased().contains("connection refused")
    }
}
