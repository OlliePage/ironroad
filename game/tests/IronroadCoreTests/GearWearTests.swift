import Foundation
import Testing

@testable import IronroadCore

/// `it-degradation`, `docs/product/2026-12-28-points-and-wear.md`.
@Suite("Gear that wears out")
struct GearWearTests {
    @Test("A piece reads 100, 75, 50, 25 and then 0, and is broken at twenty workouts", arguments: [
        (0, 100), (4, 100), (5, 75), (9, 75), (10, 50), (15, 25), (19, 25), (20, 0), (500, 0)
    ])
    func number(uses: Int, left: Int) {
        #expect(GearWear.left(after: uses, of: .workout) == left)
        #expect(GearWear.left(after: uses * 2, of: .fight) == left)
        #expect(GearWear.isLow(left) == (left <= 25))
    }

    @Test("What raises XP wears in workouts, what only matters in a fight wears there, and nothing else wears")
    func uses() {
        for item in OutfitLadder.live.itemIDs.union(SkillGearRules.live.itemIDs) { #expect(GearWear.use(of: item) == .workout, "\(item)") }
        for item in EquipmentItemID.allCases { #expect(GearWear.use(of: ItemID(rawValue: item.rawValue)) == .workout) }
        for item in Barbells.itemIDs { #expect(GearWear.use(of: item) == .workout, "\(item)") }
        for item in SkillCapes.itemIDs { #expect(GearWear.use(of: item) == .fight, "\(item)") }
        for item: ItemID in ["iron_maul", "wood_axe", "wayfarer_shield"] { #expect(GearWear.use(of: item) == .fight, "\(item)") }
        for item: ItemID in ["bread", "lamp_lesser", "creatine_shake", "no_such_item"] { #expect(GearWear.use(of: item) == nil, "\(item)") }
        #expect(GearWear.left("bread", in: nil) == nil)
        #expect(GearWear.left("leather_hood", in: nil) == 100)
    }

    @Test("A whole outfit costs 30, 80, 200 or 480 Kinetics from 0", arguments: [
        (.early, 30), (.mid, 80), (.late, 200), (.end, 480)
    ] as [(OutfitGrade, Int64)])
    func outfits(grade: OutfitGrade, kinetics: Int64) {
        let prices = OutfitLadder.live.pieces(in: grade).map { GearWear.repairThousandths($0.id, after: 20) ?? 0 }
        #expect(prices.reduce(0, +) == kinetics * 1_000)
    }

    @Test("Part-worn costs in proportion, in whole Kinetics, and never more than from 0", arguments: [
        (4, nil), (5, 10_000), (10, 20_000), (13, 26_000), (19, 38_000), (20, 40_000), (31, 40_000)
    ] as [(Int, Int64?)])
    func proportion(uses: Int, price: Int64?) {
        #expect(GearWear.repairThousandths("plate_greaves", after: uses) == price)
    }

    @Test("A part of a Kinetic is rounded up, and what never wears has no price")
    func rounding() {
        #expect(GearWear.repairThousandths("leather_hood", after: 5) == 2_000)
        #expect(GearWear.repairThousandths("leather_hood", after: 7) == 3_000)
        #expect(GearWear.repairThousandths("bread", after: 20) == nil)
    }

    @Test("A bag from a server that says nothing of wear reads 100, and one that does says so by piece")
    func bag() throws {
        let old = try APIJSONCoding.decode(BagPayload.self, from: Data(#"{"coins":0,"stacks":[],"worn":[]}"#.utf8))
        #expect(old.gear == nil && old.gearLeft("leather_hood") == 100 && !old.isBroken("leather_hood"))
        let worn = BagPayload(stacks: [], worn: [], coins: 0, gear: GearPayload(kineticsThousandths: 2_250, pieces: [
            .init(itemID: "leather_hood", left: 0, repairThousandths: 6_000)]))
        let read = try APIJSONCoding.decode(BagPayload.self, from: APIJSONCoding.encode(worn))
        #expect(read == worn && read.isBroken("leather_hood") && read.gearLeft("leather_jerkin") == 100)
        #expect(read.gear?.repairsStopped == nil)
        let stopped = GearPayload(kineticsThousandths: 0, pieces: [], repairsStopped: true)
        #expect(try APIJSONCoding.decode(GearPayload.self, from: APIJSONCoding.encode(stopped)) == stopped)
    }

    @Test("The words say what happened and what it costs")
    func words() {
        #expect(GearWearCopy.broke("Strongman's Harness") == "Your Strongman's Harness broke.")
        #expect(GearWearCopy.named("Strongman's Harness", left: 0) == "Strongman's Harness 0")
        #expect(GearWearCopy.repair(for: 16_000) == "Repair for 16 Kinetics")
        #expect(GearWearCopy.repair(for: 1_000) == "Repair for 1 Kinetic")
        #expect(GearWearCopy.paying(16_000, from: 8_000) == "You have 8 Kinetics. You need 8 more.")
        #expect(GearWearCopy.paying(16_000, from: 2_250) == "You have 2.25 Kinetics. You need 13.75 more.")
        #expect(GearWearCopy.paying(1_000, from: 0) == "You have 0 Kinetics. You need 1 more.")
        #expect(GearWearCopy.paying(16_000, from: 16_000) == "You have 16 Kinetics")
    }
}
