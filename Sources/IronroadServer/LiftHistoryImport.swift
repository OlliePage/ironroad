import Foundation
import HevyKit
import IronroadCore

/// One set within a pre-Ironroad Hevy workout, kept only so the records
/// builder can count it. Plan 2026-09-27, decision D6.
public struct HistoricalSet: Sendable, Equatable {
    public let index: Int
    public let setType: String
    public let weightKilograms: Double?
    public let repetitions: Double?

    public init(index: Int, setType: String, weightKilograms: Double?, repetitions: Double?) {
        self.index = index
        self.setType = setType
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
    }
}

public struct HistoricalExercise: Sendable, Equatable {
    public let index: Int
    public let title: String
    public let templateID: String?
    public let sets: [HistoricalSet]

    public init(index: Int, title: String, templateID: String?, sets: [HistoricalSet]) {
        self.index = index
        self.title = title
        self.templateID = templateID
        self.sets = sets
    }
}

/// A Hevy workout from before Ironroad started watching the account,
/// imported for counting only (decision D6): it never earns XP, never rolls
/// drops and never touches decay.
public struct HistoricalWorkout: Sendable, Equatable {
    public let workoutID: String
    public let endedAt: Date
    public let exercises: [HistoricalExercise]

    public init(workoutID: String, endedAt: Date, exercises: [HistoricalExercise]) throws {
        guard !workoutID.isEmpty,
              workoutID.count <= 256,
              workoutID == workoutID.trimmingCharacters(in: .whitespacesAndNewlines),
              !workoutID.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              endedAt.timeIntervalSince1970.isFinite else {
            throw WorkoutImportError.invalidWorkout
        }
        self.workoutID = workoutID
        self.endedAt = endedAt
        self.exercises = exercises
    }

    public init(_ workout: HevyWorkout) throws {
        guard let id = workout.id, let endedAt = workout.endDate else {
            throw WorkoutImportError.invalidWorkout
        }
        let exercises = (workout.exercises ?? []).enumerated().map { position, exercise -> HistoricalExercise in
            let exerciseIndex = Self.safeIndex(exercise.index) ?? position
            let sets = (exercise.sets ?? []).enumerated().compactMap { setPosition, set -> HistoricalSet? in
                guard Self.isSane(set) else { return nil }
                return HistoricalSet(
                    index: Self.safeIndex(set.index) ?? setPosition,
                    setType: set.type?.rawValue ?? "normal",
                    weightKilograms: set.weightKg,
                    repetitions: set.reps
                )
            }
            return HistoricalExercise(
                index: exerciseIndex,
                title: exercise.title ?? exercise.exerciseTemplateID ?? "Exercise",
                templateID: exercise.exerciseTemplateID,
                sets: sets
            )
        }
        try self.init(workoutID: id, endedAt: endedAt, exercises: exercises)
    }

    /// Every bound a historical set's own numbers must fall within to be
    /// counted at all (review fix ahead of merge, 27 Sep 2026): generous
    /// enough for any real lift, but finite, so nothing downstream can ever
    /// see a value `Int.init(Double)` would trap converting.
    private enum Bounds {
        static let maximumRepetitions = 10_000.0
        static let maximumWeightKilograms = 2_000.0
        static let maximumIndex = Double(Int32.max)
    }

    /// Whether a set's reps, weight and index (when present) are each
    /// finite, non-negative, and within `Bounds` — the set is skipped
    /// outright otherwise, rather than storing a value nothing downstream
    /// validated.
    private static func isSane(_ set: HevySet) -> Bool {
        if let reps = set.reps, !(reps.isFinite && reps >= 0 && reps <= Bounds.maximumRepetitions) {
            return false
        }
        if let weight = set.weightKg, !(weight.isFinite && weight >= 0 && weight <= Bounds.maximumWeightKilograms) {
            return false
        }
        if let index = set.index, !(index.isFinite && index >= 0 && index <= Bounds.maximumIndex) {
            return false
        }
        return true
    }

    /// A finite, non-negative index within `Bounds`, or nil to fall back to
    /// the set or exercise's position in its array — never traps on a
    /// value `Int.init(Double)` cannot represent.
    private static func safeIndex(_ value: Double?) -> Int? {
        guard let value, value.isFinite, value >= 0, value <= Bounds.maximumIndex else { return nil }
        return Int(value)
    }
}

/// Durable scan facts for the counting-only history importer, mirroring
/// `WorkoutImportState`'s shape but with no bootstrap or candidate concept:
/// there is nothing to hand off to scoring.
///
/// The history is scanned more than once (sh-skill-records-resync): a
/// confirming second scan straight after the first, then one a week, so a
/// workout deleted or edited in Hevy stops counting or counts its new sets.
/// `completedAt` is the first scan's completion, which is what the app shows
/// as "complete"; a re-scan never clears it.
public struct LiftHistoryImportState: Sendable, Equatable {
    public var nextPage: Int
    public var pageCount: Int?
    public var startedAt: Date?
    public var completedAt: Date?
    public var lastAttemptAt: Date?
    public var failureCode: String?
    public var workoutsCounted: Int
    /// When the scan now running (or last run) began. A counted workout
    /// copied before this moment has not been seen by the current scan.
    public var scanStartedAt: Date?
    /// Nil while a scan is running.
    public var scanCompletedAt: Date?
    public var scansCompleted: Int

    public init(
        nextPage: Int = 1,
        pageCount: Int? = nil,
        startedAt: Date? = nil,
        completedAt: Date? = nil,
        lastAttemptAt: Date? = nil,
        failureCode: String? = nil,
        workoutsCounted: Int = 0,
        scanStartedAt: Date? = nil,
        scanCompletedAt: Date? = nil,
        scansCompleted: Int = 0
    ) {
        self.nextPage = nextPage
        self.pageCount = pageCount
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.lastAttemptAt = lastAttemptAt
        self.failureCode = failureCode
        self.workoutsCounted = workoutsCounted
        self.scanStartedAt = scanStartedAt
        self.scanCompletedAt = scanCompletedAt
        self.scansCompleted = scansCompleted
    }
}

public enum LiftHistoryImportError: Error, Sendable, Equatable {
    case stalePage
}

public protocol LiftHistoryImportStore: Sendable {
    /// A fresh default row when the user has never been seen.
    func state(for user: UserID) async throws -> LiftHistoryImportState

    /// The moment before which a Hevy workout counts as history (decision
    /// D6): `workout_import_state.connected_at` when present, else the
    /// earliest scored `workout_log.ended_at`, else nil while there is
    /// nothing to anchor a cutoff to yet.
    func cutoff(for user: UserID) async throws -> Date?

    /// Upserts every workout in `workouts` that ended before `cutoff` and is
    /// not already in `workout_log`, removes any counted copy of one that no
    /// longer qualifies (edited past the cutoff, or since scored), then sets
    /// `next_page = page + 1` and `page_count = pageCount`, all in one
    /// transaction. Throws `stalePage` unless `page == state.nextPage`.
    func acceptPage(
        _ workouts: [HistoricalWorkout], page: Int, pageCount: Int, cutoff: Date,
        at date: Date, for user: UserID
    ) async throws -> LiftHistoryImportState

    /// Ends the current scan: counts it, stamps `scanCompletedAt`, and sets
    /// `completedAt` only if no scan had completed before.
    func complete(at date: Date, for user: UserID) async throws

    /// `next_page = 1`, `page_count = NULL`; keeps every already-imported row.
    func restartScan(for user: UserID) async throws

    /// Starts another full scan at `date`, keeping every counted workout
    /// until Hevy itself says it has gone.
    func beginRescan(at date: Date, for user: UserID) async throws

    /// Counted workouts the current scan has not seen, at most `limit`. Paging
    /// by offset can skip a workout when the account changes mid-scan, so
    /// absence from the pages alone never removes anything.
    func unconfirmedWorkouts(limit: Int, for user: UserID) async throws -> [String]

    /// `acceptPage`'s rule for one workout Hevy returned by id: refreshed if it
    /// still qualifies, removed if not. Either way the current scan has seen it.
    func acceptConfirmed(_ workout: HistoricalWorkout, cutoff: Date, at date: Date, for user: UserID) async throws

    /// Removes a counted workout Hevy answered 404 for, with its sets.
    func remove(workoutID: String, for user: UserID) async throws

    /// Marks a counted workout as seen by the current scan without changing
    /// it, for one Hevy answered for but in a form that cannot be read: it
    /// keeps counting as it was rather than holding the scan open forever.
    func keepUnchanged(workoutID: String, at date: Date, for user: UserID) async throws

    func recordFailure(_ code: String, at date: Date, for user: UserID) async throws
}
