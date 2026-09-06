import Foundation

// Models for the Hevy public API (https://api.hevyapp.com).
//
// Two decoding rules apply throughout, both learned from the published schema
// rather than assumed:
//
// 1. Almost nothing is marked required. Every field is optional so that a
//    single unexpected null never fails a whole workout decode. Loud failure
//    is reserved for transport and auth errors, where it is actionable — see
//    HevyError. A workout that silently fails to parse is the worst outcome,
//    because XP is append-only and a skipped session is never revisited.
//
// 2. Numeric fields are `integer` in request schemas but `number` in response
//    schemas. Everything read back is therefore Double.

// MARK: - Workout

public struct HevyWorkout: Codable, Sendable, Equatable {
    public let id: String?
    public let title: String?
    public let routineID: String?
    public let description: String?
    public let startTime: String?
    public let endTime: String?
    public let updatedAt: String?
    public let createdAt: String?
    public let exercises: [HevyExercise]?

    enum CodingKeys: String, CodingKey {
        case id, title, description, exercises
        case routineID = "routine_id"
        case startTime = "start_time"
        case endTime = "end_time"
        case updatedAt = "updated_at"
        case createdAt = "created_at"
    }

    public var startDate: Date? { HevyTimestamp.parse(startTime) }
    public var endDate: Date? { HevyTimestamp.parse(endTime) }

    public init(
        id: String? = nil,
        title: String? = nil,
        routineID: String? = nil,
        description: String? = nil,
        startTime: String? = nil,
        endTime: String? = nil,
        updatedAt: String? = nil,
        createdAt: String? = nil,
        exercises: [HevyExercise]? = nil
    ) {
        self.id = id
        self.title = title
        self.routineID = routineID
        self.description = description
        self.startTime = startTime
        self.endTime = endTime
        self.updatedAt = updatedAt
        self.createdAt = createdAt
        self.exercises = exercises
    }
}

public struct HevyExercise: Codable, Sendable, Equatable {
    public let index: Double?
    public let title: String?
    public let notes: String?
    public let exerciseTemplateID: String?
    /// Superset identifier. The public name retains the plural spelling used
    /// by earlier builds for source compatibility; real responses use the
    /// singular `superset_id` key.
    public let supersetsID: Double?
    /// Canonically named view of `supersetsID` for new call sites.
    public var supersetID: Double? { supersetsID }
    public let sets: [HevySet]?

    private enum CodingKeys: String, CodingKey {
        case index, title, notes, sets
        case exerciseTemplateID = "exercise_template_id"
        case supersetID = "superset_id"
        case legacySupersetsID = "supersets_id"
    }

    public init(
        index: Double? = nil,
        title: String? = nil,
        notes: String? = nil,
        exerciseTemplateID: String? = nil,
        supersetsID: Double? = nil,
        sets: [HevySet]? = nil
    ) {
        self.index = index
        self.title = title
        self.notes = notes
        self.exerciseTemplateID = exerciseTemplateID
        self.supersetsID = supersetsID
        self.sets = sets
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.index = try container.decodeIfPresent(Double.self, forKey: .index)
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        self.notes = try container.decodeIfPresent(String.self, forKey: .notes)
        self.exerciseTemplateID = try container.decodeIfPresent(
            String.self,
            forKey: .exerciseTemplateID
        )

        let observed = try container.decodeIfPresent(Double.self, forKey: .supersetID)
        let legacy = try container.decodeIfPresent(Double.self, forKey: .legacySupersetsID)
        // Prefer the real observed key if a transitional payload carries both.
        self.supersetsID = observed ?? legacy
        self.sets = try container.decodeIfPresent([HevySet].self, forKey: .sets)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(index, forKey: .index)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encodeIfPresent(exerciseTemplateID, forKey: .exerciseTemplateID)
        try container.encodeIfPresent(supersetsID, forKey: .supersetID)
        try container.encodeIfPresent(sets, forKey: .sets)
    }
}

public struct HevySet: Codable, Sendable, Equatable {
    public let index: Double?
    public let type: HevySetType?
    public let weightKg: Double?
    public let reps: Double?
    public let distanceMeters: Double?
    public let durationSeconds: Double?
    public let rpe: Double?
    public let customMetric: Double?

    enum CodingKeys: String, CodingKey {
        case index, type, reps, rpe
        case weightKg = "weight_kg"
        case distanceMeters = "distance_meters"
        case durationSeconds = "duration_seconds"
        case customMetric = "custom_metric"
    }

    public init(
        index: Double? = nil,
        type: HevySetType? = nil,
        weightKg: Double? = nil,
        reps: Double? = nil,
        distanceMeters: Double? = nil,
        durationSeconds: Double? = nil,
        rpe: Double? = nil,
        customMetric: Double? = nil
    ) {
        self.index = index
        self.type = type
        self.weightKg = weightKg
        self.reps = reps
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.rpe = rpe
        self.customMetric = customMetric
    }
}

/// The four documented set types, plus a lenient case for anything Hevy adds
/// later. Response schemas declare no enum, so a closed Swift enum would crash
/// the moment a new type ships. `unknown` carries the raw string so the XP
/// engine can refuse to score it rather than guessing.
public enum HevySetType: Sendable, Equatable, Hashable, Codable {
    case normal
    case warmup
    case dropset
    case failure
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "normal": self = .normal
        case "warmup": self = .warmup
        case "dropset": self = .dropset
        case "failure": self = .failure
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .normal: "normal"
        case .warmup: "warmup"
        case .dropset: "dropset"
        case .failure: "failure"
        case .unknown(let raw): raw
        }
    }

    /// True for any type this codebase has never been calibrated against.
    public var isRecognised: Bool {
        if case .unknown = self { return false }
        return true
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

// MARK: - Exercise template

public struct HevyExerciseTemplate: Codable, Sendable, Equatable {
    public let id: String?
    public let title: String?
    public let type: String?
    /// Singular string on read. Written as `muscle_group` on create, which is a
    /// different key for the same concept.
    public let primaryMuscleGroup: HevyMuscleGroup?
    /// Array on read. Written as `other_muscles` on create.
    public let secondaryMuscleGroups: [HevyMuscleGroup]?
    public let isCustom: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title, type
        case primaryMuscleGroup = "primary_muscle_group"
        case secondaryMuscleGroups = "secondary_muscle_groups"
        case isCustom = "is_custom"
    }

    public init(
        id: String? = nil,
        title: String? = nil,
        type: String? = nil,
        primaryMuscleGroup: HevyMuscleGroup? = nil,
        secondaryMuscleGroups: [HevyMuscleGroup]? = nil,
        isCustom: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.type = type
        self.primaryMuscleGroup = primaryMuscleGroup
        self.secondaryMuscleGroups = secondaryMuscleGroups
        self.isCustom = isCustom
    }
}

/// Hevy's twenty muscle groups. Lenient for the same reason as `HevySetType`:
/// the response schema declares these as bare strings with no enum, so the
/// twenty below are the documented domain rather than a guarantee.
///
/// Deliberately *not* mapped onto the app's lifting skills at the wire-model
/// layer. `WorkoutAdapter` owns that policy and reports groups it cannot map.
public enum HevyMuscleGroup: Sendable, Equatable, Hashable, Codable {
    case abdominals, shoulders, biceps, triceps, forearms
    case quadriceps, hamstrings, calves, glutes, abductors
    case adductors, lats, upperBack, traps, lowerBack
    case chest, cardio, neck, fullBody, other
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "abdominals": self = .abdominals
        case "shoulders": self = .shoulders
        case "biceps": self = .biceps
        case "triceps": self = .triceps
        case "forearms": self = .forearms
        case "quadriceps": self = .quadriceps
        case "hamstrings": self = .hamstrings
        case "calves": self = .calves
        case "glutes": self = .glutes
        case "abductors": self = .abductors
        case "adductors": self = .adductors
        case "lats": self = .lats
        case "upper_back": self = .upperBack
        case "traps": self = .traps
        case "lower_back": self = .lowerBack
        case "chest": self = .chest
        case "cardio": self = .cardio
        case "neck": self = .neck
        case "full_body": self = .fullBody
        case "other": self = .other
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .abdominals: "abdominals"
        case .shoulders: "shoulders"
        case .biceps: "biceps"
        case .triceps: "triceps"
        case .forearms: "forearms"
        case .quadriceps: "quadriceps"
        case .hamstrings: "hamstrings"
        case .calves: "calves"
        case .glutes: "glutes"
        case .abductors: "abductors"
        case .adductors: "adductors"
        case .lats: "lats"
        case .traps: "traps"
        case .upperBack: "upper_back"
        case .lowerBack: "lower_back"
        case .chest: "chest"
        case .cardio: "cardio"
        case .neck: "neck"
        case .fullBody: "full_body"
        case .other: "other"
        case .unknown(let raw): raw
        }
    }

    /// The twenty documented values, for exhaustiveness checks in tests.
    public static let documented: [HevyMuscleGroup] = [
        .abdominals, .shoulders, .biceps, .triceps, .forearms,
        .quadriceps, .hamstrings, .calves, .glutes, .abductors,
        .adductors, .lats, .upperBack, .traps, .lowerBack,
        .chest, .cardio, .neck, .fullBody, .other
    ]

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

// MARK: - Workout events

/// `GET /v1/workouts/events` — the reconciliation fallback for workouts edited
/// after completion, which may not re-fire the webhook.
public enum HevyWorkoutEvent: Sendable, Equatable {
    case updated(HevyWorkout)
    case deleted(id: String, deletedAt: String?)
    case unknown(type: String)
}

extension HevyWorkoutEvent: Decodable {
    private enum CodingKeys: String, CodingKey {
        case type, workout, id
        case deletedAt = "deleted_at"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "updated":
            self = .updated(try container.decode(HevyWorkout.self, forKey: .workout))
        case "deleted":
            self = .deleted(
                id: try container.decode(String.self, forKey: .id),
                deletedAt: try container.decodeIfPresent(String.self, forKey: .deletedAt)
            )
        default:
            self = .unknown(type: type)
        }
    }
}

// MARK: - Pagination

/// List endpoints return `page` and `page_count` alongside a per-resource
/// items array. `page_count` is a count of pages, not of items.
public struct HevyPage<Item: Decodable & Sendable>: Sendable {
    public let page: Int
    public let pageCount: Int
    public let items: [Item]

    public init(page: Int, pageCount: Int, items: [Item]) {
        self.page = page
        self.pageCount = pageCount
        self.items = items
    }
}

extension HevyPage: Decodable {
    private struct DynamicKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicKey.self)
        let pageKey = DynamicKey(stringValue: "page")!
        let countKey = DynamicKey(stringValue: "page_count")!

        page = try container.decodeIfPresent(Int.self, forKey: pageKey) ?? 1
        pageCount = try container.decodeIfPresent(Int.self, forKey: countKey) ?? 1

        // The items array is named per-resource (`workouts`, `events`,
        // `exercise_templates`). Take the first array-valued key that is not
        // one of the two pagination fields, so one type serves every endpoint.
        var found: [Item]?
        for key in container.allKeys where key.stringValue != "page" && key.stringValue != "page_count" {
            if let decoded = try? container.decode([Item].self, forKey: key) {
                found = decoded
                break
            }
        }
        items = found ?? []
    }
}

// MARK: - Timestamps

/// Public so callers outside `HevyKit` — the reconciliation pass parses a
/// workout event's `updated_at`/`deleted_at` the same way `HevyWorkout`'s own
/// `startDate`/`endDate` do — never reimplement this format tolerance.
public enum HevyTimestamp {
    /// `start_time`, `end_time`, `created_at` and `updated_at` carry no
    /// declared format, so parse with and without fractional seconds.
    public static func parse(_ string: String?) -> Date? {
        guard let string else { return nil }
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: string)
    }
}
