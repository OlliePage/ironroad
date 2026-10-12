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
    /// The exercise attribution tables (12 Oct 2026 ruling). Scoring reads
    /// these only from the compiled copy, never from a published document, so
    /// a document published before they existed, or published with them
    /// stripped, decodes with all four empty.
    public var attribution: [ExerciseAttributionRow]
    public var attributionSkills: [ExerciseAttributionSkillRow]
    public var citations: [CitationRow]
    public var attributionCitations: [ExerciseAttributionCitationRow]

    public init(schemaVersion: Int = ContentDocument.currentSchemaVersion, diaries: [DiaryRow] = [],
                movements: [MovementRow] = [], tasks: [DiaryTaskRow] = [], rewards: [DiaryRewardRow] = [],
                attribution: [ExerciseAttributionRow] = [], attributionSkills: [ExerciseAttributionSkillRow] = [],
                citations: [CitationRow] = [], attributionCitations: [ExerciseAttributionCitationRow] = []) {
        self.schemaVersion = schemaVersion
        self.diaries = diaries
        self.movements = movements
        self.tasks = tasks
        self.rewards = rewards
        self.attribution = attribution
        self.attributionSkills = attributionSkills
        self.citations = citations
        self.attributionCitations = attributionCitations
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        diaries = try container.decode([DiaryRow].self, forKey: .diaries)
        movements = try container.decode([MovementRow].self, forKey: .movements)
        tasks = try container.decode([DiaryTaskRow].self, forKey: .tasks)
        rewards = try container.decode([DiaryRewardRow].self, forKey: .rewards)
        attribution = try container.decodeIfPresent([ExerciseAttributionRow].self, forKey: .attribution) ?? []
        attributionSkills = try container.decodeIfPresent([ExerciseAttributionSkillRow].self, forKey: .attributionSkills) ?? []
        citations = try container.decodeIfPresent([CitationRow].self, forKey: .citations) ?? []
        attributionCitations =
            try container.decodeIfPresent([ExerciseAttributionCitationRow].self, forKey: .attributionCitations) ?? []
    }

    /// The same document without the attribution tables: what a live publish
    /// sends, since attribution ships only in the binary and the publish body
    /// is capped at 1 MiB.
    public var withoutAttribution: ContentDocument {
        var copy = self
        copy.attribution = []
        copy.attributionSkills = []
        copy.citations = []
        copy.attributionCitations = []
        return copy
    }
}

/// One Hevy exercise template and how its split was decided. A template with
/// no `ExerciseAttributionSkillRow` scores nothing (stretches, warm-ups, yoga).
public struct ExerciseAttributionRow: Codable, Sendable, Equatable {
    public var templateID: String
    public var title: String
    public var movementKey: String
    public var basis: String
    public var confidence: String
    public var rationale: String?
    public var notes: String?
    public var verification: String?

    public init(templateID: String, title: String, movementKey: String, basis: String, confidence: String,
                rationale: String? = nil, notes: String? = nil, verification: String? = nil) {
        self.templateID = templateID
        self.title = title
        self.movementKey = movementKey
        self.basis = basis
        self.confidence = confidence
        self.rationale = rationale
        self.notes = notes
        self.verification = verification
    }
}

public struct ExerciseAttributionSkillRow: Codable, Sendable, Equatable {
    public var templateID: String
    public var skill: String
    public var role: String

    public init(templateID: String, skill: String, role: String) {
        self.templateID = templateID
        self.skill = skill
        self.role = role
    }
}

public struct CitationRow: Codable, Sendable, Equatable {
    public var id: String
    public var authors: String
    public var year: Int
    public var title: String
    public var source: String?
    public var url: String

    public init(id: String, authors: String, year: Int, title: String, source: String? = nil, url: String) {
        self.id = id
        self.authors = authors
        self.year = year
        self.title = title
        self.source = source
        self.url = url
    }
}

public struct ExerciseAttributionCitationRow: Codable, Sendable, Equatable {
    public var templateID: String
    public var citationID: String

    public init(templateID: String, citationID: String) {
        self.templateID = templateID
        self.citationID = citationID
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
