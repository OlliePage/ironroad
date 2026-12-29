import Foundation
import HevyKit

/// A directory-backed stand-in for Hevy.
///
/// `ironroad-qa capture` writes fixtures here via `FixtureCodec`; the QA
/// server's `POST /dev/hevy/workouts` and `/dev/hevy/exercise-templates`
/// routes write here directly, as does `PUT /dev/hevy/routines`; and
/// `fetchWorkout` / `refreshExerciseTemplates` / `routineLibrary`
/// below are handed straight to `SQLiteStoreSet` and `ScoringWorkoutProcessor`
/// so the entire scoring pipeline runs unmodified against stashed data — no
/// code downstream of this type is aware it is not talking to Hevy.
///
/// Workouts live at `<directory>/<Constants.workoutsDirectoryName>/<id>.json`
/// and the exercise-template library at
/// `<directory>/<FixtureCodec.exerciseTemplatesFileName>`. The workouts
/// subdirectory exists so an arbitrary, Hevy-assigned workout ID can never
/// collide with the library's fixed file name, and so `reset` and a human
/// `ls` see two things — a library and a folder of workouts — rather than a
/// single flat listing mixing the two.
public struct FixtureStash: Sendable {

    /// Why a `FixtureStash` operation could not be carried out.
    public enum StashError: Error, Equatable, CustomStringConvertible {
        /// No workout is stashed for `id`; `path` is where `store(_:)` would
        /// have written it.
        case missingWorkout(id: String, path: String)
        /// No exercise-template library is stashed; `path` is where
        /// `storeExerciseTemplates(_:)` would have written it.
        case missingExerciseTemplates(path: String)
        /// `store(_:)` was given a workout with no `id`, so there is nothing
        /// to name the file after.
        case workoutHasNoID
        /// A workout ID failed the safety check `store(_:)` and `workout(id:)`
        /// both apply: non-empty, at most `Constants.maximumWorkoutIDBytes`
        /// bytes of UTF-8, no `/` or NUL byte, neither `.` nor `..`, not
        /// itself carrying `FixtureCodec.fileExtension` as its path
        /// extension, and canonical — lowercase and NFC (see
        /// `isCanonicalWorkoutID`).
        case unsafeWorkoutID(String)

        public var description: String {
            switch self {
            case let .missingWorkout(id, path):
                return "No stashed workout \(id) at \(path). Stash it with "
                    + "POST /dev/hevy/workouts before firing the webhook."
            case let .missingExerciseTemplates(path):
                return "No stashed exercise-template library at \(path). Stash "
                    + "one with PUT /dev/hevy/exercise-templates before firing the webhook."
            case .workoutHasNoID:
                return "Cannot stash a workout with no id: there is nothing to name the file after."
            case let .unsafeWorkoutID(id):
                return "\"\(id)\" is not a safe workout id: it must be non-empty, at most the "
                    + "configured byte limit, contain no \"/\" or NUL byte, be neither "
                    + "\".\" nor \"..\", not itself end in .\(FixtureCodec.fileExtension), "
                    + "and be canonical (lowercase, NFC)."
            }
        }
    }

    /// Every constant `FixtureStash` uses, so a caller can retune the
    /// on-disk layout without editing this type.
    public struct Constants: Sendable, Equatable {
        /// The subdirectory workouts are stashed under, distinct from the
        /// exercise-template library's fixed file name at the stash root.
        public var workoutsDirectoryName: String
        /// The longest a workout ID may be, in UTF-8 bytes, before
        /// `store(_:)` and `workout(id:)` refuse it as unsafe.
        public var maximumWorkoutIDBytes: Int

        public init(
            workoutsDirectoryName: String = "workouts",
            maximumWorkoutIDBytes: Int = 256
        ) {
            self.workoutsDirectoryName = workoutsDirectoryName
            self.maximumWorkoutIDBytes = maximumWorkoutIDBytes
        }

        public static let `default` = Constants()
    }

    /// The stash's root directory. Nothing is written here until the first
    /// `store` or `storeExerciseTemplates` call.
    public let directory: URL
    private let constants: Constants

    public init(directory: URL, constants: Constants = .default) {
        self.directory = directory
        self.constants = constants
    }

    private var workoutsDirectory: URL {
        directory.appendingPathComponent(constants.workoutsDirectoryName, isDirectory: true)
    }

    /// A workout ID is safe to use as a file name when it is non-empty, at
    /// most `constants.maximumWorkoutIDBytes` bytes of UTF-8, contains
    /// neither `/` nor a NUL byte, is not `.` or `..`, and does not itself
    /// carry `FixtureCodec.fileExtension` as its path extension — every
    /// value that could otherwise escape `workoutsDirectory` or resolve to
    /// something other than the fixture it names.
    ///
    /// The last check closes a real collision: `FixtureCodec.fixtureURL`
    /// strips a trailing `.json` as a CLI convenience (a caller typing
    /// `send --fixture heavy-legs.json` still reads back `heavy-legs.json`),
    /// so without it the IDs `"w1"` and `"w1.json"` would both resolve to
    /// `workouts/w1.json` — store one, read the other, and get the wrong
    /// workout back with no error. Hevy's own workout IDs are UUIDs and
    /// never trip this, but a human-typed ID reaching `POST
    /// /dev/hevy/workouts` can.
    /// A workout ID must also be *canonical*: lowercase and NFC. The stash is
    /// a directory, and APFS is case-insensitive and normalisation-insensitive,
    /// so `"W1"` and an NFD spelling both resolve to the same file as `"w1"` —
    /// store one, read the other, get the wrong workout with no error.
    ///
    /// The comparison is UTF-8-byte-level, not `String.==`. Verified against
    /// this toolchain: Swift's `String.==` already treats NFC and NFD
    /// spellings as equal (Unicode canonical equivalence), so
    /// `id == id.precomposedStringWithCanonicalMapping` accepts every NFD id
    /// unchanged and defeats the check entirely.
    ///
    /// This lives here rather than at the route because `store(_:)` and
    /// `workout(id:)` are public: enforcing it at one door leaves the
    /// collision reachable through `ironroad-qa capture` and every other
    /// caller.
    static func isCanonicalWorkoutID(_ id: String) -> Bool {
        id.utf8.elementsEqual(id.lowercased().utf8)
            && id.utf8.elementsEqual(id.precomposedStringWithCanonicalMapping.utf8)
    }

    private func validated(workoutID id: String) throws -> String {
        guard !id.isEmpty,
              id.utf8.count <= constants.maximumWorkoutIDBytes,
              !id.utf8.contains(0),
              !id.contains("/"),
              id != ".",
              id != "..",
              (id as NSString).pathExtension != FixtureCodec.fileExtension,
              Self.isCanonicalWorkoutID(id)
        else {
            throw StashError.unsafeWorkoutID(id)
        }
        return id
    }

    /// `FixtureCodec.fixtureURL(named:in:)` is itself throwing, and that is
    /// not merely defensive here: `validated(workoutID:)` above checks
    /// `!id.isEmpty`, not blankness, so a whitespace-only ID (`" "`) is
    /// itself "safe" by that check and reaches this call — it is
    /// `fixtureURL`'s own blank-after-reduction guard, not `validated`,
    /// that actually rejects it. (Confirmed: `store(HevyWorkout(id: " "))`
    /// throws a `FixtureCodecError`, propagated through this method's
    /// `throws`, rather than succeeding.)
    ///
    /// `checkReservedName: false`, because that guard does not apply to
    /// this call at all, not merely never fire in practice: the
    /// exercise-template library lives at `directory/exerciseTemplatesFileName`
    /// (the stash root, via `exerciseTemplatesURL(in:)`), while every
    /// workout fixture this method addresses lives one level down, inside
    /// `workoutsDirectory` — the two can never collide for any workout ID,
    /// by construction, so leaving the guard enabled here would only ever
    /// produce a false rejection. (Confirmed:
    /// `store(HevyWorkout(id: "exercise-templates"))` must succeed.)
    private func workoutURL(id: String) throws -> URL {
        try FixtureCodec.fixtureURL(named: id, in: workoutsDirectory, checkReservedName: false)
    }

    /// Stashes `workout`, replacing any file already stashed under the same
    /// ID. Throws `.workoutHasNoID` when `workout.id` is nil and
    /// `.unsafeWorkoutID` when it fails `validated(workoutID:)`.
    @discardableResult
    public func store(_ workout: HevyWorkout) throws -> URL {
        guard let id = workout.id else {
            throw StashError.workoutHasNoID
        }
        let safeID = try validated(workoutID: id)
        try FileManager.default.createDirectory(
            at: workoutsDirectory,
            withIntermediateDirectories: true
        )
        let url = try workoutURL(id: safeID)
        let data = try FixtureCodec.encode(workout)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Reads back a workout stashed by `store(_:)`. Throws
    /// `.unsafeWorkoutID` for the same IDs `store(_:)` would refuse, and
    /// `.missingWorkout` when no file is stashed for a safe `id`.
    public func workout(id: String) throws -> HevyWorkout {
        let safeID = try validated(workoutID: id)
        let url = try workoutURL(id: safeID)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw StashError.missingWorkout(id: id, path: url.path)
        }
        let data = try Data(contentsOf: url)
        return try FixtureCodec.decodeWorkout(data)
    }

    /// Stashes the routines and their folders, replacing any already stashed.
    @discardableResult
    public func storeRoutines(_ routines: RoutineFixture) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = FixtureCodec.routinesURL(in: directory)
        try FixtureCodec.encode(routines).write(to: url, options: .atomic)
        return url
    }

    /// The stashed routines. Until some are stashed there are none, and the
    /// forecast can only plan a past session again.
    @Sendable public func routineLibrary(fetchedAt date: Date) async throws -> HevyRoutineLibrary {
        let url = FixtureCodec.routinesURL(in: directory)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return HevyRoutineLibrary(routines: [], folders: [], fetchedAt: date)
        }
        let stashed = try FixtureCodec.decodeRoutines(Data(contentsOf: url))
        return HevyRoutineLibrary(routines: stashed.routines, folders: stashed.folders, fetchedAt: date)
    }

    /// The discovery source used by the QA composition. ID ordering is
    /// deliberate: the production API promises no chronological page order.
    public func workouts(page: Int, pageSize: Int) throws -> HevyPage<HevyWorkout> {
        guard page > 0, (1...10).contains(pageSize) else {
            throw HevyError.badRequest(status: 400, body: "Invalid fixture page")
        }
        guard FileManager.default.fileExists(atPath: workoutsDirectory.path) else {
            return HevyPage(page: page, pageCount: 0, items: [])
        }
        let files = try FileManager.default.contentsOfDirectory(
            at: workoutsDirectory, includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == FixtureCodec.fileExtension }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let pageCount = files.count / pageSize + (files.count % pageSize == 0 ? 0 : 1)
        guard page <= pageCount else {
            return HevyPage(page: page, pageCount: pageCount, items: [])
        }
        let start = (page - 1) * pageSize
        let items = try files[start..<min(start + pageSize, files.count)].map {
            try FixtureCodec.decodeWorkout(Data(contentsOf: $0))
        }
        return HevyPage(page: page, pageCount: pageCount, items: items)
    }

    /// Stashes the account's exercise-template library, replacing any
    /// library already stashed.
    @discardableResult
    public func storeExerciseTemplates(_ templates: [HevyExerciseTemplate]) throws -> URL {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let url = FixtureCodec.exerciseTemplatesURL(in: directory)
        let data = try FixtureCodec.encode(templates)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Reads back the library stashed by `storeExerciseTemplates(_:)`.
    /// Throws `.missingExerciseTemplates` when none is stashed.
    public func exerciseTemplates() throws -> [HevyExerciseTemplate] {
        let url = FixtureCodec.exerciseTemplatesURL(in: directory)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw StashError.missingExerciseTemplates(path: url.path)
        }
        let data = try Data(contentsOf: url)
        return try FixtureCodec.decodeExerciseTemplates(data)
    }

    /// One of the two closures the QA server hands to `SQLiteStoreSet` and
    /// `ServerComposition`, so the whole scoring pipeline runs against
    /// stashed data with no code downstream aware it is not talking to
    /// Hevy. Wraps `workout(id:)`.
    public var fetchWorkout: @Sendable (String) async throws -> HevyWorkout {
        { id in try self.workout(id: id) }
    }

    /// The other of the two closures described on `fetchWorkout`. Wraps
    /// `exerciseTemplates()`.
    public var refreshExerciseTemplates: @Sendable () async throws -> [HevyExerciseTemplate] {
        { try self.exerciseTemplates() }
    }
}
