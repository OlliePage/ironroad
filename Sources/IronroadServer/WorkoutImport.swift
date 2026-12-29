import Foundation
import HevyKit
import IronroadCore

public struct WorkoutImportConstants: Sendable, Equatable {
    public static let minimumIntervalSeconds = 30
    public static let maximumIntervalSeconds = 86_400
    public let intervalSeconds: TimeInterval
    public let bootstrapLookbackSeconds: TimeInterval
    public let pageSize: Int
    public let maximumPagesPerPass: Int
    public let maximumSourceJobsInFlight: Int
    /// Between the passes of a player's first look at their Hevy, which cannot
    /// score their last session until it has read every page twice. Somebody who
    /// has just come in is waiting for it.
    public let firstLookPauseSeconds: TimeInterval
    /// How many passes in a row go on that soon. A list that never holds still
    /// is then looked at as often as any other.
    public let firstLookPasses: Int

    public init(
        intervalSeconds: TimeInterval = 5 * 60,
        bootstrapLookbackSeconds: TimeInterval = 14 * 24 * 60 * 60,
        pageSize: Int = 10,
        maximumPagesPerPass: Int = 20,
        maximumSourceJobsInFlight: Int = 4,
        firstLookPauseSeconds: TimeInterval = 5,
        firstLookPasses: Int = 30
    ) {
        precondition(intervalSeconds.isFinite && intervalSeconds > 0)
        precondition(bootstrapLookbackSeconds.isFinite && bootstrapLookbackSeconds > 0)
        precondition((1...10).contains(pageSize))
        precondition(maximumPagesPerPass > 0 && maximumSourceJobsInFlight > 0)
        precondition(firstLookPauseSeconds.isFinite && firstLookPauseSeconds > 0 && firstLookPasses >= 0)
        self.intervalSeconds = intervalSeconds
        self.bootstrapLookbackSeconds = bootstrapLookbackSeconds
        self.pageSize = pageSize
        self.maximumPagesPerPass = maximumPagesPerPass
        self.maximumSourceJobsInFlight = maximumSourceJobsInFlight
        self.firstLookPauseSeconds = firstLookPauseSeconds
        self.firstLookPasses = firstLookPasses
    }

    public static let `default` = Self()
}

public enum WorkoutImportError: Error, Sendable, Equatable {
    case invalidSourcePage
    case invalidWorkout
    case connectionMissing
    case stalePage
    case staleBootstrap
    case invalidStoredState
    case injectedPageFailure
    case handoffFailed
}

/// The only source facts discovery needs. Scoring fetches the canonical workout
/// through its existing processor and owns all adaptation/formula decisions.
public struct DiscoveredWorkout: Codable, Sendable, Equatable {
    public let workoutID: String
    public let endedAt: Date

    public init(workoutID: String, endedAt: Date) throws {
        guard !workoutID.isEmpty,
              workoutID.count <= 256,
              workoutID == workoutID.trimmingCharacters(in: .whitespacesAndNewlines),
              !workoutID.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              endedAt.timeIntervalSince1970.isFinite else {
            throw WorkoutImportError.invalidWorkout
        }
        self.workoutID = workoutID
        self.endedAt = endedAt
    }

    public init(_ workout: HevyWorkout) throws {
        guard let id = workout.id, let endedAt = workout.endDate else {
            throw WorkoutImportError.invalidWorkout
        }
        try self.init(workoutID: id, endedAt: endedAt)
    }

    public static func ordered(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.endedAt == rhs.endedAt
            ? lhs.workoutID < rhs.workoutID : lhs.endedAt < rhs.endedAt
    }
}

/// Durable scan facts; neither a submitted queue row nor a validated bootstrap
/// candidate means XP has been awarded.
public struct WorkoutImportState: Sendable, Equatable {
    public var connectedAt: Date
    public var bootstrapCompletedAt: Date?
    public var bootstrapWorkoutID: String?
    public var candidate: DiscoveredWorkout?
    public var nextPage: Int
    public var scanFingerprint: String?
    public var previousBootstrapFingerprint: String?
    public var bootstrapReady: Bool
    public var lastSourceContactAt: Date?
    public var lastCompletedSourceCheckAt: Date?
    public var failureCode: WorkoutSyncPayload.FailureCode?

    public init(
        connectedAt: Date,
        bootstrapCompletedAt: Date? = nil,
        bootstrapWorkoutID: String? = nil,
        candidate: DiscoveredWorkout? = nil,
        nextPage: Int = 1,
        scanFingerprint: String? = nil,
        previousBootstrapFingerprint: String? = nil,
        bootstrapReady: Bool = false,
        lastSourceContactAt: Date? = nil,
        lastCompletedSourceCheckAt: Date? = nil,
        failureCode: WorkoutSyncPayload.FailureCode? = nil
    ) {
        self.connectedAt = connectedAt
        self.bootstrapCompletedAt = bootstrapCompletedAt
        self.bootstrapWorkoutID = bootstrapWorkoutID
        self.candidate = candidate
        self.nextPage = nextPage
        self.scanFingerprint = scanFingerprint
        self.previousBootstrapFingerprint = previousBootstrapFingerprint
        self.bootstrapReady = bootstrapReady
        self.lastSourceContactAt = lastSourceContactAt
        self.lastCompletedSourceCheckAt = lastCompletedSourceCheckAt
        self.failureCode = failureCode
    }
}

public protocol WorkoutImportStore: Sendable {
    func connect(at date: Date, for user: UserID) async throws -> WorkoutImportState
    func state(for user: UserID) async throws -> WorkoutImportState?

    /// Atomically records discoveries and the scan checkpoint. Head-only reads
    /// keep ongoing arrivals prompt without advancing a deeper scan's cursor.
    func acceptPage(
        _ workouts: [DiscoveredWorkout], page: Int, pageCount: Int,
        advancing: Bool, observedAt: Date, for user: UserID
    ) async throws -> WorkoutImportState

    /// Requires two matching completed observed scans, then a fresh canonical
    /// read of their candidate. This is not a claim that the upstream API offers
    /// an atomic snapshot under arbitrary concurrent source changes.
    func completeBootstrap(
        candidate: DiscoveredWorkout?, fingerprint: String, at date: Date,
        for user: UserID
    ) async throws -> WorkoutImportState
    func restartBootstrap(for user: UserID) async throws
    func restartScan(for user: UserID) async throws
    func pending(limit: Int, for user: UserID) async throws -> [DiscoveredWorkout]
    func markSubmitted(workoutID: String, at date: Date, for user: UserID) async throws
    func recordFailure(_ failure: WorkoutSyncPayload.FailureCode, for user: UserID) async throws
    func status(configured: Bool, for user: UserID) async throws -> WorkoutSyncPayload
}
