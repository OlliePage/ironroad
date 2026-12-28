import Foundation
import Testing

@testable import IronroadCore

@Suite("Gear wear")
struct GearWearTests {
    @Test("A piece is good for twenty workouts, worn for twenty more, and never less than battered", arguments: [
        (0, GearWear.Condition.good, 20 as Int?, 1.0), (19, .good, 20, 1), (20, .worn, 40, 0.9), (39, .worn, 40, 0.9),
        (40, .battered, nil, 0.75), (10_000, .battered, nil, 0.75)
    ])
    func steps(workouts: Int, condition: GearWear.Condition, next: Int?, share: Double) {
        #expect(GearWear.condition(after: workouts) == condition && GearWear.nextStep(after: workouts) == next)
        for full in [1.05, pow(7, 0.2)] {
            let left = GearWear.multiplier(full, after: workouts)
            // Good is the very same number, so nothing that was ever scored can move by a rounding.
            if condition == .good { #expect(left == full) }
            #expect(abs((left - 1) - (full - 1) * share) < 1e-12)
        }
    }

    /// The table in `docs/product/2026-12-28-points-and-wear.md`.
    @Test("What a whole outfit keeps, by grade", arguments: [
        (OutfitGrade.early, 0.96, 0.91), (.mid, 0.92, 0.81), (.late, 0.88, 0.71), (.end, 0.85, 0.66)
    ])
    func outfits(grade: OutfitGrade, worn: Double, battered: Double) throws {
        let pieces = OutfitLadder.live.pieces(in: grade)
        let on = Dictionary(uniqueKeysWithValues: pieces.map { ($0.slot!, $0.id) })
        let levels = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, 99) })
        func keeps(after workouts: Int) -> Double {
            OutfitLadder.live.wornPieces(on, levelsBySkill: levels, wear: Dictionary(uniqueKeysWithValues: pieces.map { ($0.id, workouts) }))
                .liftingXPMultiplier / OutfitLadder.live.wornPieces(on, levelsBySkill: levels).liftingXPMultiplier
        }
        #expect(keeps(after: 19) == 1)
        #expect(abs(keeps(after: 20) - worn) < 0.005 && abs(keeps(after: 40) - battered) < 0.005, "\(keeps(after: 20)), \(keeps(after: 40))")
    }

    @Test("Mending costs what a shop pays for the piece; Blackiron has no shop price and costs sixteen Kinetics")
    func prices() {
        for grade in OutfitGrade.allCases {
            for piece in OutfitLadder.live.pieces(in: grade) {
                let price = OutfitLadder.live.mendThousandths(for: piece.id)
                #expect(price == KineticsPrices.sell(piece.id) ?? 16_000, "\(piece.id)")
                #expect((KineticsPrices.sell(piece.id) == nil) == (grade == .end), "\(piece.id)")
            }
        }
        #expect(OutfitLadder.live.mendThousandths(for: "bread") == nil)
    }

    @Test("Where nothing wears, a workout saves its outfit in the same bytes as before")
    func savedPieces() throws {
        let ladder = OutfitLadder.live, piece = ladder.pieces(in: .early)[0]
        let on = [WornSlot.head: piece.id], levels = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, 99) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func saved(wear: [ItemID: Int]?) throws -> String {
            String(decoding: try encoder.encode(ladder.wornPieces(on, levelsBySkill: levels, wear: wear)), as: UTF8.self)
        }
        let before = "[{\"itemID\":\"\(piece.id.rawValue)\",\"multiplier\":\(try #require(ladder.multiplier(for: piece.id)))}]"
        #expect(try saved(wear: nil) == before)
        #expect(try saved(wear: [:]).contains(#""wear":0"#))
        let old = try JSONDecoder().decode([WornOutfitPiece].self, from: Data(before.utf8))
        #expect(old == ladder.wornPieces(on, levelsBySkill: levels) && old[0].wear == nil)
        #expect(try !saved(wear: [piece.id: 20]).contains("\(try #require(ladder.multiplier(for: piece.id)))"))
    }

    @Test("A mending id is its own prefix and a lowercase UUID", arguments: [
        ("mend-11111111-1111-4111-8111-00000000000a", true), ("shop-11111111-1111-4111-8111-00000000000a", false),
        ("mend-11111111-1111-4111-8111-00000000000A", false), ("mend-11111111-1111-4111-8111-00000000000a\n", false), ("mend-", false)
    ])
    func requestIDs(id: String, isValid: Bool) {
        #expect(MendRequest(transactionID: id, itemID: "plate_helm", payWith: .spare).isValid == isValid)
        #expect(!MendRequest(transactionID: id, itemID: "", payWith: .spare).isValid)
    }
}
