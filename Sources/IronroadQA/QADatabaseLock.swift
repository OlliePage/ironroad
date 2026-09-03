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
/// the fact independently of it.
///
/// "Is it safe to delete this database" and "can I take an exclusive hold on
/// this database" are the same question, not two questions correlated by a
/// separate piece of bookkeeping — but answering it is not simply "attempt a
/// write and see". Round 3 measured that a genuinely absent `qa.sqlite` is
/// not always safe: if its `-wal` or `-shm` sibling survives, a connection
/// can still be holding the unlinked main-file inode open, so **absence of
/// the main file is evidence, not proof, of safety** — the file's own
/// existence, together with its siblings', is examined before anything is
/// attempted (`Evidence`, `assess(_:)`), and only a genuinely ambiguous
/// picture reaches the mutating probe (`ProbeResult`) at all. This is also
/// why round 3's own claim that this mechanism leaves "no file recording the
/// answer for something else to clobber" overstated the case: `qa.sqlite`'s
/// own existence, and its siblings', *is* exactly such a record, and an
/// unclean shutdown can leave it in a shape this type must interpret
/// carefully rather than read at face value.
public enum QADatabaseLock {

    /// Non-mutating facts about `qa.sqlite` and its WAL siblings, gathered
    /// by the caller before attempting anything that could write —
    /// injected exactly the way `QAResetPlan.refusalReason(for:listing:)`
    /// injects `DirectoryListing`, so every classification this type makes
    /// from these facts alone is testable without touching a real file.
    public struct Evidence: Equatable, Sendable {
        /// Whether `qa.sqlite` itself exists, of any kind.
        public var mainFileExists: Bool
        /// Whether the path names a directory rather than a regular file.
        /// Meaningless (and always `false`) when `mainFileExists` is
        /// `false`.
        public var mainFileIsDirectory: Bool
        /// Whether this process can write to `qa.sqlite`. Meaningless (and
        /// always `false`) when `mainFileExists` is `false` or
        /// `mainFileIsDirectory` is `true`.
        public var mainFileIsWritable: Bool
        /// Whether `qa.sqlite-wal` or `qa.sqlite-shm` exists, of either
        /// kind. The two are not distinguished: either one alone is exactly
        /// as meaningful as both, for what this type uses it for.
        public var writeAheadOrSharedMemoryExists: Bool

        public init(
            mainFileExists: Bool,
            mainFileIsDirectory: Bool,
            mainFileIsWritable: Bool,
            writeAheadOrSharedMemoryExists: Bool
        ) {
            self.mainFileExists = mainFileExists
            self.mainFileIsDirectory = mainFileIsDirectory
            self.mainFileIsWritable = mainFileIsWritable
            self.writeAheadOrSharedMemoryExists = writeAheadOrSharedMemoryExists
        }
    }

    /// What attempting the mutating probe found — reached only when
    /// `Evidence` alone could not answer the question (`.needsProbe` from
    /// `assess(_:)`).
    public enum ProbeResult: Equatable, Sendable {
        /// Nothing else was holding the database open.
        case acquired
        /// Another connection holds it open — in practice, almost always a
        /// running server.
        case busy
        /// The file exists but is not a SQLite database at all
        /// (`SQLITE_NOTADB`) — garbage bytes, a truncated copy, or similar.
        /// No server can be holding a non-database open *as* a database, so
        /// on its own this is exactly as safe as the file never having
        /// existed; `decide(preliminary:probe:)` still folds in whatever
        /// `Evidence` already established about the WAL siblings before
        /// treating it that way.
        case notADatabase
        /// The probe could not be completed for a reason that is none of
        /// the above — corruption not matching `SQLITE_NOTADB`, an
        /// unexpected I/O failure, or anything else without a more specific
        /// interpretation. `reason` is a human-readable account of what
        /// went wrong.
        case failed(reason: String)
    }

    /// Whether `Evidence` alone already answers "is it safe to proceed",
    /// or whether the question is genuinely open and the mutating probe
    /// must be attempted.
    public enum PreliminaryDecision: Equatable, Sendable {
        /// Evidence alone proves safety. The mutating probe must not run.
        case knownSafe
        /// Evidence alone proves a holder exists. The mutating probe must
        /// not run — there is nothing it could learn that would change
        /// this, and running it would only risk mutating a database a live
        /// connection still has open.
        case knownBusy(reason: String)
        /// Evidence is ambiguous; only the mutating probe can resolve it.
        case needsProbe
    }

    /// Whether `reset` may proceed, and why not when it may not.
    ///
    /// The two refusal cases are kept distinct — not folded into one
    /// `.refuse(reason:)` — because they warrant different exit codes at
    /// the caller (`ironroad-qa`'s own `QAExitCode`, which this module does
    /// not depend on): `.refuseBusy` means "stop the server, then retry" is
    /// the right next step, while `.refuseIndeterminate` means the probe
    /// itself could not answer the question, which retrying without
    /// investigating will not fix.
    public enum Decision: Equatable, Sendable, CustomStringConvertible {
        case safeToProceed
        /// The database is genuinely held open by another connection —
        /// almost certainly a running server — or evidence strongly
        /// implies one even though the main file itself could not be
        /// examined directly (the absent-main-file-with-surviving-siblings
        /// case `assess(_:)` classifies as `.knownBusy`).
        case refuseBusy(reason: String)
        /// The probe could not be completed, or its result admits no safe
        /// reading. `reason` names what was found — never invented, never
        /// softened: "could not tell" is never read as "confirmed safe",
        /// the same rule `QAResetPlan.DirectoryListing.unreadable` already
        /// applies to an unreadable data directory.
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

    /// Classifies `evidence` without attempting anything mutating.
    ///
    /// - A `qa.sqlite` that does not exist is safe **only** if neither WAL
    ///   sibling survives it — a lone `-wal`/`-shm` is positive evidence a
    ///   connection still holds the unlinked main file open, not proof of
    ///   an empty, never-used directory (Task 24 review, round 4, Critical
    ///   2 — measured live: a server serving `qa.sqlite` removed by hand
    ///   left exactly this shape, and the previous version of this
    ///   function read the absence alone as safety for the third distinct
    ///   time this task has made that mistake).
    /// - A directory at the path, or a main file that exists but is not
    ///   writable by this process, is *always* safe, WAL siblings or not —
    ///   deleting it does not require write access to the file at all, only
    ///   to the directory that contains it, so refusing to delete something
    ///   this process is fully able to delete would leave `reset` unusable
    ///   in exactly the state it exists to recover (Task 24 review, round
    ///   4, Important 1). This is deliberately **not** gated on the WAL
    ///   siblings the way the absent-main-file and directory cases are: a
    ///   real, working WAL-mode database keeps its `-wal`/`-shm` on disk
    ///   continuously, held open or not, so their presence next to an
    ///   *existing* main file is the routine, expected state and carries no
    ///   special meaning here — unlike their presence *instead of* a main
    ///   file at all, which is the specific, unusual shape `.knownBusy`
    ///   above exists to catch.
    /// - A directory at the path is classified more cautiously: safe when no
    ///   WAL sibling survives it, needing the probe otherwise. A directory
    ///   cannot be a database any live connection has open *as* a database,
    ///   but a directory named `qa.sqlite` that also has real `qa.sqlite-wal`/
    ///   `-shm` siblings is such a strange shape to begin with that treating
    ///   it as unambiguously safe is not worth the risk the read-only case
    ///   above does not share.
    /// - Anything else (a regular, writable file that exists) is genuinely
    ///   ambiguous from evidence alone: it could be a live database another
    ///   connection holds open, or a perfectly ordinary idle one. Only the
    ///   mutating probe can tell the two apart.
    public static func assess(_ evidence: Evidence) -> PreliminaryDecision {
        if !evidence.mainFileExists {
            if evidence.writeAheadOrSharedMemoryExists {
                return .knownBusy(
                    reason: "qa.sqlite is absent, but its -wal or -shm file remains — "
                        + "a connection may still hold the removed file open"
                )
            }
            return .knownSafe
        }

        if evidence.mainFileIsDirectory {
            return evidence.writeAheadOrSharedMemoryExists ? .needsProbe : .knownSafe
        }

        if !evidence.mainFileIsWritable {
            return .knownSafe
        }

        return .needsProbe
    }

    /// Combines a `PreliminaryDecision` with the mutating probe's own
    /// result (`nil` when `preliminary` was not `.needsProbe`, and so the
    /// probe was never attempted at all) into the final `Decision`.
    public static func decide(preliminary: PreliminaryDecision, probe: ProbeResult?) -> Decision {
        switch preliminary {
        case .knownSafe:
            return .safeToProceed
        case .knownBusy(let reason):
            return .refuseBusy(reason: reason)
        case .needsProbe:
            guard let probe else {
                return .refuseIndeterminate(reason: "the database probe was never attempted")
            }
            switch probe {
            case .acquired, .notADatabase:
                return .safeToProceed
            case .busy:
                return .refuseBusy(reason: "the QA database is still open by another connection")
            case .failed(let reason):
                return .refuseIndeterminate(reason: "could not confirm the QA database is free (\(reason))")
            }
        }
    }
}
