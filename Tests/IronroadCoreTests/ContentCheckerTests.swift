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

    @Test("Rides, indoor rides and mindful time are activity kinds a task may name")
    func rideAndMindfulActivities() {
        let doc = Self.document(tasks: [
            Self.task(),
            Self.task(id: "road.easy.ride", text: "Log a ride.", checkKind: "log_activity", movement: nil,
                      activities: "cycling|indoorCycling"),
            Self.task(id: "road.easy.mindful", text: "Log some mindful time.", checkKind: "log_activity", movement: nil,
                      activities: "mindful")
        ])
        #expect(Self.problems(doc).isEmpty)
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

    // MARK: - Items, item moves and gear drops

    private static func item(
        id: String = "test_sword", position: Int = 10, kind: String = "weapon", slot: String? = "weapon",
        requirementSkill: String? = "chest", requirementLevel: Int? = 5, defence: Int = 0, heals: Int = 0,
        potion: String? = nil, potionPercent: Int = 0, sellPrice: Int = 20, ledgerSide: Bool = false,
        assetName: String = "Item_test_sword", name: String = "Test item",
        damageSkills: String? = "back|shoulders", logGroup: String? = "workouts",
        examine: String? = nil, rarity: String? = nil, soldInShop: Bool = false, sellThousandths: Int64? = nil
    ) -> ItemRow {
        ItemRow(id: id, position: position, name: name, kind: kind, slot: slot,
                requirementSkill: requirementSkill, requirementLevel: requirementLevel, defence: defence,
                heals: heals, potion: potion, potionPercent: potionPercent, sellPrice: sellPrice,
                ledgerSide: ledgerSide, soldInShop: soldInShop, assetName: assetName,
                damageSkills: damageSkills, logGroup: logGroup, examine: examine, rarity: rarity,
                sellThousandths: sellThousandths)
    }

    private static func helm(id: String = "test_helm", position: Int = 20, slot: String = "head",
                              requirementSkill: String? = nil, defence: Int = 3, damageSkills: String? = nil,
                              logGroup: String? = "workouts") -> ItemRow {
        item(id: id, position: position, kind: "armour", slot: slot, requirementSkill: requirementSkill,
             requirementLevel: requirementSkill == nil ? nil : 5, defence: defence, assetName: "Item_test_helm",
             damageSkills: damageSkills, logGroup: logGroup)
    }

    /// A first attack costs 1 and a second 2 unless a test says otherwise.
    private static func move(itemID: String = "test_sword", position: Int, name: String = "Cut", power: Int = 10,
                              damageType: String = "slash", staminaCost: Int? = nil,
                              staggerPercent: Int = 0) -> ItemMoveRow {
        ItemMoveRow(itemID: itemID, position: position, name: name, power: power, damageType: damageType,
                    staminaCost: staminaCost ?? (position == 1 ? 1 : 2), staggerPercent: staggerPercent)
    }

    private static let swordMoves = [move(position: 1), move(position: 2)]
    private static let swordDrop = GearDropRow(itemID: "test_sword", oneIn: 40)

    private static func itemDocument(
        items: [ItemRow]? = nil, moves: [ItemMoveRow]? = nil, drops: [GearDropRow]? = nil,
        rewards: [DiaryRewardRow]? = nil
    ) -> ContentDocument {
        ContentDocument(
            diaries: [Self.diary()], movements: [Self.movement()], tasks: [Self.task()],
            rewards: rewards ?? [Self.reward(itemID: "test_helm")],
            items: items ?? [Self.item(), Self.helm()], itemMoves: moves ?? Self.swordMoves,
            gearDrops: drops ?? [Self.swordDrop])
    }

    @Test("A small valid item document has no problems")
    func validItemDocument() {
        #expect(Self.problems(Self.itemDocument()).isEmpty)
    }

    @Test("The whole built-in catalogue, laid out as content rows, has no problems")
    func builtInCatalogueIsValid() {
        let items = ItemCatalog.all.enumerated().map { index, item in
            ItemRow(
                id: item.id.rawValue, position: (index + 1) * 10, name: item.name, kind: item.kind.rawValue,
                slot: item.slot?.rawValue, requirementSkill: item.requirement.map { $0.skill?.rawValue ?? "any_lifting" },
                requirementLevel: item.requirement?.level, setID: item.setID, defence: item.defence,
                heals: item.heals, potion: item.potion?.rawValue, potionPercent: item.potionPercent,
                sellPrice: item.sellPrice, ledgerSide: item.ledgerSide, twoHanded: item.twoHanded,
                soldInShop: item.soldInShop, assetName: item.assetName,
                damageSkills: DamageSkills.byWeapon[item.id]?.map(\.rawValue).joined(separator: "|"),
                logGroup: ItemLogCatalogue.slot(withID: item.id.rawValue)?.group.rawValue,
                logWhenFound: ItemLogCatalogue.slot(withID: item.id.rawValue)?.hiddenUntilFound ?? false,
                examine: ItemExamine.text(for: item.id), rarity: ItemCatalog.rarity(of: item.id)?.rawValue)
        }
        let moves = ItemCatalog.all.flatMap { item in
            item.moves.enumerated().map { index, move in
                ItemMoveRow(itemID: item.id.rawValue, position: index + 1, name: move.name, power: move.power,
                            damageType: move.type.rawValue, staminaCost: move.staminaCost,
                            staggerPercent: move.staggerPercent)
            }
        }
        let drops = (GearDropTable.builtIn.entries + GearDropTable.builtInSkillGear.entries).map { GearDropRow(itemID: $0.itemID.rawValue, oneIn: $0.oneIn) }
        let doc = ContentDocument(diaries: [Self.diary()], movements: [Self.movement()], tasks: [Self.task()],
                                  rewards: [Self.reward(itemID: items[0].id)], items: items, itemMoves: moves,
                                  gearDrops: drops)
        #expect(Self.problems(doc) == [])
    }

    @Test("A diary reward naming an item absent from the document's items is refused")
    func rewardNamesItemMissingFromItems() {
        let doc = Self.itemDocument(rewards: [Self.reward(itemID: "test-lamp")])
        #expect(Self.problems(doc) == ["diary_reward road.easy.test-lamp: item \"test-lamp\" is not in the item catalogue"])
    }

    @Test("An item id must be non-empty, lowercase letters, digits and underscores, starting with a letter")
    func itemIDShape() {
        for bad in ["", "Test_sword", "1sword", "test-sword", "test_sword\n"] {
            let doc = Self.itemDocument(items: [Self.item(id: bad), Self.helm()], moves: [], drops: [],
                                        rewards: [Self.reward(itemID: "test_helm")])
            // The weapon has no moves either; only the id shape is under test.
            let shape = ContentChecker.problems(in: doc, knownItemIDs: Self.knownItemIDs).filter { $0.message.hasPrefix("the id must be") }
            #expect(shape == [ContentProblem(table: "item", row: bad,
                message: "the id must be lowercase letters, digits and underscores, starting with a letter")],
                    "id \(bad.debugDescription)")
        }
    }

    @Test("A duplicate item id and a duplicate item position are each refused")
    func itemDuplicates() {
        let dupID = Self.itemDocument(items: [Self.item(), Self.item(position: 30), Self.helm()])
        #expect(Self.problems(dupID) == ["item test_sword: the id is used more than once"])
        let dupPosition = Self.itemDocument(items: [Self.item(), Self.helm(position: 10)])
        #expect(Self.problems(dupPosition) == ["item test_helm: position 10 is used more than once"])
    }

    @Test("An unknown item kind is refused")
    func itemKind() {
        let doc = Self.itemDocument(items: [Self.item(), Self.helm(), Self.item(id: "odd", position: 30, kind: "trinket", slot: nil, requirementSkill: nil, requirementLevel: nil)])
        #expect(Self.problems(doc).count == 1)
        #expect(Self.problems(doc)[0].hasPrefix("item odd: kind \"trinket\" must be one of weapon, armour, food"))
    }

    @Test("A slot must be a worn slot, and weapons and armour must have one")
    func itemSlot() {
        let unknown = Self.itemDocument(items: [Self.item(slot: "elbow"), Self.helm()])
        #expect(Self.problems(unknown).count == 1)
        #expect(Self.problems(unknown)[0].hasPrefix("item test_sword: slot \"elbow\" must be one of head, cape"))

        let missingWeapon = Self.itemDocument(items: [Self.item(slot: nil), Self.helm()])
        #expect(Self.problems(missingWeapon) == ["item test_sword: slot is blank; weapons and armour must have one"])
        let missingArmour = Self.itemDocument(items: [Self.item(), ItemRow(id: "test_helm", position: 20, name: "Helm", kind: "armour", defence: 3, sellPrice: 1, assetName: "Item_test_helm", logGroup: "workouts")])
        #expect(Self.problems(missingArmour) == ["item test_helm: slot is blank; weapons and armour must have one"])
    }

    /// No fight opens while the weapon slot holds something that is not one.
    @Test("A weapon goes in the weapon slot, and nothing else does")
    func weaponSlot() {
        let worn = Self.itemDocument(items: [Self.item(slot: "head"), Self.helm()])
        #expect(Self.problems(worn) == ["item test_sword: slot \"head\" must be weapon when kind is weapon"])
        let held = Self.itemDocument(items: [Self.item(), Self.helm(slot: "weapon")])
        #expect(Self.problems(held) == ["item test_helm: slot \"weapon\" is only for weapons, and kind is armour"])
        let banner = ItemRow(id: "test_banner", position: 30, name: "Banner", kind: "cosmetic", slot: "weapon", sellPrice: 0, assetName: "Item_test_banner")
        #expect(Self.problems(Self.itemDocument(items: [Self.item(), Self.helm(), banner]))
            == ["item test_banner: slot \"weapon\" is only for weapons, and kind is cosmetic"])
    }

    @Test("A food or cosmetic with no slot is fine, and an item with no requirement is fine")
    func itemSlotAndRequirementOptional() {
        let food = ItemRow(id: "test_bread", position: 30, name: "Bread", kind: "food", heals: 3, sellPrice: 2, assetName: "Item_test_bread")
        let cosmetic = ItemRow(id: "test_hat", position: 40, name: "Hat", kind: "cosmetic", sellPrice: 2, assetName: "Item_test_hat")
        #expect(Self.problems(Self.itemDocument(items: [Self.item(), Self.helm(), food, cosmetic])).isEmpty)
    }

    @Test("A requirement needs both its skill and its level, a real skill, and a level from 1 to 99")
    func itemRequirement() {
        let levelOnly = Self.itemDocument(items: [Self.item(requirementSkill: nil), Self.helm()])
        #expect(Self.problems(levelOnly) == ["item test_sword: requirement_level is filled but requirement_skill is blank; fill both or neither"])
        let skillOnly = Self.itemDocument(items: [Self.item(requirementLevel: nil), Self.helm()])
        #expect(Self.problems(skillOnly) == ["item test_sword: requirement_skill is filled but requirement_level is blank; fill both or neither"])
        // A weapon's damage follows the skill it names, so it must name one.
        let anyLifting = Self.problems(Self.itemDocument(items: [Self.item(requirementSkill: "any_lifting"), Self.helm()]))
        #expect(anyLifting.count == 1 && anyLifting[0].hasPrefix("item test_sword: requirement_skill \"any_lifting\" must be one of chest"))
        let badSkill = Self.itemDocument(items: [Self.item(requirementSkill: "swimming"), Self.helm()])
        #expect(Self.problems(badSkill) == ["item test_sword: requirement_skill \"swimming\" is not a skill"])
        for level in [0, 100] {
            let badLevel = Self.itemDocument(items: [Self.item(requirementLevel: level), Self.helm()])
            #expect(Self.problems(badLevel) == ["item test_sword: requirement_level must be between 1 and 99"])
        }
    }

    @Test("A broken lifting outfit is refused here, not when the server starts")
    func outfitRows() throws {
        let content = try JSONDecoder().decode(ContentDocument.self, from: Data(BuiltInContent.json.utf8))
        let pieces = OutfitLadder.liveIDs.values.joined().map(\.rawValue)
        let rows = content.items.filter { pieces.contains($0.id) }
        #expect(rows.count == 20)
        func problems(changing id: String, _ edit: (inout ItemRow) -> Void) -> [String] {
            Self.problems(Self.itemDocument(items: [Self.item(id: "test_sword", position: 1), Self.helm(position: 2)] + rows.map { row in
                var row = row
                if row.id == id { edit(&row) }
                return row
            }))
        }
        #expect(problems(changing: "") { _ in }.isEmpty)
        #expect(problems(changing: "plate_cuirass") { $0.requirementSkill = "endurance" }
            == ["item plate_cuirass: a lifting outfit piece must have requirement_skill any_lifting"])
        #expect(problems(changing: "ironbound_headguard") { $0.requirementLevel = 21 }
            == ["item ironbound_headguard: the easiest piece of this outfit must need level 20, where workouts start finding it"])
        #expect(problems(changing: "plate_sabatons") { $0.slot = "ring" }
            == ["item plate_helm: this outfit needs plate_helm, plate_cuirass, plate_greaves, plate_gauntlets, plate_sabatons, "
                + "one each for head, body, legs, hands, feet"])
    }

    @Test("A weapon must ask for a lifting skill and a level")
    func weaponRequirement() {
        let free = Self.itemDocument(items: [Self.item(requirementSkill: nil, requirementLevel: nil), Self.helm()])
        #expect(Self.problems(free) == ["item test_sword: requirement_skill is blank; a weapon must ask for a lifting skill and a level"])
        let lifting = "chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, core"
        for skill in ["endurance", "prayer"] {
            let doc = Self.itemDocument(items: [Self.item(requirementSkill: skill), Self.helm()])
            #expect(Self.problems(doc) == ["item test_sword: requirement_skill \"\(skill)\" must be one of \(lifting) when kind is weapon"])
        }
    }

    /// Prayer is Ollie's exception of 24 September 2026.
    @Test("Armour asks for Endurance, Flexibility, Prayer or any lifting skill, or for nothing")
    func armourRequirement() {
        func asking(for skill: String?) -> [String] {
            Self.problems(Self.itemDocument(items: [Self.item(), Self.helm(requirementSkill: skill)],
                                            drops: [Self.swordDrop, GearDropRow(itemID: "test_helm", oneIn: 40)]))
        }
        for skill in [nil, "endurance", "flexibility", "prayer", "any_lifting"] { #expect(asking(for: skill) == [], "\(skill ?? "nothing")") }
        for skill in ["chest", "conditioning"] {
            #expect(asking(for: skill) == ["item test_helm: requirement_skill \"\(skill)\" must be one of endurance, flexibility, prayer, any_lifting when kind is armour"])
        }
    }

    /// The rule `NextWearableTests.sourcesAgreeWithTheItemLog` holds the
    /// shipped items to: the log and the "Next to wear" panel both promise
    /// that such a piece can be found.
    @Test("An item the log lists for everybody may ask for a level only if workouts drop it")
    func requirementNeedsADrop() {
        #expect(Self.problems(Self.itemDocument(drops: []))
            == ["item test_sword: requirement_skill is filled but the item has no gear_drop row; add one, or set log_when_found to 1 if nobody can win it any more"])
        let prize = Self.itemDocument(items: [Self.item(), Self.helm(requirementSkill: "endurance")],
                                      rewards: [Self.reward(itemID: "test_helm")])
        #expect(Self.problems(prize)
            == ["item test_helm: requirement_skill is filled but the item has no gear_drop row; add one, ask for no level, or set log_when_found to 1 if nobody can win it any more"])

        var retired = Self.itemDocument(drops: [])
        retired.items[0].logWhenFound = true
        #expect(Self.problems(retired) == [])
        // A creature drops it, which is Swift's business and not a row's.
        #expect(Self.problems(Self.itemDocument(items: [Self.item(logGroup: "monsters"), Self.helm()], drops: [])) == [])
        // The Equipment Pilot pays this one, so it needs no row either.
        let axe = Self.item(id: "wood_axe", logGroup: "workouts")
        let moves = [Self.move(itemID: "wood_axe", position: 1), Self.move(itemID: "wood_axe", position: 2)]
        #expect(Self.problems(Self.itemDocument(items: [axe, Self.helm()], moves: moves, drops: [])) == [])
    }

    @Test("A piece of armour blocks something")
    func armourDefence() {
        let doc = Self.itemDocument(items: [Self.item(), Self.helm(defence: 0)])
        #expect(Self.problems(doc) == ["item test_helm: defence is 0; armour must block something"])
    }

    @Test("Defence, heals, potion percent and sell price may not be negative")
    func itemNumbers() {
        let cases: [(String, ItemRow)] = [
            ("defence", Self.item(defence: -1)), ("heals", Self.item(heals: -1)),
            ("potion_percent", Self.item(potionPercent: -1)), ("sell_price", Self.item(sellPrice: -1)),
        ]
        for (column, row) in cases {
            let doc = Self.itemDocument(items: [row, Self.helm()])
            #expect(Self.problems(doc) == ["item test_sword: \(column) must be 0 or more"])
        }
    }

    @Test("A price in Kinetics must be one that was settled, and match the rarity of anything but gear")
    func itemPrices() {
        func pie(_ price: Int64?, rarity: String? = nil, kind: String = "food", ledgerSide: Bool = false) -> [String] {
            let row = Self.item(id: "test_pie", position: 30, kind: kind, slot: nil, requirementSkill: nil, requirementLevel: nil,
                                heals: kind == "food" ? 5 : 0, ledgerSide: ledgerSide, damageSkills: nil, rarity: rarity,
                                sellThousandths: price)
            return Self.problems(Self.itemDocument(items: [Self.item(), Self.helm(), row])).filter { $0.contains("sell_thousandths") }
        }
        #expect(pie(nil) == [] && pie(500) == [] && pie(500, rarity: "uncommon") == [])
        #expect(pie(300) == ["item test_pie: sell_thousandths 300 must be one of 250, 500, 1000 for anything but weapons and armour, or blank"])
        #expect(pie(250, rarity: "rare") == ["item test_pie: sell_thousandths must be 1000 when rarity is rare"])
        #expect(pie(250, kind: "coin") == ["item test_pie: sell_thousandths is filled, but the shop never trades coins; leave it blank"])
        #expect(pie(250, ledgerSide: true) == ["item test_pie: sell_thousandths is filled, but the shop never trades a ledger_side item; leave it blank"])

        let sword = Self.itemDocument(items: [Self.item(sellThousandths: 500), Self.helm()])
        #expect(Self.problems(sword) == ["item test_sword: sell_thousandths 500 must be one of 2000, 4000, 8000 for a weapon or armour, or blank"])
        #expect(Self.problems(Self.itemDocument(items: [Self.item(sellThousandths: 4_000), Self.helm()])) == [])
    }

    @Test("A potion effect must be a known one, and the asset name may not be empty")
    func itemPotionAndAsset() {
        let potion = Self.itemDocument(items: [Self.item(potion: "luck"), Self.helm()])
        #expect(Self.problems(potion) == ["item test_sword: potion \"luck\" must be strength, accuracy or defence, or blank"])
        let asset = Self.itemDocument(items: [Self.item(assetName: "  "), Self.helm()])
        #expect(Self.problems(asset) == ["item test_sword: asset_name is empty"])
        #expect(Self.problems(Self.itemDocument(items: [Self.item(potion: "strength"), Self.helm()])).isEmpty)
    }

    @Test("A move must name a weapon that exists")
    func moveItem() {
        let unknown = Self.itemDocument(moves: Self.swordMoves + [Self.move(itemID: "ghost", position: 1)])
        #expect(Self.problems(unknown) == ["item_move ghost.1: item_id \"ghost\" is not an item"])
        let notWeapon = Self.itemDocument(moves: Self.swordMoves + [Self.move(itemID: "test_helm", position: 1)])
        #expect(Self.problems(notWeapon) == ["item_move test_helm.1: item_id \"test_helm\" has kind armour, and only weapons have moves"])
    }

    @Test("A move's position, damage type, power, stamina and stagger are each held to their range")
    func moveColumns() {
        func broken(_ replacement: ItemMoveRow) -> [String] {
            Self.problems(Self.itemDocument(moves: [Self.move(position: 1), replacement]))
        }
        #expect(broken(Self.move(position: 3)) == ["item_move test_sword.3: position must be 1 or 2"])
        #expect(broken(Self.move(position: 2, damageType: "frost")).count == 1)
        #expect(broken(Self.move(position: 2, damageType: "frost"))[0].hasPrefix("item_move test_sword.2: damage_type \"frost\" must be one of crush"))
        #expect(broken(Self.move(position: 2, power: 0)) == ["item_move test_sword.2: power must be between 1 and 99"])
        #expect(broken(Self.move(position: 2, power: 100)) == ["item_move test_sword.2: power must be between 1 and 99"])
        for cost in [0, 1, 3] {
            #expect(broken(Self.move(position: 2, staminaCost: cost)) == ["item_move test_sword.2: stamina_cost must be 2 at position 2"])
        }
        #expect(broken(Self.move(position: 2, staggerPercent: -1)) == ["item_move test_sword.2: stagger_percent must be between 0 and 100"])
        #expect(broken(Self.move(position: 2, staggerPercent: 101)) == ["item_move test_sword.2: stagger_percent must be between 0 and 100"])
    }

    @Test("A weapon's first attack is its cheap one, and both do one type of damage")
    func attacksBelongTogether() {
        let dearFirst = Self.itemDocument(moves: [Self.move(position: 1, staminaCost: 2), Self.move(position: 2, staminaCost: 1)])
        #expect(Self.problems(dearFirst) == ["item_move test_sword.1: stamina_cost must be 1 at position 1",
                                             "item_move test_sword.2: stamina_cost must be 2 at position 2"])
        let mixed = Self.itemDocument(moves: [Self.move(position: 1), Self.move(position: 2, damageType: "crush")])
        #expect(Self.problems(mixed) == ["item_move test_sword.2: damage_type \"crush\" must match the first attack's, \"slash\""])
    }

    @Test("Every weapon has exactly the moves at positions 1 and 2")
    func weaponMoveCompleteness() {
        let missing = Self.itemDocument(moves: [Self.move(position: 1)])
        #expect(Self.problems(missing) == ["item test_sword: the weapon has no move at position 2; it needs exactly positions 1 and 2"])
        let none = Self.itemDocument(moves: [])
        #expect(Self.problems(none).count == 2)
        let doubled = Self.itemDocument(moves: Self.swordMoves + [Self.move(position: 1)])
        #expect(Self.problems(doubled) == ["item test_sword: the weapon has more than one move at position 1; it needs exactly positions 1 and 2"])
    }

    @Test("A gear drop must name a droppable weapon or armour that is not ledger-side")
    func gearDropItem() {
        let unknown = Self.itemDocument(drops: [Self.swordDrop, GearDropRow(itemID: "ghost", oneIn: 10)])
        #expect(Self.problems(unknown) == ["gear_drop ghost: item_id \"ghost\" is not an item"])
        let food = ItemRow(id: "test_bread", position: 30, name: "Bread", kind: "food", heals: 3, sellPrice: 2, assetName: "Item_test_bread", logGroup: "workouts")
        let notGear = Self.itemDocument(items: [Self.item(), Self.helm(), food], drops: [Self.swordDrop, GearDropRow(itemID: "test_bread", oneIn: 10)])
        #expect(Self.problems(notGear) == ["gear_drop test_bread: item_id \"test_bread\" has kind food, and only weapons, armour and mixing ingredients can drop"])
        let ledger = Self.itemDocument(items: [Self.item(ledgerSide: true), Self.helm()])
        #expect(Self.problems(ledger) == ["gear_drop test_sword: item_id \"test_sword\" is ledger-side, so it cannot drop into the bag"])
    }

    @Test("Gear that workouts drop is never on sale")
    func gearDropIsNotSold() {
        let sold = Self.itemDocument(items: [Self.item(soldInShop: true), Self.helm()])
        #expect(Self.problems(sold) == ["item test_sword: sold_in_shop is 1; gear with a gear_drop row is found, not bought, so it must be 0"])
        // What only creatures drop is on sale too, as the older gear is.
        let older = Self.item(logGroup: "monsters", soldInShop: true)
        #expect(Self.problems(Self.itemDocument(items: [older, Self.helm()], drops: [])) == [])
    }

    /// Two ingredients that make a brew, laid out like the real shakes: all
    /// ledger-side, none sold, none worn.
    private static func brewDocument(
        drops: [GearDropRow], inputs: [ItemID] = ["test_powder", "test_shake"], items extra: [ItemRow] = []
    ) -> ContentDocument {
        func brewItem(_ id: String, position: Int, kind: String) -> ItemRow {
            ItemRow(id: id, position: position, name: "Brew", kind: kind, sellPrice: 0, ledgerSide: true,
                    soldInShop: false, assetName: "Item_\(id)", logGroup: "workouts")
        }
        var document = Self.itemDocument(items: [
            Self.item(), Self.helm(), brewItem("test_powder", position: 30, kind: "ingredient"),
            brewItem("test_shake", position: 40, kind: "potion"), brewItem("test_brew", position: 50, kind: "potion")
        ] + extra, drops: [Self.swordDrop] + drops)
        document.recipes = [ItemRecipe(id: "brew", inputs: inputs.map { ItemStack(itemID: $0, quantity: 1) },
                                       outputID: "test_brew", message: "You stir it.")]
        return document
    }

    @Test("An ingredient a recipe needs and none makes may drop, although it is ledger-side")
    func gearDropIngredient() {
        let doc = Self.brewDocument(drops: [
            GearDropRow(itemID: "test_powder", oneIn: 40), GearDropRow(itemID: "test_shake", oneIn: 15)
        ])
        #expect(Self.problems(doc) == [])
        // The odds are held to the same rule as a weapon's.
        let free = Self.brewDocument(drops: [GearDropRow(itemID: "test_powder", oneIn: 0)])
        #expect(Self.problems(free) == ["gear_drop test_powder: one_in must be a number of 1 or more"])
    }

    @Test("What a recipe makes may not drop")
    func gearDropBrew() {
        let doc = Self.brewDocument(drops: [GearDropRow(itemID: "test_brew", oneIn: 40)])
        #expect(Self.problems(doc) == ["gear_drop test_brew: item_id \"test_brew\" has kind potion, and only weapons, armour and mixing ingredients can drop"])
    }

    @Test("Being used in a recipe does not let in an item that workouts already pay another way",
          arguments: ["lamp_lesser", "bonus_xp_potion", "preservation_potion", "fragment_iron_frame"])
    func gearDropAlreadyPaid(_ id: String) {
        let kind = ItemCatalog.item(ItemID(rawValue: id))?.kind.rawValue ?? "missing"
        let doc = Self.brewDocument(
            drops: [GearDropRow(itemID: id, oneIn: 40)], inputs: ["test_powder", ItemID(rawValue: id)],
            items: [ItemRow(id: id, position: 60, name: "Paid already", kind: kind, sellPrice: 0, ledgerSide: true,
                            soldInShop: false, assetName: "Item_\(id)", logGroup: "workouts")])
        #expect(Self.problems(doc) == ["gear_drop \(id): item_id \"\(id)\" has kind \(kind), and only weapons, armour and mixing ingredients can drop"])
    }

    @Test("A gear drop's one_in must be finite and at least 1")
    func gearDropOneIn() {
        for bad in [0.5, 0, -3, Double.infinity, Double.nan] {
            let doc = Self.itemDocument(drops: [GearDropRow(itemID: "test_sword", oneIn: bad)])
            #expect(Self.problems(doc) == ["gear_drop test_sword: one_in must be a number of 1 or more"], "one_in \(bad)")
        }
        #expect(Self.problems(Self.itemDocument(drops: [GearDropRow(itemID: "test_sword", oneIn: 1)])).isEmpty)
    }

    @Test("An item and each of its attacks need a name")
    func itemNames() {
        let item = Self.itemDocument(items: [Self.item(name: " "), Self.helm()])
        #expect(Self.problems(item) == ["item test_sword: name is empty"])
        let move = Self.itemDocument(moves: [Self.move(position: 1, name: ""), Self.move(position: 2)])
        #expect(Self.problems(move) == ["item_move test_sword.1: name is empty"])
    }

    // MARK: - The five columns that used to be lists in Swift

    @Test("A weapon needs one or more different lifting skills to hit with, and nothing else has any")
    func damageSkills() {
        func problems(_ skills: String?) -> [String] {
            Self.problems(Self.itemDocument(items: [Self.item(damageSkills: skills), Self.helm()]))
        }
        for blank in [nil, "", " | "] {
            #expect(problems(blank) == ["item test_sword: damage_skills is blank; a weapon needs one or more lifting skills, such as back|shoulders"])
        }
        let lifting = "chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, core"
        // Endurance is a skill, but not one a lift trains.
        for bad in ["swimming", "endurance"] {
            #expect(problems("back|\(bad)") == ["item test_sword: damage_skills \"\(bad)\" must be one of \(lifting)"])
        }
        #expect(problems("back|shoulders|back") == ["item test_sword: damage_skills names a skill more than once"])
        #expect(problems(" back | shoulders ").isEmpty)

        let armour = Self.itemDocument(items: [Self.item(), Self.helm(damageSkills: "back")])
        #expect(Self.problems(armour) == ["item test_helm: damage_skills is filled but kind is armour, and only weapons have them"])
    }

    @Test("An item that can drop, or that a diary gives, needs a place in the item log")
    func logGroupOfAWonItem() {
        let missing = "log_group is blank; an item with a gear_drop or diary_reward row must have one"
        let dropped = Self.itemDocument(items: [Self.item(logGroup: nil), Self.helm()])
        #expect(Self.problems(dropped) == ["item test_sword: \(missing)"])
        let given = Self.itemDocument(items: [Self.item(), Self.helm(logGroup: nil)])
        #expect(Self.problems(given) == ["item test_helm: \(missing)"])
        // Nobody can win this one, so it may stay out of the log, like coins.
        #expect(Self.problems(Self.itemDocument(items: [Self.item(logGroup: nil), Self.helm()], drops: [])).isEmpty)
    }

    @Test("A log group must be one that items sit in, and a rarity one of the five words")
    func logGroupAndRarityAreKnown() {
        // The pets group is filled from the skills, never from items.
        for bad in ["diaries", "Workouts", "pets"] {
            let doc = Self.itemDocument(items: [Self.item(logGroup: bad), Self.helm()])
            #expect(Self.problems(doc) == ["item test_sword: log_group \"\(bad)\" must be one of workouts, monsters, clues, visitors, or blank"])
        }
        for good in ["workouts", "monsters", "clues", "visitors"] {
            #expect(Self.problems(Self.itemDocument(items: [Self.item(logGroup: good), Self.helm()])).isEmpty, "\(good)")
        }
        for bad in ["mythic", "Common"] {
            let doc = Self.itemDocument(items: [Self.item(rarity: bad), Self.helm()])
            #expect(Self.problems(doc) == ["item test_sword: rarity \"\(bad)\" must be one of common, uncommon, rare, epic, legendary, or blank"])
        }
        for good in ["common", "uncommon", "rare", "epic", "legendary", nil] {
            #expect(Self.problems(Self.itemDocument(items: [Self.item(rarity: good), Self.helm()])).isEmpty, "\(good ?? "blank")")
        }
    }

    @Test("An item's name and its attacks pass both wording rules, and its description passes the app's")
    func itemWording() {
        func naming(_ name: String) -> [String] {
            Self.problems(Self.itemDocument(items: [Self.item(name: name), Self.helm()]))
        }
        let refused = "which the app's wording rules do not allow"
        // The app refuses the first, only the fight refuses the second, and
        // both refuse the third, which is said once.
        #expect(naming("Burpee Blade") == ["item test_sword: the name uses \"burpee\", \(refused)"])
        #expect(naming("Chest Splitter") == ["item test_sword: the name uses \"chest\", \(refused)"])
        #expect(naming("Training Sword") == ["item test_sword: the name uses \"training\", \(refused)"])

        for (name, word) in [("Deadlift", "deadlift"), ("The Other Cut", "other")] {
            let doc = Self.itemDocument(moves: [Self.move(position: 1), Self.move(position: 2, name: name)])
            #expect(Self.problems(doc) == ["item_move test_sword.2: the name uses \"\(word)\", \(refused)"])
        }

        func describing(_ text: String) -> [String] {
            Self.problems(Self.itemDocument(items: [Self.item(examine: text), Self.helm()]))
        }
        #expect(describing("Carry it to the gym.") == ["item test_sword: the examine text uses \"gym\", \(refused)"])
        #expect(describing("Thrown at other things too.").isEmpty)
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
