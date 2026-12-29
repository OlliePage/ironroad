import Foundation

/// The pure decision logic behind `ironroad-qa reset` — which names under a
/// data directory `reset` may delete, and whether a given directory even
/// looks like a QA data directory in the first place. `ResetCommand` (in the
/// untested `ironroad-qa` executable) owns everything this type is not:
/// the actual `FileManager` calls, printing what happened, and exit codes.
///
/// This split exists because "what is safe to delete" is a decision, and
/// this rig's own history is that a decision left untested inside an
/// untested executable is exactly where a real defect survives to review
/// unnoticed — the same reasoning that moved `QAClockCommandOutcome`'s
/// status→message mapping out of `ClockCommands` in Task 20. `reset` is also
/// the one command in this rig that deletes anything at all, so the cost of
/// this specific decision being wrong is strictly higher than any other
/// command's.
public enum QAResetPlan {

    /// The two SQLite auxiliary suffixes this type appends to
    /// `serverDefaults.databaseFileName`, so a caller can retune them without
    /// editing this type — the "every constant is configurable" rule applied
    /// even to a two-character string.
    public struct Constants: Sendable, Equatable {
        public var writeAheadLogSuffix: String
        public var sharedMemorySuffix: String

        public init(writeAheadLogSuffix: String = "-wal", sharedMemorySuffix: String = "-shm") {
            self.writeAheadLogSuffix = writeAheadLogSuffix
            self.sharedMemorySuffix = sharedMemorySuffix
        }

        public static let `default` = Constants()
    }

    /// What a caller found when it looked at a candidate data directory —
    /// injected by `refusalReason(for:listing:)` exactly the way
    /// `QAServerConfiguration.fromEnvironment` injects `fileExists`, so this
    /// stays a pure function a test can drive without touching a real
    /// filesystem.
    ///
    /// Deliberately three cases, not `[String]?`: collapsing "does not
    /// exist" and "exists but could not be listed" into one `nil` let a
    /// permissions failure sail through as if the directory were freshly
    /// absent (Task 24 review, Important 3 — reproduced live at mode
    /// `0311`, where `contentsOfDirectory` fails but the directory
    /// genuinely exists and had real, unrelated files inside it).
    public enum DirectoryListing: Equatable, Sendable {
        /// Nothing exists at this path — a fresh install, or a `QA_DATA_DIR`
        /// that has never been used. Always safe.
        case doesNotExist
        /// A directory exists here, and these are its top-level entry
        /// names, however many or few — including zero.
        case entries([String])
        /// Something exists at this path, but its contents could not be
        /// established — it is not a directory at all, or it is one this
        /// process cannot list (an unreadable permission mode, most
        /// concretely). Never treated as safe: `reset` cannot confirm
        /// *anything* about a path it cannot inspect, and "could not tell"
        /// is not the same fact as "confirmed empty" or "confirmed a QA
        /// data directory".
        case unreadable
    }

    /// Why `reset` refuses to operate on a data directory at all — the
    /// defence against a `QA_DATA_DIR` that resolves to the wrong tree (the
    /// repository root, a home directory, `/`). Refusing before any deletion
    /// runs is what keeps a misresolved directory from having `reset` delete
    /// whichever of the recognised names happens to already exist there,
    /// for reasons that have nothing to do with this rig.
    public enum RefusalReason: Equatable, Sendable, CustomStringConvertible {
        /// `path` contains at least one entry (`entries`, sorted, never
        /// empty) this type does not recognise as belonging to a QA data
        /// directory.
        case unrecognisedEntries(path: String, entries: [String])
        /// `path` is non-empty and every entry in it is individually
        /// recognised (see `recognisedEntries`), but none of `requiredAny`
        /// (sorted) — the names that actually *prove* this is a QA data
        /// directory rather than merely a coincidental collection of
        /// generic ones — is present.
        ///
        /// Exists because an allowlist alone is not enough: `stash` and
        /// `clock.json` are generic names a misconfigured `QA_DATA_DIR`
        /// could plausibly collide with by accident (a scratch directory
        /// someone else created with a `stash/` subdirectory of their own,
        /// say), and an allowlist that only ever refuses what it does
        /// *not* recognise accepts that collision — and everything inside
        /// it — without complaint (Task 24 review, Critical 2, reproduced
        /// live: a directory containing only a folder named `stash` had
        /// its entire contents removed).
        case missingIdentityMarker(path: String, requiredAny: [String])
        /// `path` exists but this type could not establish its contents at
        /// all (see `DirectoryListing.unreadable`) — refused because
        /// "could not tell" must never be read as "confirmed safe".
        case directoryUnreadable(path: String)

        public var description: String {
            switch self {
            case let .unrecognisedEntries(path, entries):
                return "\(path) does not look like a QA data directory — besides the entries "
                    + "reset knows about, it also contains \(entries.joined(separator: ", ")). "
                    + "Refusing to touch it. Check QA_DATA_DIR."
            case let .missingIdentityMarker(path, requiredAny):
                return "\(path) contains only names reset recognises, but none that actually "
                    + "prove it is a QA data directory (expected at least one of "
                    + "\(requiredAny.joined(separator: ", "))). Refusing to touch it. Check QA_DATA_DIR."
            case let .directoryUnreadable(path):
                return "\(path) exists, but reset could not read its contents, so it cannot "
                    + "confirm this is a QA data directory. Refusing to touch it. Check "
                    + "permissions and QA_DATA_DIR."
            }
        }
    }

    /// Every name, relative to the data directory, `reset` is permitted to
    /// delete: the SQLite database and its two auxiliary journal files, the
    /// clock's persisted state, the fixture stash, the webhook archive, and
    /// the server's own pidfile.
    ///
    /// Derived from `serverDefaults` — `QAServerConfiguration.Defaults`,
    /// which the QA server itself reads these same names from — rather
    /// than re-declaring them as separate literals here. Restating them would
    /// let this list silently drift from the names the server actually
    /// writes to, which is precisely the "reset deletes the wrong (stale)
    /// name while the server uses a new one" failure this rig's own lessons
    /// warn about for exactly this shape of duplication.
    ///
    /// Deliberately excludes `qa.env`: `reset` never deletes it, only
    /// sometimes writes it — see `recognisedEntries` and `ResetCommand`.
    ///
    /// Includes `server.pid`: by the time `reset`'s deletion loop runs, it
    /// has already refused outright if `server.pid` directly names a still-
    /// live process (`ResetCommand`'s own cheap, read-only insurance check,
    /// Task 24 fix round H4) and separately if `QADatabaseLock`'s
    /// authoritative probe finds the database itself held open —
    /// `QADatabaseLock` remains the sole gate that can actually permit
    /// deletion; the pidfile check can only ever refuse, never vouch for
    /// safety. So any `server.pid` that survives to this loop was not
    /// corroborated as live by either check — most often a stale file left
    /// by an unclean shutdown — and is safe to clear along with everything
    /// else, leaving a freshly reset directory with no leftover pidfile for
    /// the next boot to have to treat as stale again.
    public static func deletionTargets(
        serverDefaults: QAServerConfiguration.Defaults = .default,
        constants: Constants = .default
    ) -> [String] {
        [
            serverDefaults.databaseFileName,
            serverDefaults.databaseFileName + constants.writeAheadLogSuffix,
            serverDefaults.databaseFileName + constants.sharedMemorySuffix,
            serverDefaults.clockFileName,
            serverDefaults.stashDirectoryName,
            serverDefaults.archiveDirectoryName,
            serverDefaults.pidFileName
        ]
    }

    /// Every name `refusalReason(for:listing:)` accepts finding inside a QA
    /// data directory: the deletion targets above, plus `qa.env` itself.
    ///
    /// Membership here is necessary but not sufficient for `reset` to touch
    /// a non-empty directory — see `identityMarkerNames` for the
    /// additional, positive requirement `refusalReason` also applies.
    public static func recognisedEntries(
        serverDefaults: QAServerConfiguration.Defaults = .default,
        constants: Constants = .default
    ) -> Set<String> {
        Set(deletionTargets(serverDefaults: serverDefaults, constants: constants) + [serverDefaults.environmentFileName])
    }

    /// The names whose presence alone is good evidence that a directory is a
    /// genuine QA data directory, rather than merely a coincidental
    /// collection of generic ones: `qa.sqlite` and `qa.env`. Both are
    /// distinctive enough — unlike `stash` or `clock.json` — that a
    /// directory containing either was almost certainly created by this
    /// rig. `refusalReason(for:listing:)` requires at least one of these to
    /// be present before it will let `reset` touch a *non-empty* directory
    /// at all, on top of the plain allowlist `recognisedEntries` provides.
    public static func identityMarkerNames(
        serverDefaults: QAServerConfiguration.Defaults = .default
    ) -> Set<String> {
        [serverDefaults.databaseFileName, serverDefaults.environmentFileName]
    }

    /// Whether `dataDirectory` is safe for `reset` to touch.
    ///
    /// - A directory that does not exist yet is always safe (a fresh
    ///   install has no `tools/qa/data` at all, and there is nothing to lose).
    /// - An existing directory is refused outright if it contains anything
    ///   `recognisedEntries` does not know about — a repository root, a
    ///   home directory or `/` all contain files this type has never heard
    ///   of.
    /// - An existing, **non-empty** directory containing *only* recognised
    ///   names is still refused unless at least one `identityMarkerNames`
    ///   entry is present — an allowlist alone cannot rule out a directory
    ///   that merely happens to share a generic name (`stash`, `clock.json`)
    ///   with something this rig did not create (Critical 2 above).
    /// - A directory whose contents could not be established at all
    ///   (`DirectoryListing.unreadable`) is refused: "could not tell" is
    ///   never read as "confirmed safe" (Important 3 above).
    /// - A genuinely empty existing directory is accepted: there is nothing
    ///   in it to lose either way, the same as the nonexistent case.
    public static func refusalReason(
        for dataDirectory: URL,
        serverDefaults: QAServerConfiguration.Defaults = .default,
        constants: Constants = .default,
        listing: (URL) -> DirectoryListing
    ) -> RefusalReason? {
        let contents: [String]
        switch listing(dataDirectory) {
        case .doesNotExist:
            return nil
        case .unreadable:
            return .directoryUnreadable(path: dataDirectory.path)
        case .entries(let found):
            contents = found
        }

        let recognised = recognisedEntries(serverDefaults: serverDefaults, constants: constants)
        let unrecognised = contents.filter { !recognised.contains($0) }.sorted()
        guard unrecognised.isEmpty else {
            return .unrecognisedEntries(path: dataDirectory.path, entries: unrecognised)
        }

        guard !contents.isEmpty else {
            return nil
        }

        let identityMarkers = identityMarkerNames(serverDefaults: serverDefaults)
        guard contents.contains(where: { identityMarkers.contains($0) }) else {
            return .missingIdentityMarker(path: dataDirectory.path, requiredAny: identityMarkers.sorted())
        }

        return nil
    }
}
