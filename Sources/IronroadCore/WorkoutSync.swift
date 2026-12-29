import Foundation

/// Upstream source discovery and durable ingest progress. A successful phone
/// read is deliberately not represented as a successful source check here.
public struct WorkoutSyncPayload: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public enum FailureCode: String, Codable, Sendable {
        case sourceUnavailable = "source_unavailable"
        case invalidSourceResponse = "invalid_source_response"
        case handoffFailed = "handoff_failed"

        public var message: String {
            switch self {
            case .sourceUnavailable: "Hevy could not be checked. Ironroad will retry."
            case .invalidSourceResponse: "Hevy returned an incomplete workout list. Ironroad will retry."
            case .handoffFailed: "A discovered workout is waiting to be processed. Ironroad will retry."
            }
        }
    }

    public let schemaVersion: Int
    public let configured: Bool
    public let connectedAt: Date?
    public let bootstrapCompletedAt: Date?
    public let bootstrapWorkoutID: String?
    public let lastSourceContactAt: Date?
    public let lastCompletedSourceCheckAt: Date?
    public let lastSuccessfulImportAt: Date?
    public let queuedCount: Int
    public let processingCount: Int
    public let failedCount: Int
    public let scanPending: Bool
    public private(set) var failureCode: FailureCode?
    /// Raw so future policies never prevent older clients decoding sync status.
    public private(set) var workoutXPFinalizationPolicy: String?
    public private(set) var workoutXPPolicy: WorkoutXPPolicyPayload?

    public var liveWorkoutXPPolicy: WorkoutXPPolicyPayload? {
        workoutXPPolicy.flatMap { $0.isValid ? $0 : nil }
    }

    public var liveWorkoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy? {
        liveWorkoutXPPolicy?.finalizationPolicy
            ?? workoutXPFinalizationPolicy.flatMap(WorkoutXPFinalizationPolicy.init(rawValue:))
    }

    public func withLivePolicy(_ policy: WorkoutXPFinalizationPolicy) -> Self {
        var payload = self
        payload.workoutXPFinalizationPolicy = policy.rawValue
        payload.workoutXPPolicy = .published(policy: policy)
        return payload
    }

    /// The same, except that Hevy cannot be read for this reason.
    public func failing(with failureCode: FailureCode) -> Self {
        var payload = self
        payload.failureCode = failureCode
        return payload
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, configured, connectedAt, bootstrapCompletedAt, bootstrapWorkoutID, lastSourceContactAt, lastCompletedSourceCheckAt, lastSuccessfulImportAt, queuedCount, processingCount, failedCount, scanPending, failureCode, workoutXPFinalizationPolicy, workoutXPPolicy
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        configured = try container.decode(Bool.self, forKey: .configured)
        connectedAt = try container.decodeIfPresent(Date.self, forKey: .connectedAt)
        bootstrapCompletedAt = try container.decodeIfPresent(Date.self, forKey: .bootstrapCompletedAt)
        bootstrapWorkoutID = try container.decodeIfPresent(String.self, forKey: .bootstrapWorkoutID)
        lastSourceContactAt = try container.decodeIfPresent(Date.self, forKey: .lastSourceContactAt)
        lastCompletedSourceCheckAt = try container.decodeIfPresent(Date.self, forKey: .lastCompletedSourceCheckAt)
        lastSuccessfulImportAt = try container.decodeIfPresent(Date.self, forKey: .lastSuccessfulImportAt)
        queuedCount = try container.decode(Int.self, forKey: .queuedCount)
        processingCount = try container.decode(Int.self, forKey: .processingCount)
        failedCount = try container.decode(Int.self, forKey: .failedCount)
        scanPending = try container.decode(Bool.self, forKey: .scanPending)
        failureCode = try container.decodeIfPresent(FailureCode.self, forKey: .failureCode)
        workoutXPFinalizationPolicy = try container.decodeIfPresent(String.self, forKey: .workoutXPFinalizationPolicy)
        // Optional extension: malformed future tables must not discard sync status.
        workoutXPPolicy = try? container.decodeIfPresent(WorkoutXPPolicyPayload.self, forKey: .workoutXPPolicy)
    }

    public init(
        configured: Bool,
        connectedAt: Date? = nil,
        bootstrapCompletedAt: Date? = nil,
        bootstrapWorkoutID: String? = nil,
        lastSourceContactAt: Date? = nil,
        lastCompletedSourceCheckAt: Date? = nil,
        lastSuccessfulImportAt: Date? = nil,
        queuedCount: Int = 0,
        processingCount: Int = 0,
        failedCount: Int = 0,
        scanPending: Bool = false,
        failureCode: FailureCode? = nil,
        workoutXPFinalizationPolicy: String? = nil
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.configured = configured
        self.connectedAt = connectedAt
        self.bootstrapCompletedAt = bootstrapCompletedAt
        self.bootstrapWorkoutID = bootstrapWorkoutID
        self.lastSourceContactAt = lastSourceContactAt
        self.lastCompletedSourceCheckAt = lastCompletedSourceCheckAt
        self.lastSuccessfulImportAt = lastSuccessfulImportAt
        self.queuedCount = queuedCount
        self.processingCount = processingCount
        self.failedCount = failedCount
        self.scanPending = scanPending
        self.failureCode = failureCode
        self.workoutXPFinalizationPolicy = workoutXPFinalizationPolicy
        self.workoutXPPolicy = nil
    }
}
