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

    /// Why `reset` refuses to operate on a data directory at all — the
    /// defence against a `QA_DATA_DIR` that resolves to the wrong tree (the
    /// repository root, a home directory, `/`). Refusing before any deletion
    /// runs is what keeps a misresolved directory from having `reset` delete
    /// whichever of the six recognised names happens to already exist there,
    /// for reasons that have nothing to do with this rig.
    public enum RefusalReason: Equatable, Sendable, CustomStringConvertible {
        /// `path` contains at least one entry (`entries`, sorted, never
        /// empty) this type does not recognise as belonging to a QA data
        /// directory.
        case unrecognisedEntries(path: String, entries: [String])

        public var description: String {
            switch self {
            case let .unrecognisedEntries(path, entries):
                return "\(path) does not look like a QA data directory — besides the entries "
                    + "reset knows about, it also contains \(entries.joined(separator: ", ")). "
                    + "Refusing to touch it. Check QA_DATA_DIR."
            }
        }
    }

    /// Every name, relative to the data directory, `reset` is permitted to
    /// delete: the SQLite database and its two auxiliary journal files, the
    /// clock's persisted state, the fixture stash, and the webhook archive.
    ///
    /// Derived from `serverDefaults` — `QAServerConfiguration.Defaults`,
    /// which the QA server itself reads these same six names from — rather
    /// than re-declaring them as separate literals here. Restating them would
    /// let this list silently drift from the names the server actually
    /// writes to, which is precisely the "reset deletes the wrong (stale)
    /// name while the server uses a new one" failure this rig's own lessons
    /// warn about for exactly this shape of duplication.
    ///
    /// Deliberately excludes `qa.env`: `reset` never deletes it, only
    /// sometimes writes it — see `recognisedEntries` and `ResetCommand`.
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
            serverDefaults.archiveDirectoryName
        ]
    }

    /// Every name `refusalReason(for:)` accepts finding inside a QA data
    /// directory: the deletion targets above, plus `qa.env` itself.
    public static func recognisedEntries(
        serverDefaults: QAServerConfiguration.Defaults = .default,
        constants: Constants = .default
    ) -> Set<String> {
        Set(deletionTargets(serverDefaults: serverDefaults, constants: constants) + [serverDefaults.environmentFileName])
    }

    /// Whether `dataDirectory` is safe for `reset` to touch — either it does
    /// not exist yet (nothing to refuse; a fresh install has no `qa/data` at
    /// all), or it exists and every one of its top-level entries is
    /// recognised (see `recognisedEntries`). Anything else is refused: a
    /// repository root, a home directory or `/` all contain files this type
    /// has never heard of, while a genuine QA data directory — by
    /// construction, since only this rig ever writes to it — never does.
    ///
    /// `entries` is injected the same way `QAServerConfiguration.fromEnvironment`
    /// injects `fileExists`, so this stays a pure function a test can drive
    /// without touching a real filesystem: `nil` means "the directory does
    /// not exist" (or could not be read — treated the same way, since
    /// `reset`'s own deletion loop below would equally find nothing there to
    /// remove), and an array means "these are its top-level entries",
    /// however many or few.
    public static func refusalReason(
        for dataDirectory: URL,
        serverDefaults: QAServerConfiguration.Defaults = .default,
        constants: Constants = .default,
        entries: (URL) -> [String]?
    ) -> RefusalReason? {
        guard let contents = entries(dataDirectory) else {
            return nil
        }

        let recognised = recognisedEntries(serverDefaults: serverDefaults, constants: constants)
        let unrecognised = contents.filter { !recognised.contains($0) }.sorted()
        guard unrecognised.isEmpty else {
            return .unrecognisedEntries(path: dataDirectory.path, entries: unrecognised)
        }
        return nil
    }
}
