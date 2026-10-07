import Foundation

/// One built-in Hevy library exercise, as `qa/fixtures/exercise-templates.json`
/// captures it, for the local-only check that a movement matches something
/// real.
public struct HevyLibraryTemplate: Sendable, Equatable {
    public let title: String
    public let type: String?
    public let primaryMuscleGroup: String?
    public let isCustom: Bool

    public init(title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool) {
        self.title = title
        self.type = type
        self.primaryMuscleGroup = primaryMuscleGroup
        self.isCustom = isCustom
    }
}

/// Refuses a `ContentDocument` that would make a bad `DiaryCatalogue`:
/// shared by the tool, the server and the tests, so a row Ollie edits either
/// builds cleanly everywhere or is refused everywhere, with the same words.
/// `problems(in:)` never stops at the first: every table is walked in full,
/// in a fixed order (document, diaries, movements, tasks, rewards, then the
/// cross-table checks), so the result is deterministic and complete.
public enum ContentChecker {

    /// HevyKit's `HevyExerciseType` raw values. Spelled out here, not
    /// imported, because `IronroadCore` has no dependencies — HevyKit
    /// depends on it, not the other way round.
    public static let hevyExerciseTypes: Set<String> = [
        "weight_reps", "short_distance_weight", "reps_only", "bodyweight_reps",
        "bodyweight_weighted", "bodyweight_assisted", "duration",
        "distance_duration", "steps_duration", "floors_duration"
    ]

    public static let diaryIcons: Set<String> = [
        "barbell", "dumbbell", "rings", "road", "hills", "water", "lotus",
        "star", "flame", "shield", "compass", "book"
    ]

    public static let catalogueItemIDs: Set<String> = Set(ItemCatalog.all.map(\.id.rawValue))

    // MARK: - Problems

    public static func problems(in document: ContentDocument, knownItemIDs: Set<String> = catalogueItemIDs) -> [ContentProblem] {
        let declaredDiaryIDs = Set(document.diaries.map(\.id))
        let declaredMovementIDs = Set(document.movements.map(\.id))
        var problems: [ContentProblem] = []
        problems += schemaProblems(document)
        problems += diaryProblems(document)
        problems += movementProblems(document)
        problems += taskProblems(document, declaredDiaryIDs: declaredDiaryIDs, declaredMovementIDs: declaredMovementIDs)
        problems += rewardProblems(document, declaredDiaryIDs: declaredDiaryIDs, knownItemIDs: knownItemIDs)
        problems += emptyDiaryProblems(document)
        return problems
    }

    /// Blocks nothing: an icon name outside the app's icon set, which the
    /// phone falls back to showing as a book.
    public static func warnings(in document: ContentDocument) -> [ContentProblem] {
        document.diaries
            .filter { !diaryIcons.contains($0.icon) }
            .map { problem("diary", $0.id, "icon \"\($0.icon)\" is not in the app's icon set, so the phone will show a book") }
    }

    /// Local-only: a movement that matches nothing in a captured Hevy
    /// library, or whose accepted title would tick with a summary the
    /// `diaries` wording tier refuses. Separate from `problems(in:)`
    /// because the library is a QA fixture, not part of the document
    /// itself. The wording rule replaces `DiaryMovementsTests`'
    /// `everyAcceptedTitlePassesRecordTier` (deleted in pl-content-pipeline
    /// Task 4, fix round 1): which titles a movement accepts is now
    /// Ollie's content decision, not a fixed Swift list, so the guarantee
    /// that an accepted title's tick summary never leaves a banned word
    /// baked into a permanently stored string has to run against whatever
    /// the content file's own movements accept, every time it is checked.
    public static func libraryProblems(in document: ContentDocument, library: [HevyLibraryTemplate]) -> [ContentProblem] {
        var problems = document.movements.compactMap { row -> ContentProblem? in
            matchingTitles(of: row, in: library).isEmpty
                ? problem("movement", row.id, "matches no Hevy exercise in the captured library")
                : nil
        }
        problems += document.movements.flatMap { tickWordingProblems(of: $0, in: library) }
        return problems
    }

    public static func matchingTitles(of movement: MovementRow, in library: [HevyLibraryTemplate]) -> [String] {
        let matcher = movement.matcher()
        return library
            .filter { matcher.matches(title: $0.title, type: $0.type, primaryMuscleGroup: $0.primaryMuscleGroup, isCustom: $0.isCustom) }
            .map(\.title)
    }

    /// One problem per accepted title whose representative tick summary
    /// fails `DisplayCopyPolicy.violations(in:context: "diaries")` — the
    /// same record tier a stored evidence summary is judged at
    /// (`DiaryCopy`'s registration). A custom template can never match
    /// (`DiaryLiftMatcher.matches` refuses `isCustom`), so nothing extra is
    /// needed here to exclude one.
    private static func tickWordingProblems(of movement: MovementRow, in library: [HevyLibraryTemplate]) -> [ContentProblem] {
        let matcher = movement.matcher()
        return library
            .filter { matcher.matches(title: $0.title, type: $0.type, primaryMuscleGroup: $0.primaryMuscleGroup, isCustom: $0.isCustom) }
            .compactMap { template -> ContentProblem? in
                let summary = DiaryJudge.summary(of: representativeSet(template))
                let violations = DisplayCopyPolicy.violations(in: summary, context: "diaries")
                guard !violations.isEmpty else { return nil }
                return problem("movement", movement.id,
                    "accepts \"\(template.title)\", whose tick summary would use \"\(violations.joined(separator: ", "))\", "
                        + "which the app's wording rules do not allow")
            }
    }

    /// The evidence shape the deleted `DiaryMovementsTests` built by hand:
    /// a template's own Hevy type decides which numbers the representative
    /// set carries, since only that combination produces a summary in the
    /// shape the judge would actually store (`DiaryJudge.summary(of:)`'s
    /// own weight/reps/seconds precedence).
    private static func representativeSet(_ template: HevyLibraryTemplate) -> DiarySetEvidence {
        var kilograms: Double?
        var repetitions: Double?
        var seconds: Double?
        switch template.type ?? "" {
        case "duration": seconds = 30
        case "reps_only", "bodyweight_reps": repetitions = 8
        default: kilograms = 20; repetitions = 8
        }
        return DiarySetEvidence(
            workoutID: "w", startedAt: nil, occurredAt: Date(timeIntervalSince1970: 0),
            exerciseIndex: 0, setIndex: 0, templateID: nil, title: template.title,
            templateType: template.type, primaryMuscleGroup: template.primaryMuscleGroup,
            isCustom: false, setType: "normal", weightKilograms: kilograms, repetitions: repetitions,
            durationSeconds: seconds, distanceMetres: nil)
    }

    // MARK: - Document

    private static func schemaProblems(_ document: ContentDocument) -> [ContentProblem] {
        guard document.schemaVersion != ContentDocument.currentSchemaVersion else { return [] }
        return [problem("document", "", "schema version \(document.schemaVersion) is not supported")]
    }

    // MARK: - Diaries

    private static func diaryProblems(_ document: ContentDocument) -> [ContentProblem] {
        var problems: [ContentProblem] = []
        var seenIDs: Set<String> = []
        for row in document.diaries {
            if DiaryID(rawValue: row.id) == nil {
                problems.append(problem("diary", row.id,
                    "the id must be lowercase letters, digits and hyphens, starting with a letter, at most 40 characters"))
            }
            if seenIDs.contains(row.id) {
                problems.append(problem("diary", row.id, "the id is used more than once"))
            }
            seenIDs.insert(row.id)

            if row.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                problems.append(problem("diary", row.id, "name is empty"))
            }
            problems += wordingProblems(table: "diary", row: row.id, field: "name", text: row.name, context: "diaryNotices")
            problems += wordingProblems(table: "diary", row: row.id, field: "motto", text: row.motto, context: "diaryNotices")

            if !hasSlugShape(row.icon) {
                problems.append(problem("diary", row.id, "the icon must be lowercase letters, digits and hyphens"))
            }
        }
        return problems
    }

    // MARK: - Movements

    private static func movementProblems(_ document: ContentDocument) -> [ContentProblem] {
        var problems: [ContentProblem] = []
        var seenIDs: Set<String> = []
        for row in document.movements {
            if !hasSlugShapeStartingWithLetter(row.id) {
                problems.append(problem("movement", row.id, "the id must be lowercase letters, digits and hyphens, starting with a letter"))
            }
            if seenIDs.contains(row.id) {
                problems.append(problem("movement", row.id, "the id is used more than once"))
            }
            seenIDs.insert(row.id)

            let types = ContentList.split(row.types)
            if types.isEmpty {
                problems.append(problem("movement", row.id, "types is empty"))
            } else {
                for type in types where !hevyExerciseTypes.contains(type) {
                    problems.append(problem("movement", row.id, "type \"\(type)\" is not a Hevy exercise type"))
                }
            }
        }
        return problems
    }

    // MARK: - Tasks

    private static func taskProblems(
        _ document: ContentDocument, declaredDiaryIDs: Set<String>, declaredMovementIDs: Set<String>
    ) -> [ContentProblem] {
        var problems: [ContentProblem] = []
        var seenIDs: Set<String> = []
        for row in document.tasks {
            let id = row.id
            let parts = id.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            let shapeOK = parts.count == 3 && hasSlugShapeStartingWithLetter(parts[0])
                && hasSlugShapeStartingWithLetter(parts[1]) && hasSlugShape(parts[2])
            if !shapeOK {
                problems.append(problem("diary_task", id,
                    "the id must be \"<diary>.<tier>.<name>\" in lowercase letters, digits and hyphens"))
            } else {
                if parts[0] != row.diaryID {
                    problems.append(problem("diary_task", id, "the id says diary \"\(parts[0])\" but diary_id is \"\(row.diaryID)\""))
                }
                if parts[1] != row.tier {
                    problems.append(problem("diary_task", id, "the id says tier \"\(parts[1])\" but tier is \"\(row.tier)\""))
                }
            }

            if seenIDs.contains(id) {
                problems.append(problem("diary_task", id, "the id is used more than once"))
            }
            seenIDs.insert(id)

            if DiaryTier(rawValue: row.tier) == nil {
                problems.append(problem("diary_task", id, "tier \"\(row.tier)\" must be easy, medium, hard or elite"))
            }

            if !declaredDiaryIDs.contains(row.diaryID) {
                problems.append(problem("diary_task", id, "diary_id \"\(row.diaryID)\" is not a diary"))
            }

            if let kind = DiaryCheckKind(rawValue: row.checkKind) {
                problems += movementReferenceProblems(id: id, kind: kind, row: row, declaredMovementIDs: declaredMovementIDs)
                problems += activityKindProblems(id: id, kind: kind, row: row)
                problems += columnProblems(id: id, kind: kind, row: row)
            } else {
                problems.append(problem("diary_task", id, "check_kind \"\(row.checkKind)\" is not a kind of check"))
            }

            if row.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                problems.append(problem("diary_task", id, "text is empty"))
            }
            problems += wordingProblems(table: "diary_task", row: id, field: "text", text: row.text, context: "diaries")
            if let detail = row.detail {
                problems += wordingProblems(table: "diary_task", row: id, field: "detail", text: detail, context: "diaries")
            }
        }
        return problems
    }

    private static func movementReferenceProblems(
        id: String, kind: DiaryCheckKind, row: DiaryTaskRow, declaredMovementIDs: Set<String>
    ) -> [ContentProblem] {
        var names: [String] = []
        if kind.columns.contains(.movement), let movement = row.movement, isFilledText(movement) {
            names.append(movement)
        }
        if kind.columns.contains(.movements) {
            names += ContentList.split(row.movements)
        }
        return names
            .filter { !declaredMovementIDs.contains($0) }
            .map { problem("diary_task", id, "movement \"\($0)\" is not a movement") }
    }

    private static func activityKindProblems(id: String, kind: DiaryCheckKind, row: DiaryTaskRow) -> [ContentProblem] {
        guard kind.columns.contains(.activities) else { return [] }
        return ContentList.split(row.activities)
            .filter { DiaryOutingKind(rawValue: $0) == nil }
            .map { problem("diary_task", id, "activity \"\($0)\" is not an activity kind") }
    }

    /// Walks every column once, in the SQL table's own order, so a row with
    /// both a missing and an extra column always reports them in that order.
    private static func columnProblems(id: String, kind: DiaryCheckKind, row: DiaryTaskRow) -> [ContentProblem] {
        var problems: [ContentProblem] = []
        for column in DiaryTaskColumn.allCases {
            let used = kind.columns.contains(column)
            let filled = isFilled(column, in: row)
            if used, !filled {
                problems.append(problem("diary_task", id, "\(kind.rawValue) needs \(column.rawValue)"))
            } else if !used, filled {
                problems.append(problem("diary_task", id, "\(kind.rawValue) does not use \(column.rawValue)"))
            } else if used, filled, let numberProblem = numberProblem(column, kind: kind, row: row, id: id) {
                problems.append(numberProblem)
            }
        }
        return problems
    }

    private static func isFilled(_ column: DiaryTaskColumn, in row: DiaryTaskRow) -> Bool {
        switch column {
        case .movement: isFilledText(row.movement)
        // A list column counts as filled only once `ContentList.split` finds
        // a real entry — a cell of only separators (" | ") is non-blank text
        // but splits to no entries, and a row left that way could never be
        // ticked, so it must report as missing rather than pass silently.
        case .movements: !ContentList.split(row.movements).isEmpty
        case .activities: !ContentList.split(row.activities).isEmpty
        case .count: row.count != nil
        case .repetitions: row.repetitions != nil
        case .bodyMassRatio: row.bodyMassRatio != nil
        case .kilograms: row.kilograms != nil
        case .metres: row.metres != nil
        case .seconds: row.seconds != nil
        case .minutes: row.minutes != nil
        case .windowHours: row.windowHours != nil
        case .weeks: row.weeks != nil
        }
    }

    private static func isFilledText(_ value: String?) -> Bool {
        guard let value else { return false }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The problem a used, filled column's own value has, if any: the two
    /// named "at least" rules for `count` and for a list needing 2 or more
    /// entries, or plain positivity for every other number column.
    /// `movement`/`movements`/`activities` are text, not numbers, and are
    /// judged for presence only, above — except a list kind's own "2 or
    /// more" rule, which is about how many entries it split into.
    private static func numberProblem(_ column: DiaryTaskColumn, kind: DiaryCheckKind, row: DiaryTaskRow, id: String) -> ContentProblem? {
        switch column {
        case .movement:
            return nil
        case .movements:
            guard kind == .estimatedTotal, ContentList.split(row.movements).count < 2 else { return nil }
            return problem("diary_task", id, "\(kind.rawValue) needs at least 2 \(column.rawValue)")
        case .activities:
            guard kind == .logEachActivity, ContentList.split(row.activities).count < 2 else { return nil }
            return problem("diary_task", id, "\(kind.rawValue) needs at least 2 \(column.rawValue)")
        case .count:
            guard let count = row.count, count >= 2 else {
                return problem("diary_task", id, "distinct_lifts needs a count of at least 2")
            }
            return nil
        case .weeks:
            guard let weeks = row.weeks, weeks > 0 else {
                return problem("diary_task", id, "\(column.rawValue) must be a positive number")
            }
            return nil
        case .repetitions:
            if kind == .estimatedMaxWithRepLimit, let repetitions = row.repetitions, repetitions < 2 {
                return problem("diary_task", id, "estimated_max_with_rep_limit needs a repetitions limit of at least 2")
            }
            guard let repetitions = row.repetitions, repetitions > 0 else {
                return problem("diary_task", id, "\(column.rawValue) must be a positive number")
            }
            return nil
        case .bodyMassRatio: return positiveNumberProblem(row.bodyMassRatio, column: column, id: id)
        case .kilograms: return positiveNumberProblem(row.kilograms, column: column, id: id)
        case .metres: return positiveNumberProblem(row.metres, column: column, id: id)
        case .seconds: return positiveNumberProblem(row.seconds, column: column, id: id)
        case .minutes: return positiveNumberProblem(row.minutes, column: column, id: id)
        case .windowHours: return positiveNumberProblem(row.windowHours, column: column, id: id)
        }
    }

    private static func positiveNumberProblem(_ value: Double?, column: DiaryTaskColumn, id: String) -> ContentProblem? {
        guard let value, value.isFinite, value > 0 else {
            return problem("diary_task", id, "\(column.rawValue) must be a positive number")
        }
        return nil
    }

    // MARK: - Rewards

    private static func rewardProblems(
        _ document: ContentDocument, declaredDiaryIDs: Set<String>, knownItemIDs: Set<String>
    ) -> [ContentProblem] {
        var problems: [ContentProblem] = []
        var seenKeys: Set<String> = []
        for row in document.rewards {
            let key = "\(row.diaryID).\(row.tier).\(row.itemID)"
            if seenKeys.contains(key) {
                problems.append(problem("diary_reward", key, "the id is used more than once"))
            }
            seenKeys.insert(key)

            let tier = DiaryTier(rawValue: row.tier)
            if tier == nil {
                problems.append(problem("diary_reward", key, "tier \"\(row.tier)\" must be easy, medium, hard or elite"))
            }
            let diaryDeclared = declaredDiaryIDs.contains(row.diaryID)
            if !diaryDeclared {
                problems.append(problem("diary_reward", key, "diary_id \"\(row.diaryID)\" is not a diary"))
            }
            if !knownItemIDs.contains(row.itemID) {
                problems.append(problem("diary_reward", key, "item \"\(row.itemID)\" is not in the item catalogue"))
            }
            // Only asked when the diary and tier are each individually
            // valid: against an unknown diary or a nonsense tier, "has no
            // tasks" would just repeat what the checks above already say.
            if diaryDeclared, tier != nil {
                let hasTasks = document.tasks.contains { $0.diaryID == row.diaryID && $0.tier == row.tier }
                if !hasTasks {
                    problems.append(problem("diary_reward", key, "the \(row.tier) tier of \(row.diaryID) has no tasks"))
                }
            }
            if row.quantity < 1 {
                problems.append(problem("diary_reward", key, "quantity must be at least 1"))
            }
        }
        return problems
    }

    // MARK: - Cross-table

    private static func emptyDiaryProblems(_ document: ContentDocument) -> [ContentProblem] {
        document.diaries.compactMap { diary in
            document.tasks.contains { $0.diaryID == diary.id }
                ? nil
                : problem("diary", diary.id, "the diary has no tasks")
        }
    }

    // MARK: - Wording

    private static func wordingProblems(table: String, row: String, field: String, text: String, context: String) -> [ContentProblem] {
        let violations = DisplayCopyPolicy.violations(in: text, context: context)
        guard !violations.isEmpty else { return [] }
        return [problem(table, row, "the \(field) uses \"\(violations.joined(separator: ", "))\", which the app's wording rules do not allow")]
    }

    // MARK: - Id and slug shape

    /// Movement ids and a task id's diary and tier segments: `SlugShape`
    /// with no length limit, unlike a diary's own id
    /// (`DiaryID`/`SlugShape.isValid(…, maximumLength: 40)`).
    private static func hasSlugShapeStartingWithLetter(_ value: String) -> Bool {
        SlugShape.isValid(value, requireLeadingLetter: true)
    }

    /// A task id's name segment, and an icon name: `SlugShape` with no
    /// leading-letter requirement.
    private static func hasSlugShape(_ value: String) -> Bool {
        SlugShape.isValid(value, requireLeadingLetter: false)
    }

    private static func problem(_ table: String, _ row: String, _ message: String) -> ContentProblem {
        ContentProblem(table: table, row: row, message: message)
    }
}
