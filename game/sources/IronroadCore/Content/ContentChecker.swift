import Foundation

/// One built-in Hevy library exercise, as `tools/qa/fixtures/exercise-templates.json`
/// captures it, for the local-only check that a movement matches something
/// real.
public struct HevyLibraryTemplate: Sendable, Equatable {
    public let title: String
    public let type: String?
    public let primaryMuscleGroup: String?
    public let isCustom: Bool
    public let id: String?

    public init(title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool, id: String? = nil) {
        self.id = id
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
/// in a fixed order (document, diaries, movements, tasks, rewards, items,
/// item moves, gear drops, then the cross-table checks), so the result is
/// deterministic and complete.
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
        // A document that carries its own items is the catalogue; the diary-only
        // body the server publishes has none, so it falls back to the built-in ids.
        let rewardableItemIDs = document.items.isEmpty ? knownItemIDs : Set(document.items.map(\.id))
        problems += rewardProblems(document, declaredDiaryIDs: declaredDiaryIDs, knownItemIDs: rewardableItemIDs)
        let itemRowProblems = itemProblems(document) + itemMoveProblems(document)
        problems += itemRowProblems
        problems += gearDropProblems(document)
        // Only form definitions once their enum/reference checks have passed;
        // malformed editable content reports problems rather than trapping.
        if itemRowProblems.isEmpty {
            let definitions = ItemCatalog.definitions(items: document.items, moves: document.itemMoves)
            if !document.recipes.isEmpty {
                problems += ItemRecipeBook(recipes: document.recipes).problems(items: definitions).map {
                    ContentProblem(table: "item_recipe", row: "", message: $0)
                }
            }
            problems += outfitProblems(definitions)
        }
        problems += emptyDiaryProblems(document)
        problems += attributionProblems(document)
        problems += restFactProblems(in: document)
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
        problems += attributionCoverageProblems(in: document, library: library)
        return problems
    }

    /// Every template that scores lifting XP needs a row (an empty one for
    /// "scores nothing"), otherwise it silently falls back to Hevy's tags and
    /// the decision was never made. Cardio and timed-distance templates are
    /// HealthKit's, so they are exempt. Templates without an id (older
    /// fixtures) cannot be matched and are skipped.
    public static func attributionCoverageProblems(in document: ContentDocument, library: [HevyLibraryTemplate]) -> [ContentProblem] {
        let covered = Set(document.attribution.map(\.templateID))
        let nonLiftingTypes: Set<String> = ["distance_duration", "floors_duration", "steps_duration"]
        return library
            .filter { !$0.isCustom && $0.primaryMuscleGroup != "cardio" && !nonLiftingTypes.contains($0.type ?? "") }
            .compactMap { template -> ContentProblem? in
                guard let id = template.id, !covered.contains(id) else { return nil }
                return problem("exercise_attribution", id,
                    "\"\(template.title)\" is a lifting exercise in the Hevy library but has no row, so it would fall back to Hevy's muscle tags")
            }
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

    // MARK: - Items

    private static func itemProblems(_ document: ContentDocument) -> [ContentProblem] {
        var problems: [ContentProblem] = []
        let droppedIDs = Set(document.gearDrops.map(\.itemID))
        let wonItemIDs = droppedIDs.union(document.rewards.map(\.itemID))
        let obtainable = NextWearable.obtainable(gearDrops: document.gearDrops.map { ItemID(rawValue: $0.itemID) })
        // The log fills its pets from the skills, so an item cannot be one.
        let logGroups = ItemLogGroup.allCases.filter { $0 != .pets }.map(\.rawValue)
        var seenIDs: Set<String> = []
        var seenPositions: Set<Int> = []
        for row in document.items {
            let id = row.id
            if !hasItemIDShape(id) {
                problems.append(problem("item", id,
                    "the id must be lowercase letters, digits and underscores, starting with a letter"))
            }
            if seenIDs.contains(id) {
                problems.append(problem("item", id, "the id is used more than once"))
            }
            seenIDs.insert(id)
            if seenPositions.contains(row.position) {
                problems.append(problem("item", id, "position \(row.position) is used more than once"))
            }
            seenPositions.insert(row.position)
            if isBlank(row.name) {
                problems.append(problem("item", id, "name is empty"))
            }
            problems += wordingProblems(table: "item", row: id, field: "name", text: row.name, context: "items", inFights: true)

            let kind = ItemKind(rawValue: row.kind)
            if kind == nil {
                let kinds = ItemKind.allCases.map(\.rawValue).joined(separator: ", ")
                problems.append(problem("item", id, "kind \"\(row.kind)\" must be one of \(kinds)"))
            }

            if let slot = row.slot {
                if WornSlot(rawValue: slot) == nil {
                    let slots = WornSlot.allCases.map(\.rawValue).joined(separator: ", ")
                    problems.append(problem("item", id, "slot \"\(slot)\" must be one of \(slots), or blank"))
                } else if kind == .weapon, slot != WornSlot.weapon.rawValue {
                    problems.append(problem("item", id, "slot \"\(slot)\" must be weapon when kind is weapon"))
                } else if let kind, kind != .weapon, slot == WornSlot.weapon.rawValue {
                    // No fight opens while anything else is worn there.
                    problems.append(problem("item", id, "slot \"weapon\" is only for weapons, and kind is \(kind.rawValue)"))
                }
            } else if kind == .weapon || kind == .armour {
                problems.append(problem("item", id, "slot is blank; weapons and armour must have one"))
            }

            let skill = row.requirementSkill.flatMap { isBlank($0) ? nil : $0 }
            switch (skill, row.requirementLevel) {
            case (nil, nil):
                if kind == .weapon {
                    problems.append(problem("item", id, "requirement_skill is blank; a weapon must ask for a lifting skill and a level"))
                }
            case let (skill?, level?):
                let allowed = kind == .weapon ? Skill.lifting : kind == .armour
                    ? ItemCatalog.armourRequirementSkills(for: ItemID(rawValue: id)) : Skill.allCases
                let names = allowed.map(\.rawValue) + (kind == .weapon ? [] : ["any_lifting"])
                if EquipRequirement(contentSkill: skill, level: level) == nil {
                    problems.append(problem("item", id, "requirement_skill \"\(skill)\" is not a skill"))
                } else if !names.contains(skill) {
                    problems.append(problem("item", id,
                        "requirement_skill \"\(skill)\" must be one of \(names.joined(separator: ", ")) when kind is \(row.kind)"))
                }
                if !(1...99).contains(level) {
                    problems.append(problem("item", id, "requirement_level must be between 1 and 99"))
                }
            case (nil, _?):
                problems.append(problem("item", id, "requirement_level is filled but requirement_skill is blank; fill both or neither"))
            case (_?, nil):
                problems.append(problem("item", id, "requirement_skill is filled but requirement_level is blank; fill both or neither"))
            }

            for (column, value) in [("defence", row.defence), ("heals", row.heals),
                                    ("potion_percent", row.potionPercent), ("sell_price", row.sellPrice)] where value < 0 {
                problems.append(problem("item", id, "\(column) must be 0 or more"))
            }
            // Rope Sandals are worn for the Prayer XP alone.
            if kind == .armour, row.defence == 0, SkillGearRules.live.piece(ItemID(rawValue: id)) == nil {
                problems.append(problem("item", id, "defence is 0; armour must block something"))
            }
            // "Found, not bought", in the item design of 14 October 2026: a
            // rarity means nothing if the shop sells the item.
            if row.soldInShop, droppedIDs.contains(id), kind == .weapon || kind == .armour {
                problems.append(problem("item", id, "sold_in_shop is 1; gear with a gear_drop row is found, not bought, so it must be 0"))
            }
            if let potion = row.potion, PotionEffect(rawValue: potion) == nil {
                problems.append(problem("item", id, "potion \"\(potion)\" must be strength, accuracy or defence, or blank"))
            }
            if isBlank(row.assetName) {
                problems.append(problem("item", id, "asset_name is empty"))
            }

            let damageSkills = ContentList.split(row.damageSkills)
            if kind == .weapon {
                if damageSkills.isEmpty {
                    problems.append(problem("item", id, "damage_skills is blank; a weapon needs one or more lifting skills, such as back|shoulders"))
                }
                for skill in damageSkills where Skill(rawValue: skill)?.isLifting != true {
                    let skills = Skill.lifting.map(\.rawValue).joined(separator: ", ")
                    problems.append(problem("item", id, "damage_skills \"\(skill)\" must be one of \(skills)"))
                }
                if Set(damageSkills).count < damageSkills.count {
                    problems.append(problem("item", id, "damage_skills names a skill more than once"))
                }
            } else if let kind, !damageSkills.isEmpty {
                problems.append(problem("item", id, "damage_skills is filled but kind is \(kind.rawValue), and only weapons have them"))
            }
            if let group = row.logGroup {
                if !logGroups.contains(group) {
                    problems.append(problem("item", id, "log_group \"\(group)\" must be one of \(logGroups.joined(separator: ", ")), or blank"))
                } else if skill != nil, group != ItemLogGroup.monsters.rawValue, !row.logWhenFound,
                          !obtainable.contains(ItemID(rawValue: id)) {
                    // The log would promise it to everybody, while the "Next
                    // to wear" panel knew of no way to come by it.
                    problems.append(problem("item", id, "requirement_skill is filled but the item has no gear_drop row; add one, "
                        + (kind == .weapon ? "" : "ask for no level, ") + "or set log_when_found to 1 if nobody can win it any more"))
                }
            } else if wonItemIDs.contains(id) {
                problems.append(problem("item", id, "log_group is blank; an item with a gear_drop or diary_reward row must have one"))
            }
            if let examine = row.examine {
                problems += wordingProblems(table: "item", row: id, field: "examine text", text: examine, context: "itemDescriptions")
            }
            if let rarity = row.rarity, ItemRarity(rawValue: rarity) == nil {
                let rarities = ItemRarity.allCases.map(\.rawValue).joined(separator: ", ")
                problems.append(problem("item", id, "rarity \"\(rarity)\" must be one of \(rarities), or blank"))
            }
            if let price = row.sellThousandths, let kind {
                problems += priceProblems(price, kind: kind, row: row)
            }
        }
        return problems
    }

    /// The prices Ollie settled on 22 December 2026, and nothing between them.
    private static func priceProblems(_ price: Int64, kind: ItemKind, row: ItemRow) -> [ContentProblem] {
        let isGear = KineticsPrices.isGear(kind)
        // Spare Ironbound Barbells are the one ledger-side thing that sells.
        guard kind != .coin, !row.ledgerSide || kind == .weapon else {
            return [problem("item", row.id, "sell_thousandths is filled, but the shop never trades \(kind == .coin ? "coins" : "a ledger_side item"); leave it blank")]
        }
        let allowed = isGear ? KineticsPrices.gear : KineticsPrices.junk.values.sorted()
        guard allowed.contains(price) else {
            let prices = allowed.map(String.init).joined(separator: ", ")
            return [problem("item", row.id, "sell_thousandths \(price) must be one of \(prices) for \(isGear ? "a weapon or armour" : "anything but weapons and armour"), or blank")]
        }
        guard !isGear, let rarity = row.rarity.flatMap(ItemRarity.init(rawValue:)), let expected = KineticsPrices.junk[rarity], price != expected else { return [] }
        return [problem("item", row.id, "sell_thousandths must be \(expected) when rarity is \(rarity.rawValue)")]
    }

    /// A broken lifting outfit would stop the server starting, so the rules
    /// `OutfitLadder` enforces are checked here first.
    private static func outfitProblems(_ items: [ItemDefinition]) -> [ContentProblem] {
        let outfits = OutfitLadder.liveIDs
        guard items.contains(where: { item in outfits.values.contains { $0.contains(item.id) } }) else { return [] }
        do {
            _ = try OutfitLadder(liveFrom: items)
            return []
        } catch OutfitLadder.Error.needsAnyLiftingLevel(let id) {
            return [problem("item", id.rawValue, "a lifting outfit piece must have requirement_skill any_lifting")]
        } catch OutfitLadder.Error.wrongEasiestLevel(let grade) {
            let level = OutfitRules.current.grades[grade]!.opensAtLevel
            return [problem("item", outfits[grade]![0].rawValue,
                "the easiest piece of this outfit must need level \(level), where workouts start finding it")]
        } catch OutfitLadder.Error.needsOnePieceForEachSlot(let grade) {
            let ids = outfits[grade]!.map(\.rawValue)
            return [problem("item", ids[0], "this outfit needs \(ids.joined(separator: ", ")), "
                + "one each for \(OutfitLadder.slots.map(\.rawValue).joined(separator: ", "))")]
        } catch {
            return [problem("item", "", "the lifting outfits do not fit together: \(error)")]
        }
    }

    // MARK: - Item moves

    /// Rows are walked in file order; the per-weapon "exactly positions 1 and 2"
    /// check then follows in item-row order.
    private static func itemMoveProblems(_ document: ContentDocument) -> [ContentProblem] {
        var problems: [ContentProblem] = []
        let kindByItem = Dictionary(document.items.map { ($0.id, $0.kind) }, uniquingKeysWith: { first, _ in first })
        let firstTypeByItem = Dictionary(document.itemMoves.filter { $0.position == 1 }.map { ($0.itemID, $0.damageType) },
                                         uniquingKeysWith: { first, _ in first })
        var positionsByItem: [String: [Int]] = [:]
        var weaponsWithBadPosition: Set<String> = []
        for row in document.itemMoves {
            let key = "\(row.itemID).\(row.position)"
            if let kind = kindByItem[row.itemID] {
                if kind != ItemKind.weapon.rawValue {
                    problems.append(problem("item_move", key, "item_id \"\(row.itemID)\" has kind \(kind), and only weapons have moves"))
                }
            } else {
                problems.append(problem("item_move", key, "item_id \"\(row.itemID)\" is not an item"))
            }
            if (1...2).contains(row.position) {
                positionsByItem[row.itemID, default: []].append(row.position)
            } else {
                weaponsWithBadPosition.insert(row.itemID)
                problems.append(problem("item_move", key, "position must be 1 or 2"))
            }
            if isBlank(row.name) {
                problems.append(problem("item_move", key, "name is empty"))
            }
            problems += wordingProblems(table: "item_move", row: key, field: "name", text: row.name, context: "items", inFights: true)
            if DamageType(rawValue: row.damageType) == nil {
                let types = DamageType.allCases.map(\.rawValue).joined(separator: ", ")
                problems.append(problem("item_move", key, "damage_type \"\(row.damageType)\" must be one of \(types)"))
            } else if row.position == 2, let first = firstTypeByItem[row.itemID], DamageType(rawValue: first) != nil,
                      row.damageType != first {
                problems.append(problem("item_move", key, "damage_type \"\(row.damageType)\" must match the first attack's, \"\(first)\""))
            }
            if !(1...99).contains(row.power) {
                problems.append(problem("item_move", key, "power must be between 1 and 99"))
            }
            let cost = row.position == 1 ? ItemCatalog.firstMoveStaminaCost : ItemCatalog.secondMoveStaminaCost
            if (1...2).contains(row.position), row.staminaCost != cost {
                problems.append(problem("item_move", key, "stamina_cost must be \(cost) at position \(row.position)"))
            }
            if !(0...100).contains(row.staggerPercent) {
                problems.append(problem("item_move", key, "stagger_percent must be between 0 and 100"))
            }
        }

        for item in document.items where item.kind == ItemKind.weapon.rawValue {
            // A move at a nonsense position is already reported above; saying
            // the weapon is also short of one would only repeat it.
            if weaponsWithBadPosition.contains(item.id) { continue }
            let positions = positionsByItem[item.id, default: []]
            for position in 1...2 {
                switch positions.filter({ $0 == position }).count {
                case 1: break
                case 0: problems.append(problem("item", item.id, "the weapon has no move at position \(position); it needs exactly positions 1 and 2"))
                default: problems.append(problem("item", item.id, "the weapon has more than one move at position \(position); it needs exactly positions 1 and 2"))
                }
            }
        }
        return problems
    }

    // MARK: - Gear drops

    /// Weapons and armour, and the mixing ingredients. Everything else is
    /// refused because these rows are edited by hand: most ledger-side items
    /// turn into XP when used, and one that another workout roll already pays
    /// would drop more often than its approved odds. An ingredient does
    /// nothing until it is mixed. It counts as one only if a recipe needs it,
    /// none makes it, and no other roll pays it.
    private static func gearDropProblems(_ document: ContentDocument) -> [ContentProblem] {
        var problems: [ContentProblem] = []
        let itemsByID = Dictionary(document.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ingredientIDs = ItemRecipeBook(recipes: document.recipes).rawIngredientIDs
            .subtracting(SessionDropTable.default.entries.compactMap(\.itemID))
            .subtracting(FragmentSets.all.map(\.itemID))
        for row in document.gearDrops {
            let id = row.itemID
            if let item = itemsByID[id] {
                let isIngredient = ingredientIDs.contains(ItemID(rawValue: id))
                if !isIngredient && item.kind != ItemKind.weapon.rawValue && item.kind != ItemKind.armour.rawValue {
                    problems.append(problem("gear_drop", id, "item_id \"\(id)\" has kind \(item.kind), and only weapons, armour and mixing ingredients can drop"))
                } else if !isIngredient && item.ledgerSide {
                    problems.append(problem("gear_drop", id, "item_id \"\(id)\" is ledger-side, so it cannot drop into the bag"))
                }
            } else {
                problems.append(problem("gear_drop", id, "item_id \"\(id)\" is not an item"))
            }
            if !row.oneIn.isFinite || row.oneIn < 1 {
                problems.append(problem("gear_drop", id, "one_in must be a number of 1 or more"))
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

    // MARK: - Exercise attribution

    public static let attributionRoles: Set<String> = ["main", "supporting"]
    public static let attributionBases: Set<String> = ["direct", "analogy", "anatomy"]
    public static let attributionConfidences: Set<String> = ["high", "medium", "low"]
    public static let maximumMainMuscles = 3

    private static func attributionProblems(_ document: ContentDocument) -> [ContentProblem] {
        var problems: [ContentProblem] = []
        let skillNames = Skill.lifting.map(\.rawValue).joined(separator: ", ")
        let citationIDs = Set(document.citations.map(\.id))

        var seenTemplates: Set<String> = []
        for row in document.attribution {
            let id = row.templateID
            if id.isEmpty {
                problems.append(problem("exercise_attribution", row.title, "template_id is empty"))
            }
            if !seenTemplates.insert(id).inserted {
                problems.append(problem("exercise_attribution", id, "the template_id is used more than once"))
            }
            if !attributionBases.contains(row.basis) {
                problems.append(problem("exercise_attribution", id,
                    "basis \"\(row.basis)\" must be direct, analogy or anatomy"))
            }
            if !attributionConfidences.contains(row.confidence) {
                problems.append(problem("exercise_attribution", id,
                    "confidence \"\(row.confidence)\" must be high, medium or low"))
            }
        }

        var seenSkills: Set<String> = []
        var mainByTemplate: [String: Set<String>] = [:]
        var supportingByTemplate: [String: Set<String>] = [:]
        for row in document.attributionSkills {
            let key = "\(row.templateID).\(row.skill)"
            if !seenTemplates.contains(row.templateID) {
                problems.append(problem("exercise_attribution_skill", key,
                    "template_id \"\(row.templateID)\" is not in exercise_attribution"))
            }
            let skillKnown = Skill(rawValue: row.skill)?.isLifting == true
            if !skillKnown {
                problems.append(problem("exercise_attribution_skill", key,
                    "skill \"\(row.skill)\" must be one of \(skillNames)"))
            }
            let roleKnown = attributionRoles.contains(row.role)
            if !roleKnown {
                problems.append(problem("exercise_attribution_skill", key,
                    "role \"\(row.role)\" must be main or supporting"))
            }
            if !seenSkills.insert(key).inserted {
                problems.append(problem("exercise_attribution_skill", key,
                    "the skill is listed more than once for this exercise"))
            }
            if skillKnown, roleKnown {
                if row.role == "main" {
                    mainByTemplate[row.templateID, default: []].insert(row.skill)
                } else {
                    supportingByTemplate[row.templateID, default: []].insert(row.skill)
                }
            }
        }
        for row in document.attribution {
            let mains = mainByTemplate[row.templateID]?.count ?? 0
            if mains > maximumMainMuscles {
                problems.append(problem("exercise_attribution", row.templateID,
                    "has \(mains) main muscles in exercise_attribution_skill; at most \(maximumMainMuscles) are allowed"))
            }
            if mains == 0, !(supportingByTemplate[row.templateID] ?? []).isEmpty {
                problems.append(problem("exercise_attribution", row.templateID,
                    "has supporting muscles but no main muscle in exercise_attribution_skill"))
            }
        }

        var seenCitationIDs: Set<String> = []
        for row in document.citations {
            if !hasSlugShapeStartingWithLetter(row.id) {
                problems.append(problem("citation", row.id, "the id must be lowercase letters, digits and hyphens, starting with a letter"))
            }
            if !seenCitationIDs.insert(row.id).inserted {
                problems.append(problem("citation", row.id, "the id is used more than once"))
            }
            if row.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                problems.append(problem("citation", row.id, "title is empty"))
            }
            if !row.url.hasPrefix("https://") {
                problems.append(problem("citation", row.id, "url must start with https://"))
            }
        }

        var seenLinks: Set<String> = []
        var citedTemplates: Set<String> = []
        for row in document.attributionCitations {
            let key = "\(row.templateID).\(row.citationID)"
            if !seenTemplates.contains(row.templateID) {
                problems.append(problem("exercise_attribution_citation", key,
                    "template_id \"\(row.templateID)\" is not in exercise_attribution"))
            }
            if !citationIDs.contains(row.citationID) {
                problems.append(problem("exercise_attribution_citation", key,
                    "citation_id \"\(row.citationID)\" is not in citation"))
            } else {
                citedTemplates.insert(row.templateID)
            }
            if !seenLinks.insert(key).inserted {
                problems.append(problem("exercise_attribution_citation", key, "the citation is listed more than once for this exercise"))
            }
        }
        for row in document.attribution where row.basis == "direct" || row.basis == "analogy" {
            if !citedTemplates.contains(row.templateID) {
                problems.append(problem("exercise_attribution", row.templateID,
                    "basis is \(row.basis) but no citation is listed for it in exercise_attribution_citation"))
            }
        }
        return problems
    }

    // MARK: - Rest facts

    /// What two lines of the strip hold beside "Did you know?" on an iPhone.
    private static let longestRestFact = 70

    private static func restFactProblems(in document: ContentDocument) -> [ContentProblem] {
        var problems: [ContentProblem] = []
        var seenIDs: Set<String> = [], seenTexts: Set<String> = []
        let citationIDs = Set(document.citations.map(\.id))
        for row in document.restFacts {
            func refuse(_ message: String) { problems.append(problem("rest_fact", row.id, message)) }
            if !hasSlugShapeStartingWithLetter(row.id) { refuse("the id must be lowercase letters, digits and hyphens, starting with a letter") }
            if !seenIDs.insert(row.id).inserted { refuse("the id is used more than once") }
            if isBlank(row.text) {
                refuse("text is empty")
            } else {
                if row.text.count > longestRestFact { refuse("the text is \(row.text.count) characters; the strip holds \(longestRestFact)") }
                if !row.text.hasSuffix(".") { refuse("the text must end in a full stop") }
                if !seenTexts.insert(row.text).inserted { refuse("the same text is in another row") }
            }
            if isBlank(row.evidence) { refuse("evidence is empty") }
            if let muscle = row.muscle, Skill(rawValue: muscle)?.isLifting != true {
                refuse("muscle \"\(muscle)\" must be blank or one of \(Skill.lifting.map(\.rawValue).joined(separator: ", "))")
            }
            if !citationIDs.contains(row.citationID) { refuse("citation_id \"\(row.citationID)\" is not in citation") }
            problems += wordingProblems(table: "rest_fact", row: row.id, field: "text", text: row.text, context: "workoutLog")
        }
        return problems
    }

    // MARK: - Wording

    /// `inFights` adds the fight's own, stricter rule, for a name its cards
    /// show too. A word both rules refuse is named once.
    private static func wordingProblems(table: String, row: String, field: String, text: String, context: String,
                                        inFights: Bool = false) -> [ContentProblem] {
        var violations = DisplayCopyPolicy.violations(in: text, context: context)
        if inFights {
            violations += FightSurfaceStyle.violations(in: text).filter { !violations.contains($0) }
        }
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

    /// Item ids use underscores (`plate_flail`), which `SlugShape` refuses.
    /// Scalars are checked directly so a trailing line break cannot slip past.
    private static func hasItemIDShape(_ value: String) -> Bool {
        guard let first = value.unicodeScalars.first, ("a"..."z").contains(first) else { return false }
        return value.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "_" }
    }

    private static func isBlank(_ value: String) -> Bool {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func problem(_ table: String, _ row: String, _ message: String) -> ContentProblem {
        ContentProblem(table: table, row: row, message: message)
    }
}
