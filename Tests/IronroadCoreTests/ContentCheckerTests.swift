import Foundation
import Testing

@testable import IronroadCore

/// `ContentChecker` against small, hand-built documents only — never a real
/// content file, which does not exist yet (Task 3).
@Suite("Content document checker")
struct ContentCheckerTests {

    // MARK: - A valid baseline: one diary, one movement, one task, one reward

    private static let knownItemIDs: Set<String> = ["test-lamp"]

    private static func diary(id: String = "road", position: Int = 1, name: String = "Road",
                               motto: String = "Keep moving forward.", icon: String = "road") -> DiaryRow {
        DiaryRow(id: id, position: position, name: name, motto: motto, icon: icon)
    }

    private static func movement(id: String = "press", types: String = "weight_reps",
                                  allOf: String? = "press") -> MovementRow {
        MovementRow(id: id, types: types, allOf: allOf)
    }

    private static func task(
        id: String = "road.easy.press", diaryID: String = "road", tier: String = "easy", position: Int = 1,
        text: String = "Log a working set of the press.", detail: String? = nil, checkKind: String = "log_lift",
        movement: String? = "press", movements: String? = nil, activities: String? = nil,
        count: Int? = nil, repetitions: Int? = nil, bodyMassRatio: Double? = nil, kilograms: Double? = nil,
        metres: Double? = nil, seconds: Double? = nil, minutes: Double? = nil, windowHours: Double? = nil,
        weeks: Int? = nil
    ) -> DiaryTaskRow {
        DiaryTaskRow(id: id, diaryID: diaryID, tier: tier, position: position, text: text, detail: detail,
                     checkKind: checkKind, movement: movement, movements: movements, activities: activities,
                     count: count, repetitions: repetitions, bodyMassRatio: bodyMassRatio, kilograms: kilograms,
                     metres: metres, seconds: seconds, minutes: minutes, windowHours: windowHours, weeks: weeks)
    }

    private static func reward(diaryID: String = "road", tier: String = "easy", itemID: String = "test-lamp",
                                quantity: Int = 1) -> DiaryRewardRow {
        DiaryRewardRow(diaryID: diaryID, tier: tier, itemID: itemID, quantity: quantity)
    }

    private static func document(
        diaries: [DiaryRow]? = nil, movements: [MovementRow]? = nil,
        tasks: [DiaryTaskRow]? = nil, rewards: [DiaryRewardRow]? = nil,
        schemaVersion: Int = ContentDocument.currentSchemaVersion
    ) -> ContentDocument {
        ContentDocument(schemaVersion: schemaVersion, diaries: diaries ?? [Self.diary()],
                        movements: movements ?? [Self.movement()], tasks: tasks ?? [Self.task()],
                        rewards: rewards ?? [Self.reward()])
    }

    private static func problems(_ document: ContentDocument) -> [String] {
        ContentChecker.problems(in: document, knownItemIDs: Self.knownItemIDs).map(\.description)
    }

    // MARK: - The baseline itself

    @Test("A valid document has no problems")
    func validDocumentHasNoProblems() {
        #expect(Self.problems(Self.document()).isEmpty)
        #expect(ContentChecker.warnings(in: Self.document()).isEmpty)
    }

    // MARK: - One test per row of the checker's message table

    @Test("An unsupported schema version is refused")
    func schema() {
        #expect(Self.problems(Self.document(schemaVersion: 2)) == ["document: schema version 2 is not supported"])
    }

    @Test("A badly shaped diary id is refused")
    func diaryID() {
        // Invalid only by length (41 characters), so the task and reward
        // that must still reference it consistently stay shape-valid
        // themselves — the only way to trip this rule in isolation.
        let longID = String(repeating: "a", count: 41)
        let doc = Self.document(
            diaries: [Self.diary(id: longID)],
            tasks: [Self.task(id: "\(longID).easy.press", diaryID: longID)],
            rewards: [Self.reward(diaryID: longID)]
        )
        #expect(Self.problems(doc) == [
            "diary \(longID): the id must be lowercase letters, digits and hyphens, starting with a letter, at most 40 characters"
        ])
    }

    @Test("A badly shaped task id is refused, including a trailing line break")
    func taskID() {
        let doc = Self.document(tasks: [Self.task(id: "road.easy.press\n")])
        #expect(Self.problems(doc) == [
            "diary_task road.easy.press\n: the id must be \"<diary>.<tier>.<name>\" in lowercase letters, digits and hyphens"
        ])
    }

    @Test("A badly shaped movement id is refused")
    func movementID() {
        let doc = Self.document(movements: [Self.movement(id: "Press")], tasks: [Self.task(movement: "Press")])
        #expect(Self.problems(doc) == [
            "movement Press: the id must be lowercase letters, digits and hyphens, starting with a letter"
        ])
    }

    @Test("A duplicate id is refused in every table that has one")
    func duplicate() {
        let diaryDoc = Self.document(diaries: [Self.diary(), Self.diary(position: 2)])
        #expect(Self.problems(diaryDoc) == ["diary road: the id is used more than once"])

        let movementDoc = Self.document(movements: [Self.movement(), Self.movement()])
        #expect(Self.problems(movementDoc) == ["movement press: the id is used more than once"])

        let taskDoc = Self.document(tasks: [Self.task(), Self.task()])
        #expect(Self.problems(taskDoc) == ["diary_task road.easy.press: the id is used more than once"])

        let rewardDoc = Self.document(rewards: [Self.reward(), Self.reward()])
        #expect(Self.problems(rewardDoc) == ["diary_reward road.easy.test-lamp: the id is used more than once"])
    }

    @Test("A task id whose diary or tier segment disagrees with its row is refused")
    func idVersusRow() {
        let diaryMismatch = Self.document(
            diaries: [Self.diary(), Self.diary(id: "hills", name: "Hills", motto: "Climb higher.", icon: "hills")],
            tasks: [Self.task(), Self.task(id: "road.easy.extra", diaryID: "hills")]
        )
        #expect(Self.problems(diaryMismatch) == [
            "diary_task road.easy.extra: the id says diary \"road\" but diary_id is \"hills\""
        ])

        let tierMismatch = Self.document(
            tasks: [Self.task(), Self.task(id: "road.easy.extra", tier: "medium")]
        )
        #expect(Self.problems(tierMismatch) == [
            "diary_task road.easy.extra: the id says tier \"easy\" but tier is \"medium\""
        ])
    }

    @Test("A tier that is not easy, medium, hard or elite is refused, on a task and on a reward")
    func tier() {
        let taskDoc = Self.document(tasks: [Self.task(), Self.task(id: "road.beginner.extra", tier: "beginner")])
        #expect(Self.problems(taskDoc) == [
            "diary_task road.beginner.extra: tier \"beginner\" must be easy, medium, hard or elite"
        ])

        let rewardDoc = Self.document(rewards: [Self.reward(tier: "beginner")])
        #expect(Self.problems(rewardDoc) == [
            "diary_reward road.beginner.test-lamp: tier \"beginner\" must be easy, medium, hard or elite"
        ])
    }

    @Test("A task or reward that references a diary that does not exist is refused, and so is an unknown movement")
    func references() {
        let badDiaryOnTask = Self.document(
            tasks: [Self.task(), Self.task(id: "nowhere.easy.extra", diaryID: "nowhere")]
        )
        #expect(Self.problems(badDiaryOnTask) == ["diary_task nowhere.easy.extra: diary_id \"nowhere\" is not a diary"])

        let badMovement = Self.document(
            tasks: [Self.task(), Self.task(id: "road.easy.extra", movement: "nosuch")]
        )
        #expect(Self.problems(badMovement) == ["diary_task road.easy.extra: movement \"nosuch\" is not a movement"])

        let badDiaryOnReward = Self.document(rewards: [Self.reward(diaryID: "nowhere")])
        #expect(Self.problems(badDiaryOnReward) == ["diary_reward nowhere.easy.test-lamp: diary_id \"nowhere\" is not a diary"])
    }

    @Test("An unknown check_kind is refused")
    func kind() {
        let doc = Self.document(tasks: [Self.task(checkKind: "not_a_kind")])
        #expect(Self.problems(doc) == ["diary_task road.easy.press: check_kind \"not_a_kind\" is not a kind of check"])
    }

    @Test("An unknown activity kind is refused")
    func activity() {
        let doc = Self.document(tasks: [
            Self.task(), Self.task(id: "road.easy.outing", checkKind: "log_activity", movement: nil,
                                    activities: "running|not_an_activity")
        ])
        #expect(Self.problems(doc) == ["diary_task road.easy.outing: activity \"not_an_activity\" is not an activity kind"])
    }

    @Test("A movement's Hevy type must be recognised, and its type list must not be empty")
    func hevyType() {
        let badType = Self.document(movements: [Self.movement(types: "not_a_type")])
        #expect(Self.problems(badType) == ["movement press: type \"not_a_type\" is not a Hevy exercise type"])

        let emptyTypes = Self.document(movements: [Self.movement(types: "")])
        #expect(Self.problems(emptyTypes) == ["movement press: types is empty"])
    }

    @Test("A missing column the kind needs is refused")
    func missing() {
        let doc = Self.document(tasks: [
            Self.task(), Self.task(id: "road.easy.run-5km", checkKind: "activity_distance", movement: nil,
                                    activities: "running")
        ])
        #expect(Self.problems(doc) == ["diary_task road.easy.run-5km: activity_distance needs metres"])
    }

    @Test("A filled column the kind does not use is refused")
    func extra() {
        let doc = Self.document(tasks: [
            Self.task(), Self.task(id: "road.easy.extra", seconds: 30)
        ])
        #expect(Self.problems(doc) == ["diary_task road.easy.extra: log_lift does not use seconds"])
    }

    @Test("A missing column and an extra column on one row give two problems in column order")
    func columnOrderForMixedProblems() {
        let doc = Self.document(tasks: [
            Self.task(),
            Self.task(id: "road.easy.extra", checkKind: "activity_distance", activities: "running")
            // `movement` (default "press") is left filled but unused by activity_distance;
            // `metres` is left unfilled though activity_distance needs it. `movement` sorts
            // before `metres` in `DiaryTaskColumn.allCases`.
        ])
        #expect(Self.problems(doc) == [
            "diary_task road.easy.extra: activity_distance does not use movement",
            "diary_task road.easy.extra: activity_distance needs metres"
        ])
    }

    @Test("A number must be positive, distinct_lifts needs a count of at least 2, and some kinds need 2 or more entries")
    func numbers() {
        let negative = Self.document(tasks: [
            Self.task(), Self.task(id: "road.easy.extra", checkKind: "hold", seconds: -5)
        ])
        #expect(Self.problems(negative) == ["diary_task road.easy.extra: seconds must be a positive number"])

        // Not just "not negative": `.infinity > 0` is true, so this only
        // stays refused while the `isFinite` check is still there.
        let nonFinite = Self.document(tasks: [
            Self.task(), Self.task(id: "road.easy.extra", checkKind: "activity_distance", movement: nil,
                                    activities: "running", metres: .infinity)
        ])
        #expect(Self.problems(nonFinite) == ["diary_task road.easy.extra: metres must be a positive number"])

        let tooFewLifts = Self.document(tasks: [
            Self.task(), Self.task(id: "road.easy.extra", checkKind: "distinct_lifts", count: 1)
        ])
        #expect(Self.problems(tooFewLifts) == ["diary_task road.easy.extra: distinct_lifts needs a count of at least 2"])

        let tooFewMovements = Self.document(tasks: [
            Self.task(),
            Self.task(id: "road.easy.extra", checkKind: "estimated_total", movement: nil,
                      movements: "press", bodyMassRatio: 5)
        ])
        #expect(Self.problems(tooFewMovements) == ["diary_task road.easy.extra: estimated_total needs at least 2 movements"])

        let tooFewActivities = Self.document(tasks: [
            Self.task(),
            Self.task(id: "road.easy.extra", checkKind: "log_each_activity", movement: nil, activities: "running")
        ])
        #expect(Self.problems(tooFewActivities) == ["diary_task road.easy.extra: log_each_activity needs at least 2 activities"])
    }

    @Test("A movements or activities cell holding only separators refuses as unfilled, not as an unknown reference")
    func listColumnOfOnlySeparators() {
        let blankActivities = Self.document(tasks: [
            Self.task(), Self.task(id: "road.easy.extra", checkKind: "log_activity", movement: nil, activities: " | ")
        ])
        #expect(Self.problems(blankActivities) == ["diary_task road.easy.extra: log_activity needs activities"])

        let blankMovements = Self.document(tasks: [
            Self.task(),
            Self.task(id: "road.easy.extra", checkKind: "estimated_total", movement: nil,
                      movements: " | ", bodyMassRatio: 5)
        ])
        #expect(Self.problems(blankMovements) == ["diary_task road.easy.extra: estimated_total needs movements"])
    }

    @Test("Task text and diary name must not be empty")
    func text() {
        let emptyTaskText = Self.document(tasks: [Self.task(text: "  ")])
        #expect(Self.problems(emptyTaskText) == ["diary_task road.easy.press: text is empty"])

        let emptyDiaryName = Self.document(diaries: [Self.diary(name: " ")])
        #expect(Self.problems(emptyDiaryName) == ["diary road: name is empty"])
    }

    @Test("Task text, task detail, diary name and diary motto all pass through the wording rules")
    func wording() {
        let taskText = Self.document(tasks: [Self.task(text: "Do this in one session.")])
        #expect(Self.problems(taskText) == [
            "diary_task road.easy.press: the text uses \"session\", which the app's wording rules do not allow"
        ])

        let taskDetail = Self.document(tasks: [Self.task(detail: "Do this every session.")])
        #expect(Self.problems(taskDetail) == [
            "diary_task road.easy.press: the detail uses \"session\", which the app's wording rules do not allow"
        ])

        let diaryName = Self.document(diaries: [Self.diary(name: "Squat")])
        #expect(Self.problems(diaryName) == [
            "diary road: the name uses \"squat\", which the app's wording rules do not allow"
        ])

        let diaryMotto = Self.document(diaries: [Self.diary(motto: "Train forever.")])
        #expect(Self.problems(diaryMotto) == [
            "diary road: the motto uses \"train\", which the app's wording rules do not allow"
        ])
    }

    @Test("An icon name must be lowercase letters, digits and hyphens")
    func icon() {
        let doc = Self.document(diaries: [Self.diary(icon: "Road")])
        #expect(Self.problems(doc) == ["diary road: the icon must be lowercase letters, digits and hyphens"])
    }

    @Test("A reward's item must be catalogued, its tier must have tasks, and its quantity must be at least 1")
    func rewards() {
        let unknownItem = Self.document(rewards: [Self.reward(itemID: "unknown-item")])
        #expect(Self.problems(unknownItem) == ["diary_reward road.easy.unknown-item: item \"unknown-item\" is not in the item catalogue"])

        let tierWithNoTasks = Self.document(rewards: [Self.reward(tier: "hard")])
        #expect(Self.problems(tierWithNoTasks) == ["diary_reward road.hard.test-lamp: the hard tier of road has no tasks"])

        let badQuantity = Self.document(rewards: [Self.reward(quantity: 0)])
        #expect(Self.problems(badQuantity) == ["diary_reward road.easy.test-lamp: quantity must be at least 1"])
    }

    @Test("A diary with no tasks at all is refused")
    func emptyDiary() {
        let doc = Self.document(diaries: [Self.diary(), Self.diary(id: "hills", name: "Hills", motto: "Climb higher.", icon: "hills")])
        #expect(Self.problems(doc) == ["diary hills: the diary has no tasks"])
    }

    @Test("A movement that matches nothing in the captured Hevy library is refused; one that matches is not")
    func library() {
        let doc = Self.document()
        #expect(ContentChecker.libraryProblems(in: doc, library: []) == [
            ContentProblem(table: "movement", row: "press", message: "matches no Hevy exercise in the captured library")
        ])

        let template = HevyLibraryTemplate(title: "Bench Press (Barbell)", type: "weight_reps",
                                            primaryMuscleGroup: "chest", isCustom: false)
        #expect(ContentChecker.libraryProblems(in: doc, library: [template]).isEmpty)
        #expect(ContentChecker.matchingTitles(of: Self.movement(), in: [template]) == ["Bench Press (Barbell)"])
    }

    @Test("An accepted title whose tick summary fails the diaries wording tier is refused; a clean title is not")
    func tickWording() {
        // "press" bare is allowed English (`DisplayCopyPolicy`'s top-level
        // doc comment); "session" is a schedule word banned even at the
        // `diaries` record tier, so "Session Press" accepts on the same
        // movement while its would-be tick summary fails the wording scan.
        let doc = Self.document()
        let clean = HevyLibraryTemplate(title: "Widget Press", type: "weight_reps",
                                         primaryMuscleGroup: "shoulders", isCustom: false)
        #expect(ContentChecker.libraryProblems(in: doc, library: [clean]).isEmpty)

        let violating = HevyLibraryTemplate(title: "Session Press", type: "weight_reps",
                                             primaryMuscleGroup: "shoulders", isCustom: false)
        #expect(ContentChecker.libraryProblems(in: doc, library: [violating]) == [
            ContentProblem(table: "movement", row: "press",
                message: "accepts \"Session Press\", whose tick summary would use \"session\", "
                    + "which the app's wording rules do not allow")
        ])
    }

    @Test("An icon outside the app's icon set only warns; warnings list the unknown icon and nothing else")
    func warning() {
        let doc = Self.document(diaries: [Self.diary(icon: "unknown-icon")])
        #expect(Self.problems(doc).isEmpty)
        #expect(ContentChecker.warnings(in: doc) == [
            ContentProblem(table: "diary", row: "road", message: "icon \"unknown-icon\" is not in the app's icon set, so the phone will show a book")
        ])
    }

    // MARK: - ContentList.split

    @Test("ContentList.split trims and drops empty entries, including a pasted trailing newline")
    func splitList() {
        #expect(ContentList.split("a | b|c ") == ["a", "b", "c"])
        #expect(ContentList.split(nil) == [])
        #expect(ContentList.split("") == [])
        #expect(ContentList.split("   ") == [])
        // A trailing newline must not survive into the entry: left as
        // "chest\n" rather than "chest", it would no longer equal the
        // excluded muscle group it was meant to exclude.
        #expect(ContentList.split("chest\n|back") == ["chest", "back"])
        #expect(ContentList.split(" | ") == [])
    }
}
