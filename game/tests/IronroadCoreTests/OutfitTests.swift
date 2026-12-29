import Foundation
import Testing

@testable import IronroadCore

/// A made-up ladder, so these rules hold whatever the real outfits ask. Levels by slot
/// (head, body, legs, hands, feet) are the ones option B was measured with.
private let ladderLevels: [OutfitGrade: [Int]] = [
    .early: [5, 10, 10, 5, 1], .mid: [20, 35, 25, 30, 40], .late: [50, 60, 55, 50, 55], .end: [75, 80, 85, 75, 80]
]

private func piece(_ grade: OutfitGrade, _ slot: WornSlot, requirement: EquipRequirement?) -> ItemDefinition {
    ItemDefinition(id: ItemID(rawValue: "\(grade)_\(slot.rawValue)"), name: "\(grade) \(slot.rawValue)", kind: .armour,
                   slot: slot, requirement: requirement, defence: 1, sellPrice: 1, assetName: "")
}

private func sampleItems() -> [OutfitGrade: [ItemDefinition]] {
    ladderLevels.reduce(into: [:]) { items, entry in
        items[entry.key] = zip(OutfitLadder.slots, entry.value).map { piece(entry.key, $0, requirement: .anyLifting(level: $1)) }
    }
}

private func outfit(_ grade: OutfitGrade) -> [WornSlot: ItemID] {
    Dictionary(uniqueKeysWithValues: OutfitLadder.slots.map { ($0, ItemID(rawValue: "\(grade)_\($0.rawValue)")) })
}

@Suite("Lifting outfits: grades, strengths and finds")
struct OutfitTests {

    // MARK: Rules

    @Test("The rules are option B's")
    func rulesAreOptionB() {
        let rules = OutfitRules.v1
        #expect(rules.id == 1 && OutfitRules.registry[1] == rules)
        #expect(OutfitGrade.allCases.map { rules.grades[$0]?.opensAtLevel } == [1, 20, 50, 75])
        #expect(OutfitGrade.allCases.map { rules.grades[$0]?.fullOutfitMultiplier } == [1.5, 2.5, 4.5, 7])
    }

    @Test("The game runs option B, with one change to where weaker finds land")
    func currentRules() {
        let rules = OutfitRules.current
        #expect(rules.id == 2 && OutfitRules.registry[2] == rules && OutfitLadder.live.rules == rules)
        #expect(rules.grades == OutfitRules.v1.grades && rules.odds == OutfitRules.v1.odds)
        #expect(rules.sameGradeBelow == 0.80 && rules.lowerGradeBelow == 0.95)
    }

    @Test("A find's odds rise evenly to 15% at 20,000 XP, then 17.5% and 20%", arguments: [
        (0.0, 0.0), (10_000, 0.075), (20_000, 0.15), (30_000, 0.175), (40_000, 0.2), (250_000, 0.2)
    ])
    func odds(xp: Double, chance: Double) {
        #expect(abs(OutfitRules.v1.chance(gearedXP: xp) - chance) < 1e-12)
    }

    @Test("Weaker finds share every lower grade evenly, so no outfit ever stops dropping", arguments: [
        (1, 0.80, OutfitGrade.early), (20, 0.80, .early), (49, 0.9499, .early),
        (50, 0.80, .early), (50, 0.8749, .early), (50, 0.8751, .mid), (74, 0.9499, .mid),
        (75, 0.80, .early), (75, 0.8499, .early), (75, 0.8501, .mid), (99, 0.8999, .mid), (99, 0.9001, .late), (99, 0.9499, .late),
        // The best grade the level allows and the one above keep their share.
        (50, 0.7999, .late), (74, 0.95, .end), (99, 0.7999, .end), (99, 0.95, .end)
    ])
    func weakerFinds(level: Int, roll: Double, expected: OutfitGrade) {
        #expect(OutfitRules.current.grade(bestLiftingLevel: level, roll: roll) == expected)
    }

    @Test("A find saved under the first rules never changes", arguments: [(1, "late"), (2, "early")])
    func oldFindsStay(rulesID: Int, expected: ItemID) {
        let draw = OutfitDraw(rulesID: rulesID, findRoll: 0, gradeRoll: 0.80, itemIDs: ["early", "mid", "late", "end"])
        #expect(draw.find(on: .init(gearedXP: 30_000, bestLiftingLevel: 75))?.itemID == expected)
    }

    @Test("As measured, most finds are the best grade the level allows, some the grade below, a few the grade above", arguments: [
        (1, 0.0, OutfitGrade.early), (19, 0.79, .early), (20, 0.0, .mid), (49, 0.7999, .mid),
        (49, 0.80, .early), (49, 0.9499, .early), (49, 0.95, .late), (74, 0.999, .end),
        (50, 0.0, .late), (75, 0.0, .end), (75, 0.80, .late),
        // Nothing below early or above end, so those rolls stay on the current grade.
        (1, 0.80, .early), (99, 0.95, .end)
    ])
    func gradeOfAFind(level: Int, roll: Double, expected: OutfitGrade) {
        #expect(OutfitRules.v1.grade(bestLiftingLevel: level, roll: roll) == expected)
    }

    // MARK: The ladder

    @Test("A complete ladder is accepted")
    func completeLadder() throws {
        #expect(try OutfitLadder(itemsByGrade: sampleItems()).rules == .current)
    }

    @Test("A grade without one piece for each slot is refused")
    func incompleteLadder() {
        #expect(throws: OutfitLadder.Error.needsOnePieceForEachSlot(.late)) {
            var items = sampleItems(); items[.late] = nil
            return try OutfitLadder(itemsByGrade: items)
        }
        #expect(throws: OutfitLadder.Error.needsOnePieceForEachSlot(.mid)) {
            var items = sampleItems(); items[.mid]!.removeLast()
            return try OutfitLadder(itemsByGrade: items)
        }
        #expect(throws: OutfitLadder.Error.needsOnePieceForEachSlot(.early)) {
            var items = sampleItems()
            items[.early]![4] = piece(.early, .ring, requirement: .anyLifting(level: 1))
            return try OutfitLadder(itemsByGrade: items)
        }
    }

    @Test("Every piece must ask for a level in any lifting skill")
    func ladderAsksForAnyLift() {
        for requirement in [nil, EquipRequirement(skill: .endurance, level: 75)] {
            #expect(throws: OutfitLadder.Error.needsAnyLiftingLevel("end_head")) {
                var items = sampleItems()
                items[.end]![0] = piece(.end, .head, requirement: requirement)
                return try OutfitLadder(itemsByGrade: items)
            }
        }
    }

    @Test("A grade must open at the level the odds expect")
    func ladderOpensWhereTheOddsSay() {
        #expect(throws: OutfitLadder.Error.wrongEasiestLevel(.mid)) {
            var items = sampleItems()
            items[.mid]![0] = piece(.mid, .head, requirement: .anyLifting(level: 21))
            return try OutfitLadder(itemsByGrade: items)
        }
    }

    @Test("One item cannot be two pieces")
    func ladderHasNoRepeats() {
        #expect(throws: OutfitLadder.Error.repeatedItem("early_head")) {
            var items = sampleItems()
            let early = items[.early]![0]
            items[.end]![0] = ItemDefinition(id: early.id, name: early.name, kind: .armour, slot: .head,
                                             requirement: .anyLifting(level: 75), sellPrice: 1, assetName: "")
            return try OutfitLadder(itemsByGrade: items)
        }
    }

    /// Names, levels and defence are the approved Armoury's where it has them. Plate's
    /// gauntlets and sabatons are new, set between the grades either side.
    @Test("The four outfits in the game")
    func liveOutfits() {
        let expected: [(OutfitGrade, [(ItemID, String, Int, Int)])] = [
            (.early, [("leather_hood", "Leather Hood", 1, 3), ("leather_jerkin", "Leather Jerkin", 1, 6),
                      ("leather_leggings", "Leather Leggings", 5, 4), ("leather_palm_guards", "Leather Grips", 5, 2),
                      ("wayfarer_boots", "Wayfarer's Boots", 1, 2)]),
            (.mid, [("ironbound_headguard", "Ironbound Headguard", 20, 6), ("strongmans_harness", "Ironbound Harness", 35, 12),
                    ("quilted_knee_wraps", "Ironbound Knee-Wraps", 25, 7), ("knurled_gauntlets", "Knurled Gauntlets", 30, 4),
                    ("wooden_heeled_boots", "Wooden-Heeled Boots", 40, 4)]),
            (.late, [("plate_helm", "Plate Helm", 50, 12), ("plate_cuirass", "Plate Cuirass", 55, 24),
                     ("plate_greaves", "Plate Greaves", 60, 18), ("plate_gauntlets", "Plate Gauntlets", 50, 5),
                     ("plate_sabatons", "Plate Sabatons", 55, 5)]),
            (.end, [("blackiron_helm", "Blackiron Helm", 75, 16), ("blackiron_cuirass", "Blackiron Cuirass", 80, 32),
                    ("blackiron_greaves", "Blackiron Greaves", 85, 24), ("blackiron_gauntlets", "Blackiron Gauntlets", 75, 6),
                    ("blackiron_sabatons", "Blackiron Sabatons", 80, 6)])
        ]
        #expect(expected.map(\.0) == OutfitGrade.allCases)
        for (grade, rows) in expected {
            let pieces = OutfitLadder.live.pieces(in: grade)
            #expect(pieces.map(\.id) == rows.map(\.0), "\(grade)")
            #expect(pieces.map(\.name) == rows.map(\.1), "\(grade)")
            #expect(pieces.map(\.requirement) == rows.map { .anyLifting(level: $0.2) }, "\(grade)")
            #expect(pieces.map(\.defence) == rows.map(\.3), "\(grade)")
            #expect(pieces.allSatisfy { ItemCatalog.item($0.id) == $0 }, "\(grade)")
        }
    }

    // MARK: Wearing

    @Test("A full outfit multiplies lifting XP by its grade's figure", arguments: [
        (OutfitGrade.early, 1.5), (.mid, 2.5), (.late, 4.5), (.end, 7)
    ])
    func fullOutfits(grade: OutfitGrade, total: Double) throws {
        let pieces = try OutfitLadder(itemsByGrade: sampleItems()).wornPieces(outfit(grade), levelsBySkill: [.quads: 99])
        #expect(pieces.count == 5)
        #expect(Set(pieces.map(\.multiplier)).count == 1, "every piece is equally strong")
        #expect(abs(pieces.reduce(1) { $0 * $1.multiplier } - total) < 1e-12)
    }

    @Test("A piece counts only while the best-ever lifting level allows it")
    func levelsAreChecked() throws {
        let ladder = try OutfitLadder(itemsByGrade: sampleItems())
        #expect(ladder.wornPieces(outfit(.end), levelsBySkill: [.calves: 79]).map(\.itemID) == ["end_head", "end_hands"])
        #expect(ladder.wornPieces(outfit(.end), levelsBySkill: [.calves: 74]).isEmpty)
        #expect(ladder.wornPieces(outfit(.end), levelsBySkill: [.endurance: 99, .prayer: 99]).isEmpty)
        #expect(ladder.wornPieces(outfit(.early), levelsBySkill: [:]).map(\.itemID) == ["early_feet"])
    }

    @Test("Other gear and pieces in the wrong slot add nothing")
    func onlyOutfitPiecesCount() throws {
        let ladder = try OutfitLadder(itemsByGrade: sampleItems())
        let worn: [WornSlot: ItemID] = [.head: "end_feet", .weapon: "iron_maul", .ring: "early_head", .legs: "early_legs"]
        #expect(ladder.wornPieces(worn, levelsBySkill: [.back: 99]).map(\.itemID) == ["early_legs"])
    }

    @Test("Worn pieces multiply every lifting skill an exercise trains, on top of other gear")
    func modifiers() {
        func exercise(_ id: String, _ skills: Skill...) -> LiftingXP.Exercise {
            .init(id: id, sets: [], attribution: skills.map { .init(skill: $0, share: 1) })
        }
        // A plan can list an exercise twice; the outfit still counts once.
        let exercises = [exercise("press", .chest, .triceps), exercise("squat", .quads), exercise("run", .endurance), exercise("squat", .quads)]
        let barbell: [String: [Skill: Double]] = ["press": [.chest: 1.05]]
        let worn = [WornOutfitPiece(itemID: "a", multiplier: 1.5), .init(itemID: "b", multiplier: 2)]
        let result = OutfitAtIngest.modifiers(worn: worn, exercises: exercises, over: barbell, version: .v9)
        #expect(result.keys.sorted() == ["press", "squat"])
        #expect(result["press"]?.count == 2)
        #expect(abs((result["press"]?[.chest] ?? 0) - 3.15) < 1e-12)
        #expect(result["press"]?[.triceps] == 3)
        #expect(result["squat"] == [.quads: 3])
        #expect(OutfitAtIngest.modifiers(worn: [], exercises: exercises, over: barbell, version: .v9) == barbell)
        #expect(OutfitAtIngest.modifiers(worn: worn, exercises: exercises, over: barbell, version: .v7) == barbell)
    }

    // MARK: Finds

    private func draw(find: Double = 0, grade: Double = 0, pick: Double = 0) throws -> OutfitDraw {
        try OutfitLadder(itemsByGrade: sampleItems()).draw(findRoll: find, gradeRoll: grade, pickRoll: pick)
    }

    @Test("A workout finds a piece when its roll beats the odds")
    func findsAgainstTheOdds() throws {
        let basis = OutfitFindBasis(gearedXP: 20_000, bestLiftingLevel: 30)
        let find = try draw(find: 0.149).find(on: basis)
        #expect(find == SessionDropRoll(itemID: "mid_head", quantity: 1, roll: 0.149, chance: 0.15))
        #expect(try draw(find: 0.15).find(on: basis) == nil)
        #expect(try draw().find(on: .init(gearedXP: 0, bestLiftingLevel: 30)) == nil, "no lifting, no find")
    }

    @Test("Any of a grade's five pieces is equally likely")
    func piecesAreEven() throws {
        let basis = OutfitFindBasis(gearedXP: 40_000, bestLiftingLevel: 99)
        let found = try (0..<100).map { try draw(pick: Double($0) / 100).find(on: basis)?.itemID.rawValue }
        #expect(Dictionary(grouping: found, by: { $0 }).mapValues(\.count) == [
            "end_head": 20, "end_body": 20, "end_legs": 20, "end_hands": 20, "end_feet": 20
        ])
        #expect(try draw(pick: 0.999_999_999).find(on: basis)?.itemID == "end_feet")
    }

    @Test("The same roll is re-judged when a correction moves the XP or the level")
    func rejudging() throws {
        let rolled = try draw(find: 0.16, grade: 0.96, pick: 0.5)
        #expect(rolled.find(on: .init(gearedXP: 20_000, bestLiftingLevel: 30)) == nil)
        #expect(rolled.find(on: .init(gearedXP: 40_000, bestLiftingLevel: 30))?.itemID == "late_legs")
        #expect(rolled.find(on: .init(gearedXP: 40_000, bestLiftingLevel: 10))?.itemID == "mid_legs")
    }

    // MARK: What a workout saves

    @Test("Without the engine, a workout's saved record has no outfit field")
    func offLeavesTheRecordAlone() throws {
        let input = WorkoutScoringInput(bodyMassAtIngestKilograms: 80, exercises: [])
        let json = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        #expect(!json.contains("outfit"))
        #expect(try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(json.utf8)).outfit == nil)
    }

    @Test("With it, the worn pieces and the roll read back exactly")
    func savedOutfitRoundTrips() throws {
        let ladder = try OutfitLadder(itemsByGrade: sampleItems())
        let outfit = OutfitAtIngest(worn: ladder.wornPieces(outfit(.mid), levelsBySkill: [.back: 60]),
                                    draw: ladder.draw(findRoll: 0.1, gradeRoll: 0.82, pickRoll: 0.41))
        #expect(outfit.draw.rulesID == 2)
        #expect(outfit.draw.itemIDs == ["early_legs", "mid_legs", "late_legs", "end_legs"])
        let input = WorkoutScoringInput(bodyMassAtIngestKilograms: 80, exercises: [], outfit: outfit)
        let copy = try JSONDecoder().decode(WorkoutScoringInput.self, from: JSONEncoder().encode(input))
        #expect(copy == input && copy.outfit == outfit && outfit.isValid)
    }

    @Test("A damaged saved outfit is refused, never guessed at")
    func damagedOutfits() throws {
        let good = try draw(find: 0.1)
        let ids = good.itemIDs
        func valid(_ worn: [WornOutfitPiece] = [], _ draw: OutfitDraw) -> Bool { OutfitAtIngest(worn: worn, draw: draw).isValid }
        #expect(valid([], good))
        #expect(!valid([.init(itemID: "a", multiplier: 0)], good))
        #expect(!valid([.init(itemID: "a", multiplier: .infinity)], good))
        #expect(!valid([.init(itemID: "a", multiplier: 1.1), .init(itemID: "a", multiplier: 1.1)], good))
        #expect(!valid([], .init(rulesID: 99, findRoll: 0.1, gradeRoll: 0.1, itemIDs: ids)))
        #expect(!valid([], .init(rulesID: 1, findRoll: 1, gradeRoll: 0.1, itemIDs: ids)))
        #expect(!valid([], .init(rulesID: 1, findRoll: 0.1, gradeRoll: -0.1, itemIDs: ids)))
        #expect(!valid([], .init(rulesID: 1, findRoll: 0.1, gradeRoll: 0.1, itemIDs: Array(ids.prefix(3)))))
        #expect(!valid([], .init(rulesID: 1, findRoll: 0.1, gradeRoll: 0.1, itemIDs: ["a", "b", "c", ""])))
    }

    // MARK: Asking for any lifting skill

    @Test("An outfit piece can be worn on the strength of any one lifting skill")
    func anyLiftingRequirement() {
        let helm = piece(.end, .head, requirement: .anyLifting(level: 75))
        for skill in Skill.lifting {
            #expect(ItemCatalog.canEquip(helm, levelsBySkill: [skill: 75]), "\(skill.rawValue)")
            #expect(!ItemCatalog.canEquip(helm, levelsBySkill: [skill: 74]), "\(skill.rawValue)")
        }
        #expect(!ItemCatalog.canEquip(helm, levelsBySkill: [.endurance: 99, .conditioning: 99, .flexibility: 99, .prayer: 99]))
        #expect(!ItemCatalog.canEquip(helm, levelsBySkill: [:]))
        #expect(ItemCatalog.canEquip(piece(.early, .feet, requirement: .anyLifting(level: 1)), levelsBySkill: [:]))
    }

    @Test("Each refusal says what is needed")
    func refusals() {
        #expect(EquipRequirement(skill: .back, level: 25).refusal == "Needs Back 25.")
        #expect(EquipRequirement.anyLifting(level: 75).refusal == "Needs level 75 in any lifting skill.")
    }

    @Test("Requirements that name a skill are sent exactly as before")
    func requirementWireFormat() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(EquipRequirement(skill: .chest, level: 1)), as: UTF8.self)
            == #"{"level":1,"skill":"chest"}"#)
    }

    @Test("An app from before outfits can still read a piece that takes any lifting skill")
    func anyLiftingOnOlderApps() throws {
        struct BeforeOutfits: Decodable { let skill: Skill; let level: Int }
        let any = EquipRequirement.anyLifting(level: 20)
        let sent = try JSONEncoder().encode(any)
        #expect(try JSONDecoder().decode(EquipRequirement.self, from: sent) == any)
        let old = try JSONDecoder().decode(BeforeOutfits.self, from: sent)
        #expect(old.skill.isLifting && old.level == 20)
    }
}
