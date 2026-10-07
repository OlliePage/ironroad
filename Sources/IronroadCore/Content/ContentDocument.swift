import Foundation

/// The plain rows a content file holds: one array per SQLite table, decoded
/// straight off the file Ollie edits in DataGrip (Task 3). `ContentChecker`
/// is the only thing that judges whether a document is fit to build a
/// `DiaryCatalogue` from — this type itself accepts anything that decodes.
public struct ContentDocument: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public var schemaVersion: Int
    public var diaries: [DiaryRow]
    public var movements: [MovementRow]
    public var tasks: [DiaryTaskRow]
    public var rewards: [DiaryRewardRow]

    public init(schemaVersion: Int = ContentDocument.currentSchemaVersion, diaries: [DiaryRow] = [],
                movements: [MovementRow] = [], tasks: [DiaryTaskRow] = [], rewards: [DiaryRewardRow] = []) {
        self.schemaVersion = schemaVersion
        self.diaries = diaries
        self.movements = movements
        self.tasks = tasks
        self.rewards = rewards
    }
}

public struct DiaryRow: Codable, Sendable, Equatable {
    public var id: String
    public var position: Int
    public var name: String
    public var motto: String
    public var icon: String

    public init(id: String, position: Int, name: String, motto: String, icon: String) {
        self.id = id
        self.position = position
        self.name = name
        self.motto = motto
        self.icon = icon
    }
}

public struct MovementRow: Codable, Sendable, Equatable {
    public var id: String
    public var note: String?
    public var types: String
    public var anyOf: String?
    public var allOf: String?
    public var noneOf: String?
    public var exactTitles: String?
    public var primaryMuscles: String?
    public var excludedPrimaryMuscles: String?
    public var anyTitle: Bool

    public init(id: String, note: String? = nil, types: String, anyOf: String? = nil, allOf: String? = nil,
                noneOf: String? = nil, exactTitles: String? = nil, primaryMuscles: String? = nil,
                excludedPrimaryMuscles: String? = nil, anyTitle: Bool = false) {
        self.id = id
        self.note = note
        self.types = types
        self.anyOf = anyOf
        self.allOf = allOf
        self.noneOf = noneOf
        self.exactTitles = exactTitles
        self.primaryMuscles = primaryMuscles
        self.excludedPrimaryMuscles = excludedPrimaryMuscles
        self.anyTitle = anyTitle
    }
}

public struct DiaryTaskRow: Codable, Sendable, Equatable {
    public var id: String
    public var diaryID: String
    public var tier: String
    public var position: Int
    public var text: String
    public var detail: String?
    public var checkKind: String
    public var movement: String?
    public var movements: String?
    public var activities: String?
    public var count: Int?
    public var repetitions: Int?
    public var bodyMassRatio: Double?
    public var kilograms: Double?
    public var metres: Double?
    public var seconds: Double?
    public var minutes: Double?
    public var windowHours: Double?
    public var weeks: Int?

    public init(id: String, diaryID: String, tier: String, position: Int, text: String, detail: String? = nil,
                checkKind: String, movement: String? = nil, movements: String? = nil, activities: String? = nil,
                count: Int? = nil, repetitions: Int? = nil, bodyMassRatio: Double? = nil, kilograms: Double? = nil,
                metres: Double? = nil, seconds: Double? = nil, minutes: Double? = nil, windowHours: Double? = nil,
                weeks: Int? = nil) {
        self.id = id
        self.diaryID = diaryID
        self.tier = tier
        self.position = position
        self.text = text
        self.detail = detail
        self.checkKind = checkKind
        self.movement = movement
        self.movements = movements
        self.activities = activities
        self.count = count
        self.repetitions = repetitions
        self.bodyMassRatio = bodyMassRatio
        self.kilograms = kilograms
        self.metres = metres
        self.seconds = seconds
        self.minutes = minutes
        self.windowHours = windowHours
        self.weeks = weeks
    }
}

public struct DiaryRewardRow: Codable, Sendable, Equatable {
    public var diaryID: String
    public var tier: String
    public var itemID: String
    public var quantity: Int

    public init(diaryID: String, tier: String, itemID: String, quantity: Int = 1) {
        self.diaryID = diaryID
        self.tier = tier
        self.itemID = itemID
        self.quantity = quantity
    }
}

public enum ContentList {
    /// "a | b|c " → ["a", "b", "c"]; nil, "" and "   " → []. Trims
    /// `.whitespacesAndNewlines`, not just spaces, so a pasted trailing
    /// newline cannot switch off a `none_of` or `excluded_primary_muscles`
    /// exclusion by leaving it as a non-empty, non-matching entry.
    public static func split(_ cell: String?) -> [String] {
        guard let cell else { return [] }
        return cell.split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

extension MovementRow {
    /// The matcher this row describes, shared by the checker's library
    /// lookup and the catalogue's own movement dictionary so the two never
    /// diverge on how a row becomes a matcher.
    func matcher() -> DiaryLiftMatcher {
        let muscles = ContentList.split(primaryMuscles)
        // These dedicated movement rows carry the former standards' captured
        // identities. Existing diary movements deliberately retain their
        // title-based matching and therefore their historic task semantics.
        return DiaryLiftMatcher(
            id: id,
            canonicalMovementKey: [
                "standard-bench-press": "bench-press", "standard-squat": "squat",
                "standard-deadlift": "deadlift", "standard-overhead-press": "overhead-press",
                "standard-pull-up": "pull-up"
            ][id],
            anyOf: ContentList.split(anyOf),
            allOf: ContentList.split(allOf),
            noneOf: ContentList.split(noneOf),
            exactTitles: ContentList.split(exactTitles),
            anyTitle: anyTitle,
            types: Set(ContentList.split(types)),
            primaryMuscleGroups: muscles.isEmpty ? nil : Set(muscles),
            excludedPrimaryMuscleGroups: Set(ContentList.split(excludedPrimaryMuscles))
        )
    }
}
