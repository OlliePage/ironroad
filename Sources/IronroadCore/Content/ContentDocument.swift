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
}

public struct MovementRow: Codable, Sendable, Equatable {
    public var id: String
    public var note: String? = nil
    public var types: String
    public var anyOf: String? = nil
    public var allOf: String? = nil
    public var noneOf: String? = nil
    public var exactTitles: String? = nil
    public var primaryMuscles: String? = nil
    public var excludedPrimaryMuscles: String? = nil
    public var anyTitle: Bool = false
}

public struct DiaryTaskRow: Codable, Sendable, Equatable {
    public var id: String
    public var diaryID: String
    public var tier: String
    public var position: Int
    public var text: String
    public var detail: String? = nil
    public var checkKind: String
    public var movement: String? = nil
    public var movements: String? = nil
    public var activities: String? = nil
    public var count: Int? = nil
    public var repetitions: Double? = nil
    public var bodyMassRatio: Double? = nil
    public var kilograms: Double? = nil
    public var metres: Double? = nil
    public var seconds: Double? = nil
    public var minutes: Double? = nil
    public var windowHours: Double? = nil
    public var weeks: Int? = nil
}

public struct DiaryRewardRow: Codable, Sendable, Equatable {
    public var diaryID: String
    public var tier: String
    public var itemID: String
    public var quantity: Int
}

public enum ContentList {
    /// "a | b|c " → ["a", "b", "c"]; nil, "" and "   " → [].
    public static func split(_ cell: String?) -> [String] {
        guard let cell else { return [] }
        return cell.split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

extension MovementRow {
    /// The matcher this row describes, shared by the checker's library
    /// lookup and the catalogue's own movement dictionary so the two never
    /// diverge on how a row becomes a matcher.
    func matcher() -> DiaryLiftMatcher {
        let muscles = ContentList.split(primaryMuscles)
        return DiaryLiftMatcher(
            id: id,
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
