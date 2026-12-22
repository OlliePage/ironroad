import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

/// Option B's pacing was measured on a simulation with dials of its own
/// (`docs/analysis/2026-12-22-gear-grade-options.md`). Here the same lifters go
/// through the rules the server uses: scoring version 9, the outfit ladder and
/// the find saved with each workout. Every career must come out the same, or
/// the pacing Ollie picked is not the pacing players get.
@Suite("The gear engine delivers option B")
struct GearEngineCareerTests {
    private static let option = GearPacing.options[1].rules()

    private static let items = option.pieces.map { piece in
        ItemDefinition(id: ItemID(rawValue: piece.id), name: piece.id, kind: .armour, slot: WornSlot(rawValue: "\(piece.slot)"),
                       requirement: .anyLifting(level: piece.level), defence: 1, sellPrice: 1, assetName: "")
    }

    private static func ladder() throws -> OutfitLadder {
        let grades = zip(option.pieces, items).map { (OutfitGrade(rawValue: $0.grade.rawValue)!, [$1]) }
        return try OutfitLadder(itemsByGrade: Dictionary(grades, uniquingKeysWith: +))
    }

    /// One lifter who always wears the best piece they own and may wear.
    private static func career(style: GearPacing.PlayStyle, seed: Int, horizon: Int) throws -> GearPacing.Career {
        let ladder = try ladder(), sessions = try style.sessions.map { try $0.map(GearPacing.PreparedLift.init) }
        var fold = Projection.Accumulator(versions: ScoringVersion.registry)
        var luck = SeededStream(seed: UInt64(seed), name: "gear-pacing")
        var owned: Set<ItemID> = []
        var career = GearPacing.Career()
        for index in 0..<horizon {
            let lifts = sessions[index % sessions.count]
            let levels = fold.currentTotals.mapValues(\.peakLevel)
            // Pieces run from the weakest grade to the strongest, so the last to fit a slot is the best.
            let worn: [WornSlot: ItemID] = items.reduce(into: [:]) { worn, item in
                if owned.contains(item.id), ItemCatalog.canEquip(item, levelsBySkill: levels) { worn[item.slot!] = item.id }
            }
            let outfit = OutfitAtIngest(
                worn: ladder.wornPieces(worn, levelsBySkill: levels),
                draw: ladder.draw(findRoll: luck.nextUnit(), gradeRoll: luck.nextUnit(), pickRoll: luck.nextUnit()))
            try fold.append(.workout(.init(
                id: "workout-\(index)", occurredAt: Date(timeIntervalSince1970: 1_790_000_000 + Double(index) * style.daysBetween * 86_400),
                scoringVersion: ScoringVersion.v9.id, exercises: lifts.map { $0.exercise(after: index) }, energyMultiplier: 1,
                bodyMassKilograms: GearPacing.bodyMassKilograms, deleted: false,
                modifiersByExerciseID: OutfitAtIngest.modifiers(
                    worn: outfit.worn, skillsByExerciseID: Dictionary(uniqueKeysWithValues: lifts.map { ($0.id, Set($0.shares.map(\.skill))) }),
                    over: [:]))))

            let basis = try #require(fold.lastBaseAward?.outfitFindBasis)
            if let find = outfit.draw.find(on: basis) {
                owned.insert(find.itemID)
                career.finds += 1
            }
            let grades = outfit.worn.compactMap { piece in option.pieces.first { $0.id == piece.itemID.rawValue }?.grade }
            for grade in grades where career.firstWornByGrade[grade] == nil { career.firstWornByGrade[grade] = index + 1 }
            for level in GearPacing.levels where basis.bestLiftingLevel >= level && career.workoutsToLevel[level] == nil {
                career.workoutsToLevel[level] = index + 1
            }
            if basis.bestLiftingLevel == LevelCurve.maximumLevel { break }
        }
        return career
    }

    @Test("Every simulated lifter reaches each level, and each grade of outfit, on the same workout", arguments: GearPacing.styles.indices)
    func sameCareer(style: Int) throws {
        let style = GearPacing.styles[style]
        for seed in 0..<6 {
            let measured = try GearPacing.career(style: style, rules: Self.option, seed: seed, horizon: 5_000)
            let engine = try Self.career(style: style, seed: seed, horizon: 5_000)
            #expect(measured.workoutsToLevel.count == GearPacing.levels.count && measured.finds > 20, "\(style.title) \(seed) is too short to judge")
            #expect(engine.workoutsToLevel == measured.workoutsToLevel, "\(style.title) \(seed)")
            #expect(engine.firstWornByGrade == measured.firstWornByGrade, "\(style.title) \(seed)")
            #expect(engine.finds == measured.finds, "\(style.title) \(seed)")
        }
    }
}
