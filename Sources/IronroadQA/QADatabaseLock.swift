import Foundation

/// Whether it is safe for `ironroad-qa reset` to delete `qa.sqlite` —
/// decided by attempting to take the database itself, never by inferring it
/// from anything either process merely configured.
///
/// This replaced `QAServerLiveness` as `reset`'s **authoritative** gate
/// (Task 24 review, Critical 1, round 3) after two rounds of trying to make
/// a written artefact — first a probed URL, then a pidfile — answer this
/// question. Both failed for the same structural reason: an artefact is a
/// *proxy* for the fact that matters, and a proxy can always be wrong about
/// the fact independently of it. Concretely, the pidfile failed exactly the
/// way the probed URL did: starting the same server command twice writes a
/// second pidfile naming the second (about-to-fail) process, and when that
/// second process exits it removes *a* pidfile that "still names me" — but
/// "me" is no longer useful information, because the first, still-live
/// server's own entry was already overwritten the moment the second process
/// booted, before either process knew whether the second would succeed.
///
/// "Is it safe to delete this database" and "can I take an exclusive hold on
/// this database" are the same question, not two questions correlated by a
/// separate piece of bookkeeping. Answering it directly removes every
/// bookkeeping-desync defect by construction: there is no file recording the
/// answer for something else to clobber, no identity to be confused about,
/// no stale state a `kill -9` can leave behind needing a remedy, and the one
/// failure mode left — "could not attempt the check at all" — refuses
/// rather than guesses, by design (see `Decision.refuse` below).
public enum QADatabaseLock {

    /// The raw outcome of attempting the check — injected by the caller
    /// exactly the way `QAResetPlan.refusalReason(for:listing:)` injects
    /// `DirectoryListing`, so the actual file I/O and SQLite connection
    /// (both essential side effects, and both belonging to the untested
    /// `ironroad-qa` executable) stay out of this pure type, while every
    /// outcome it can produce is still directly testable here.
    ///
    /// The concrete probe (`ResetCommand`'s own implementation) is a round
    /// trip through `PRAGMA journal_mode` — confirmed by direct execution
    /// against this rig's own WAL-mode database (Task 24 review round 3's
    /// own fix report) to be the mechanism that actually detects an open
    /// connection reliably. A plain `BEGIN EXCLUSIVE`, measured the same
    /// way, does **not**: WAL mode's write lock is held only for the
    /// duration of an active write, so a merely-idle server (the common
    /// case — a real server spends nearly all its time idle) releases it
    /// between requests, and a probe timed at a random moment finds nothing
    /// to conflict with even though the server is fully alive. Switching
    /// the journal mode away from WAL, by contrast, is a database-wide
    /// operation SQLite refuses outright while *any* other connection has
    /// the file open at all, whether or not that connection is mid-write —
    /// which is the actual question `reset` needs answered.
    public enum ProbeResult: Equatable, Sendable {
        /// `qa.sqlite` does not exist. There is nothing any process could
        /// be holding open, so this is always safe — the case a fresh
        /// install, or a data directory `reset` has never touched, must
        /// still resolve to (Task 27 depends on a genuine, server-less
        /// directory resetting cleanly).
        case databaseAbsent
        /// The probe completed and found nothing else holding the database
        /// open.
        case acquired
        /// The probe completed and found the database busy — another
        /// connection (in practice, almost always a running server) holds
        /// it open.
        case busy
        /// The probe could not be completed at all, for a reason that is
        /// neither "absent" nor an ordinary busy/free answer — a corrupt
        /// file, a permissions failure, an unexpected I/O error. `reason`
        /// is a human-readable account of what went wrong.
        case failed(reason: String)
    }

    /// Whether `reset` may proceed, and why not when it may not.
    ///
    /// The two refusal cases are kept distinct — not folded into one
    /// `.refuse(reason:)` — because they warrant different exit codes at
    /// the caller (`ironroad-qa`'s own `QAExitCode`, which this module does
    /// not depend on): `.busy` means "stop the server, then retry" is the
    /// right next step, while `.indeterminate` means the probe itself could
    /// not run, which retrying without investigating will not fix.
    public enum Decision: Equatable, Sendable, CustomStringConvertible {
        case safeToProceed
        /// The database is genuinely held open by another connection —
        /// almost certainly a running server.
        case refuseBusy(reason: String)
        /// The probe could not be completed at all. `reason` names what the
        /// probe found — never invented, never softened: "could not tell"
        /// is never read as "confirmed safe", the same rule
        /// `QAResetPlan.DirectoryListing.unreadable` already applies to an
        /// unreadable data directory.
        case refuseIndeterminate(reason: String)

        public var description: String {
            switch self {
            case .safeToProceed:
                return "safe to proceed"
            case .refuseBusy(let reason), .refuseIndeterminate(let reason):
                return reason
            }
        }
    }

    /// Pure decision: `.databaseAbsent` and `.acquired` are safe; `.busy`
    /// and `.failed` both refuse, kept as the two distinct `Decision` cases
    /// above with their own reasons surfaced rather than folded into one
    /// generic message.
    public static func decide(_ probe: ProbeResult) -> Decision {
        switch probe {
        case .databaseAbsent, .acquired:
            return .safeToProceed
        case .busy:
            return .refuseBusy(reason: "the QA database is still open by another connection")
        case .failed(let reason):
            return .refuseIndeterminate(reason: "could not confirm the QA database is free (\(reason))")
        }
    }
}
