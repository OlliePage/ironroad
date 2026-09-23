import Foundation
import IronroadCore

/// Builds a `ContentDocument` from today's hard-coded Swift catalogue
/// (`LegacyDiaryCatalogue`, `DiaryCopy`, `DiaryRewards`, `DiaryMovements`),
/// so the published list starts identical to what is live today.
///
/// Temporary: `convert-legacy`, the one command that calls this, is deleted
/// in Task 4 once every call site reads the content document instead of
/// these Swift statics, and this file goes with it.
public enum LegacyConversion {
    /// Relative to the repository root, which every `ironroad-content`
    /// command already assumes it runs from (`ContentFile.defaultPath` is
    /// the same kind of path) — the same file `DiaryMovementsTests` pins
    /// every matcher against.
    public static let fixturePath = "qa/fixtures/exercise-templates.json"

    /// Builds the document. `note` receives one line for every matcher
    /// exact title the captured Hevy library does not contain (ruling 7 of
    /// the task brief): that title is written lowercased, as given, rather
    /// than failing the conversion outright — a fixture gap is a fixture
    /// problem, not a reason to block moving today's list into the file.
    public static func document(note: (String) -> Void = { _ in }) throws -> ContentDocument {
        let library = try loadLibrary()
        // First fixture title wins on a lowercase collision; none is
        // expected in a real Hevy library, but a deterministic pick beats a
        // dictionary-literal crash either way.
        let originalCase = Dictionary(
            library.map { ($0.title.lowercased(), $0.title) }, uniquingKeysWith: { first, _ in first })

        let diaries = DiaryID.legacyAll.enumerated().map { index, diary in
            DiaryRow(id: diary.rawValue, position: index + 1, name: DiaryCopy.name(diary),
                     motto: DiaryCopy.motto(diary), icon: icon(for: diary))
        }

        let movements = DiaryMovements.all.map { matcher -> MovementRow in
            let exactTitles = matcher.exactTitles.map { lowered -> String in
                if let original = originalCase[lowered] { return original }
                note("movement \(matcher.id): exact title \"\(lowered)\" is not in \(fixturePath), written as given")
                return lowered
            }
            return MovementRow(
                id: matcher.id,
                types: matcher.types.sorted().joined(separator: "|"),
                anyOf: joined(matcher.anyOf),
                allOf: joined(matcher.allOf),
                noneOf: joined(matcher.noneOf),
                exactTitles: joined(exactTitles),
                primaryMuscles: matcher.primaryMuscleGroups.map { $0.sorted().joined(separator: "|") },
                excludedPrimaryMuscles: joined(matcher.excludedPrimaryMuscleGroups.sorted()),
                anyTitle: matcher.anyTitle)
        }

        // Position counts from 1 within each (diary, tier): `.tasks` is
        // already every diary's own array concatenated tier by tier, so a
        // running counter keyed by "diary.tier" reproduces that order
        // without re-deriving it.
        var positionInTier: [String: Int] = [:]
        let tasks = LegacyDiaryCatalogue.tasks.map { task -> DiaryTaskRow in
            let key = "\(task.diary.rawValue).\(task.tier.rawValue)"
            let position = (positionInTier[key] ?? 0) + 1
            positionInTier[key] = position
            let columns = requirementColumns(for: task.requirement)
            return DiaryTaskRow(
                id: task.id, diaryID: task.diary.rawValue, tier: task.tier.rawValue, position: position,
                text: task.text, detail: task.detail, checkKind: columns.checkKind, movement: columns.movement,
                movements: columns.movements, activities: columns.activities, count: columns.count,
                repetitions: columns.repetitions, bodyMassRatio: columns.bodyMassRatio,
                kilograms: columns.kilograms, metres: columns.metres, seconds: columns.seconds,
                minutes: columns.minutes, windowHours: columns.windowHours, weeks: columns.weeks)
        }

        let rewards = DiaryID.legacyAll.flatMap { diary in
            DiaryTier.allCases.flatMap { tier in
                DiaryRewards.items(diary: diary, tier: tier).map { itemID in
                    DiaryRewardRow(diaryID: diary.rawValue, tier: tier.rawValue, itemID: itemID.rawValue, quantity: 1)
                }
            }
        }

        return ContentDocument(diaries: diaries, movements: movements, tasks: tasks, rewards: rewards)
    }

    // MARK: - Diary icons (ruling 7)

    private static func icon(for diary: DiaryID) -> String {
        switch diary {
        case .barbell: "barbell"
        case .dumbbell: "dumbbell"
        case .calisthenics: "rings"
        case .road: "road"
        case .hills: "hills"
        case .water: "water"
        case .mobility: "lotus"
        default: "book"
        }
    }

    private static func joined(_ values: [String]) -> String? {
        values.isEmpty ? nil : values.joined(separator: "|")
    }

    // MARK: - Requirement -> row columns

    /// Every column a converted `diary_task` row can carry, before it is
    /// folded into a `DiaryTaskRow`. `checkKind` is the only one every case
    /// below must set; everything else defaults to unset, matching a real
    /// row, which fills only the columns its kind names.
    private struct RequirementColumns {
        let checkKind: String
        var movement: String?
        var movements: String?
        var activities: String?
        var count: Int?
        var repetitions: Int?
        var bodyMassRatio: Double?
        var kilograms: Double?
        var metres: Double?
        var seconds: Double?
        var minutes: Double?
        var windowHours: Double?
        var weeks: Int?
    }

    /// The inverse of `DiaryCheckKind.requirement(for:movements:)`
    /// (`Sources/IronroadCore/Content/DiaryCheckKind.swift`): one case here
    /// per case there, filling the same columns its kind names. Repetition
    /// counts round-trip through `Int(_:)` because every legacy value is a
    /// whole number to begin with; seconds ÷ 60 → minutes and window
    /// seconds ÷ 3,600 → hours invert that file's own × 60 / × 3,600.
    private static func requirementColumns(for requirement: DiaryRequirement) -> RequirementColumns {
        switch requirement {
        case .logLift(let movement):
            return RequirementColumns(checkKind: DiaryCheckKind.logLift.rawValue, movement: movement.id)
        case .distinctLifts(let movement, let count):
            return RequirementColumns(
                checkKind: DiaryCheckKind.distinctLifts.rawValue, movement: movement.id, count: count)
        case .repetitionsInSet(let movement, let repetitions):
            return RequirementColumns(
                checkKind: DiaryCheckKind.repsInOneSet.rawValue, movement: movement.id, repetitions: Int(repetitions))
        case .loadForRepetitions(let movement, let bodyMassRatio, let repetitions):
            return RequirementColumns(
                checkKind: DiaryCheckKind.loadForReps.rawValue, movement: movement.id,
                repetitions: Int(repetitions), bodyMassRatio: bodyMassRatio)
        case .addedLoadForRepetitions(let movement, let bodyMassRatio, let repetitions):
            return RequirementColumns(
                checkKind: DiaryCheckKind.addedLoadForReps.rawValue, movement: movement.id,
                repetitions: Int(repetitions), bodyMassRatio: bodyMassRatio)
        case .estimatedMax(let movement, let bodyMassRatio):
            return RequirementColumns(
                checkKind: DiaryCheckKind.estimatedMax.rawValue, movement: movement.id, bodyMassRatio: bodyMassRatio)
        case .estimatedTotal(let movements, let bodyMassRatio):
            return RequirementColumns(
                checkKind: DiaryCheckKind.estimatedTotal.rawValue,
                movements: movements.map(\.id).joined(separator: "|"), bodyMassRatio: bodyMassRatio)
        case .holdSeconds(let movement, let seconds):
            return RequirementColumns(checkKind: DiaryCheckKind.hold.rawValue, movement: movement.id, seconds: seconds)
        case .volumeInSitting(let movement, let kilograms):
            return RequirementColumns(
                checkKind: DiaryCheckKind.volumeInOneSitting.rawValue, movement: movement.id, kilograms: kilograms)
        case .lifetimeVolume(let movement, let kilograms):
            return RequirementColumns(
                checkKind: DiaryCheckKind.totalVolume.rawValue, movement: movement.id, kilograms: kilograms)
        case .lifetimeRepetitions(let movement, let repetitions):
            return RequirementColumns(
                checkKind: DiaryCheckKind.totalReps.rawValue, movement: movement.id, repetitions: Int(repetitions))
        case .logOuting(let kinds):
            return RequirementColumns(checkKind: DiaryCheckKind.logActivity.rawValue, activities: activities(kinds))
        case .logEachOuting(let groups):
            return RequirementColumns(
                checkKind: DiaryCheckKind.logEachActivity.rawValue, activities: joined(groups.flatMap(activityList)))
        case .outingDistance(let kinds, let metres):
            return RequirementColumns(
                checkKind: DiaryCheckKind.activityDistance.rawValue, activities: activities(kinds), metres: metres)
        case .outingPace(let kinds, let metres, let seconds):
            return RequirementColumns(
                checkKind: DiaryCheckKind.activityPace.rawValue, activities: activities(kinds), metres: metres,
                minutes: seconds / 60)
        case .outingDuration(let kinds, let seconds):
            return RequirementColumns(
                checkKind: DiaryCheckKind.activityDuration.rawValue, activities: activities(kinds), minutes: seconds / 60)
        case .outingAscent(let kinds, let metres):
            return RequirementColumns(
                checkKind: DiaryCheckKind.activityClimb.rawValue, activities: activities(kinds), metres: metres)
        case .totalDistance(let kinds, let metres):
            return RequirementColumns(
                checkKind: DiaryCheckKind.totalDistance.rawValue, activities: activities(kinds), metres: metres)
        case .totalDuration(let kinds, let seconds):
            return RequirementColumns(
                checkKind: DiaryCheckKind.totalDuration.rawValue, activities: activities(kinds), minutes: seconds / 60)
        case .totalAscent(let kinds, let metres):
            return RequirementColumns(
                checkKind: DiaryCheckKind.totalClimb.rawValue, activities: activities(kinds), metres: metres)
        case .ascentWithin(let kinds, let metres, let windowSeconds):
            return RequirementColumns(
                checkKind: DiaryCheckKind.climbWithin.rawValue, activities: activities(kinds), metres: metres,
                windowHours: windowSeconds / 3_600)
        case .weeksInARow(let kinds, let weeks, let minimumSecondsPerWeek):
            return RequirementColumns(
                checkKind: DiaryCheckKind.weeksInARow.rawValue, activities: activities(kinds),
                minutes: minimumSecondsPerWeek / 60, weeks: weeks)
        }
    }

    /// `DiaryOutingKind.allCases` order (ruling 7), not alphabetical or set
    /// iteration order — this is what makes the same input convert to the
    /// same file byte-for-byte on every run.
    private static func activityList(_ kinds: Set<DiaryOutingKind>) -> [String] {
        DiaryOutingKind.allCases.filter { kinds.contains($0) }.map(\.rawValue)
    }

    private static func activities(_ kinds: Set<DiaryOutingKind>) -> String? {
        joined(activityList(kinds))
    }

    // MARK: - The Hevy library fixture

    private struct FixtureTemplate: Decodable {
        let title: String
        let type: String?
        let primaryMuscleGroup: String?
        let isCustom: Bool

        enum CodingKeys: String, CodingKey {
            case title, type
            case primaryMuscleGroup = "primary_muscle_group"
            case isCustom = "is_custom"
        }
    }

    private static func loadLibrary() throws -> [HevyLibraryTemplate] {
        let url = URL(fileURLWithPath: fixturePath)
        let templates = try JSONDecoder().decode([FixtureTemplate].self, from: Data(contentsOf: url))
        return templates.map {
            HevyLibraryTemplate(
                title: $0.title, type: $0.type, primaryMuscleGroup: $0.primaryMuscleGroup, isCustom: $0.isCustom)
        }
    }
}
