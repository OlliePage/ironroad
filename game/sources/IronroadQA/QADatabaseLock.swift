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
/// separate piece of bookkeeping — but answering it took five rounds to get
/// right:
/// - Round 3 measured that a genuinely absent `qa.sqlite` is not always
///   safe: if its `-wal` or `-shm` sibling survives, a connection can still
///   be holding the unlinked main-file inode open.
/// - Round 4 gave a main file that exists but is not writable an
///   unconditional pass, reasoning that unlinking needs write access to the
///   *directory*, not the file. Measured wrong in round 5: a live server
///   with `qa.sqlite` `chmod`ed to 444 while it held the file open was still
///   deleted, because that reasoning about *deletion* said nothing about
///   whether a *holder* existed, and no other evidence was ever gathered to
///   answer that separately.
/// - Round 5 closes both gaps the same way: `Evidence.sharedMemoryLockHeld`
///   attempts an exclusive POSIX lock on `qa.sqlite-shm` — a file that is
///   independently lockable regardless of `qa.sqlite`'s own permissions —
///   and is authoritative whenever it can be attempted at all. It requires
///   no write access to the main file, so it answers exactly the question
///   the read-only case could not answer any other way, and it also answers
///   the round-3 absent-main-file case *correctly* rather than
///   conservatively: an orphaned `-wal`/`-shm` pair with nothing holding
///   the lock is now recognised as safe, rather than refused forever with a
///   message asserting a server that no longer exists.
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
        /// The result of attempting an exclusive POSIX byte-range lock on
        /// `qa.sqlite-shm` and immediately releasing it — `nil` when
        /// `qa.sqlite-shm` does not exist at all, so the attempt could not
        /// even be made; `true` when the attempt was refused (another
        /// connection holds the file open); `false` when it succeeded (no
        /// other connection holds it). This is the one fact in `Evidence`
        /// that can positively confirm the *absence* of a holder, not merely
        /// fail to find evidence of one, which is what makes it
        /// authoritative in `assess(_:)` whenever it is available at all —
        /// see that function's own documentation. This does **not** cover
        /// the case where `qa.sqlite-shm` exists but could not even be
        /// opened (a permissions fault, say) — see
        /// `sharedMemoryLockOpenFailed` for that, a genuinely distinct fact
        /// from "another connection holds it".
        public var sharedMemoryLockHeld: Bool?
        /// Set when `qa.sqlite-shm` exists but `open()` itself failed —
        /// most often a permissions fault (the file left root-owned by a
        /// server once started under sudo, say). `nil` in every other case,
        /// including when `sharedMemoryLockHeld` is non-`nil`. Distinct from
        /// "another connection holds it": that is a corroborated, ordinary
        /// busy state a retry after stopping the server will resolve; this
        /// is a fault no amount of retrying `reset` alone can fix, so
        /// `assess(_:)` routes it to `.knownIndeterminate` rather than
        /// `.knownBusy` (Task 24 fix round, H3 — an open failure was
        /// previously folded into `sharedMemoryLockHeld == true`, which told
        /// a normal-user reset to "stop the server" forever for a fault
        /// stopping the server can never fix).
        public var sharedMemoryLockOpenFailed: String?

        public init(
            mainFileExists: Bool,
            mainFileIsDirectory: Bool,
            mainFileIsWritable: Bool,
            writeAheadOrSharedMemoryExists: Bool,
            sharedMemoryLockHeld: Bool?,
            sharedMemoryLockOpenFailed: String? = nil
        ) {
            self.mainFileExists = mainFileExists
            self.mainFileIsDirectory = mainFileIsDirectory
            self.mainFileIsWritable = mainFileIsWritable
            self.writeAheadOrSharedMemoryExists = writeAheadOrSharedMemoryExists
            self.sharedMemoryLockHeld = sharedMemoryLockHeld
            self.sharedMemoryLockOpenFailed = sharedMemoryLockOpenFailed
        }
    }

    /// What attempting the mutating probe found — reached only when
    /// `Evidence` alone could not answer the question (`.needsProbe` from
    /// `assess(_:)`), which since round 5 means only when
    /// `qa.sqlite-shm` does not exist at all: a garbage-bytes file, a
    /// directory that does have a `-wal` sibling (a directory with none is
    /// `.knownSafe` instead — see `assess(_:)` below), or a regular file
    /// that has never been opened in WAL mode.
    public enum ProbeResult: Equatable, Sendable {
        /// Nothing else was holding the database open.
        case acquired
        /// Another connection holds it open.
        case busy
        /// The file exists but is not a SQLite database at all
        /// (`SQLITE_NOTADB`) — garbage bytes, a truncated copy, or similar.
        /// No server can be holding a non-database open *as* a database.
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
        /// Evidence alone proves the question cannot be answered at all —
        /// not "another connection holds it" (that is `.knownBusy`, and
        /// retrying after stopping the server resolves it), but a fault in
        /// even asking, such as `qa.sqlite-shm` existing but refusing to
        /// open. The mutating probe must not run: it would only mutate
        /// `qa.sqlite` itself on top of a lock check that already could not
        /// be trusted.
        case knownIndeterminate(reason: String)
        /// Evidence is ambiguous; only the mutating probe can resolve it.
        case needsProbe
    }

    /// Whether `reset` may proceed, and why not when it may not.
    ///
    /// The two refusal cases are kept distinct — not folded into one
    /// `.refuse(reason:)` — because they warrant different exit codes at
    /// the caller (`ironroad-qa`'s own `QAExitCode`, which this module does
    /// not depend on): `.refuseBusy` means "stop the server, then retry" is
    /// the right next step, while `.refuseIndeterminate` means the question
    /// itself could not be answered — whether because the mutating probe
    /// failed or because the evidence-gathering step itself could not (an
    /// unopenable `qa.sqlite-shm`, say) — which retrying without
    /// investigating will not fix.
    public enum Decision: Equatable, Sendable, CustomStringConvertible {
        case safeToProceed
        /// The database is genuinely held open by another connection —
        /// confirmed either directly (`Evidence.sharedMemoryLockHeld ==
        /// true`), inferred from the absent-main-file-with-surviving-siblings
        /// shape `assess(_:)` still treats cautiously when the lock could
        /// not be attempted at all, or, when the mutating probe itself ran,
        /// from its own `.busy` result (`decide(preliminary:probe:)` below).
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
    /// **`sharedMemoryLockOpenFailed`, when set, is checked before anything
    /// else** and always means `.knownIndeterminate` — an open failure is
    /// not evidence either way about whether another connection holds the
    /// database, so it must not be folded into `.knownBusy`.
    ///
    /// **`sharedMemoryLockHeld`, when available, is authoritative and is
    /// checked next** — it is the one fact here that can *positively
    /// confirm* the absence of a holder, not merely fail to find evidence of
    /// one, and it requires no write access to `qa.sqlite` itself to obtain
    /// (`qa.sqlite-shm` is independently lockable regardless of the main
    /// file's own permissions). `true` (refused — another connection holds
    /// it) always means `.knownBusy`, regardless of anything else `Evidence`
    /// says. `false` (acquired — confirmed free) always means `.knownSafe`,
    /// regardless of anything else, including whichever of the shape-based
    /// cases below would otherwise have applied — this is precisely what
    /// closes the round-4 read-only Critical (a live holder is now detected
    /// without needing write access to `qa.sqlite`) and the round-4
    /// orphan-sibling Important (a stopped rig's leftover `-wal`/`-shm`,
    /// confirmed unheld, no longer refuses forever on the mere fact of
    /// their existence).
    ///
    /// `sharedMemoryLockHeld == nil` means `qa.sqlite-shm` does not exist at
    /// all, so the lock could not even be attempted — a state that, for a
    /// database ever opened by this rig's own server, is only reachable
    /// when no server has this exact file open right now: opening any
    /// `qa.sqlite` immediately switches it to WAL mode (`IronroadDatabase`'s
    /// own `prepareDatabase`), which creates `-shm` as part of that switch.
    /// Only in this residual case does the weaker, shape-based reasoning
    /// below still apply:
    /// - A `qa.sqlite` that does not exist is safe **only** if no WAL
    ///   sibling survives it either — a lone `-wal` with no `-shm` to
    ///   lock-check is the one shape this type cannot examine directly, so
    ///   it is treated with the same caution round 4 established (Task 24
    ///   review, round 4, Critical 2).
    /// - A directory at the path is safe if no WAL sibling survives it
    ///   either, needing the probe otherwise — a directory named
    ///   `qa.sqlite` that also has a real `-wal` (but no `-shm`) is too
    ///   strange a shape to trust without the probe's own attempt.
    /// - An existing, unwritable regular file is safe outright: unlinking
    ///   needs write access to the *directory*, not the file, and there is
    ///   no `-shm` here for a live connection to be coordinating through
    ///   (Task 24 review, round 4, Important 1).
    /// - Anything else (a regular, writable file that exists, no `-shm`) is
    ///   genuinely ambiguous from evidence alone — most often a database
    ///   that has simply never been opened in WAL mode. Only the mutating
    ///   probe can tell whether some other, non-WAL connection holds it.
    public static func assess(_ evidence: Evidence) -> PreliminaryDecision {
        if let reason = evidence.sharedMemoryLockOpenFailed {
            return .knownIndeterminate(reason: reason)
        }
        if evidence.sharedMemoryLockHeld == true {
            return .knownBusy(reason: "qa.sqlite-shm is held by another connection")
        }
        if evidence.sharedMemoryLockHeld == false {
            return .knownSafe
        }

        // `sharedMemoryLockHeld == nil` from here on: qa.sqlite-shm does not
        // exist, so the direct check above could not be attempted.
        if !evidence.mainFileExists {
            if evidence.writeAheadOrSharedMemoryExists {
                return .knownBusy(
                    reason: "qa.sqlite is absent, but its -wal file remains with no -shm "
                        + "to confirm no connection still holds the removed file open"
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
        case .knownIndeterminate(let reason):
            return .refuseIndeterminate(reason: reason)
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

    /// Combines `assess(_:)` with the mutating probe in one call, invoking
    /// `probe` **only** when `assess(evidence)` returns `.needsProbe` — never
    /// otherwise. `probe` is injected exactly the way
    /// `QAResetPlan.refusalReason(for:listing:)` injects its own I/O
    /// (`ResetCommand.attemptDatabaseProbe`, in practice), so the property
    /// this whole mechanism depends on — a decision reached from evidence
    /// alone never touches the mutating probe at all — is directly testable
    /// here by injecting a probe closure that merely records whether it was
    /// called (Task 24 review, round 4 and 5: this injection point had not
    /// landed across two rounds).
    public static func decide(evidence: Evidence, probe: () -> ProbeResult) -> Decision {
        let preliminary = assess(evidence)
        guard preliminary == .needsProbe else {
            return decide(preliminary: preliminary, probe: nil)
        }
        return decide(preliminary: preliminary, probe: probe())
    }
}
