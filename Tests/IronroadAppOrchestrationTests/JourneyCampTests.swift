import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("The page at a campfire")
struct JourneyCampTests {
    private let region = WorldMapRegion.lowlands

    private func camp(
        at leg: Int, wakesAt respawnLeg: Int?, price: Int? = 2, bossDefeated: Bool? = false,
        carried: [ItemStack]? = [], worn: GearPayload? = nil
    ) -> JourneyCamp {
        JourneyCamp(
            leg: leg,
            state: JourneyStatePayload(
                balance: 0, position: leg, regionID: region.id, spendable: 0, respawnLeg: respawnLeg,
                movePointsPerLeg: price, bossDefeated: bossDefeated),
            region: region, carried: carried, worn: worn)
    }

    @Test("It says where a fall wakes the traveller, and what falling at the boss would cost")
    func rest() {
        let shallows = camp(at: 9, wakesAt: 9)
        #expect(shallows.title == "The Shallows")
        #expect(shallows.rest == [
            JourneyWalkCopy.rested, "Fall at The Anvil and you are 2 legs back: 4 Move Points to walk again."])
        #expect(camp(at: 2, wakesAt: 2, price: 1).rest.last
            == "Fall at The Anvil and you are 9 legs back: 9 Move Points to walk again.")
        #expect(camp(at: 9, wakesAt: 9, price: nil).rest.last == "Fall at The Anvil and you are 2 legs back.")
        #expect(camp(at: 9, wakesAt: 9, bossDefeated: true).rest == [JourneyWalkCopy.rested])
    }

    /// The server rests a walk at every campfire on it as soon as it is paid
    /// for, so at the first of two the second already counts.
    @Test("At a campfire the walk goes on from, it names the one further on")
    func restFurtherOn() {
        #expect(camp(at: 2, wakesAt: 9).rest == [
            "This walk goes on to The Shallows, so that is where you will wake if you fall.",
            "Fall at The Anvil and you are 2 legs back: 4 Move Points to walk again."])
    }

    @Test("Food is what heals, the most filling first, with nothing said of a bag nobody has read")
    func food() throws {
        let page = camp(at: 9, wakesAt: 9, carried: [
            ItemStack(itemID: "bread", quantity: 3), ItemStack(itemID: "wood_axe", quantity: 1), ItemStack(itemID: "pie", quantity: 1)])
        let food = try #require(page.food)
        #expect(food.map(\.title) == ["Pie", "Bread × 3"])
        #expect(food.map(JourneyCampCopy.heals) == ["Heals 60", "Heals 12 each"])
        #expect(JourneyCampCopy.carried(food) == "You carry 96 hit points of food.")
        #expect(camp(at: 9, wakesAt: 9).food.map(JourneyCampCopy.carried) == JourneyCampCopy.noFood)
        #expect(camp(at: 9, wakesAt: 9, carried: nil).food == nil)
    }

    @Test("Gear below 100 is listed with the server's own price, the most worn first, and what is too dear is not offered")
    func gear() {
        let page = camp(at: 9, wakesAt: 9, worn: GearPayload(kineticsThousandths: 6_250, pieces: [
            GearConditionPayload(itemID: "leather_hood", left: 75, repairThousandths: 1_000),
            GearConditionPayload(itemID: "strongmans_harness", left: 0, repairThousandths: 8_000),
            GearConditionPayload(itemID: "something_newer", left: 0, repairThousandths: 1_000)]))
        #expect(page.gear.map(\.id) == ["strongmans_harness", "leather_hood"])
        #expect(page.gear.map(\.isBroken) == [true, false])
        #expect(page.gear.map(\.shortfall) == ["You have 6.25 Kinetics. You need 1.75 more.", nil])
        #expect(page.gear.map(\.canAfford) == [false, true])
        #expect(page.gear.map(\.thousandths) == [8_000, 1_000])
        #expect(page.kineticsThousandths == 6_250)
        #expect(page.gear.map(JourneyCampCopy.repaired) == [
            "Ironbound Harness reads 100. It is off until you put it on.", "Leather Hood reads 100."])
        #expect(camp(at: 9, wakesAt: 9).gear.isEmpty)
    }

    @Test("Under the gear's heading stands what there is to pay with, unless a piece says it is too little")
    func gearLine() {
        func line(_ held: Int64, _ pieces: [GearConditionPayload]) -> String? {
            camp(at: 9, wakesAt: 9, worn: GearPayload(kineticsThousandths: held, pieces: pieces)).gearLine
        }
        let hood = GearConditionPayload(itemID: "leather_hood", left: 0, repairThousandths: 3_000)
        #expect(line(3_000, [hood]) == "You have 3 Kinetics")
        #expect(line(2_000, [hood]) == nil)
        #expect(camp(at: 9, wakesAt: 9).gearLine == JourneyCampCopy.nothingWorn)
    }

    @Test("While repairs are stopped the campfire says so, with no piece, price or payment")
    func stopped() {
        let page = camp(at: 9, wakesAt: 9, worn: GearPayload(kineticsThousandths: 9_000, pieces: [
            GearConditionPayload(itemID: "leather_hood", left: 0, repairThousandths: 3_000)], repairsStopped: true))
        #expect(page.repairsAreStopped && page.gear.isEmpty && page.kineticsThousandths == nil)
        #expect(page.gearLine == GearWearCopy.repairsStopped)
    }

    private func piece(left: Int, price: Int64, held: Int64) throws -> JourneyCamp.Piece {
        try #require(camp(at: 9, wakesAt: 9, worn: GearPayload(kineticsThousandths: held, pieces: [
            GearConditionPayload(itemID: "leather_hood", left: left, repairThousandths: price)])).gear.first)
    }

    @Test("Why a repair did not happen is said in the bag's own words, and never as a repair",
          arguments: GearRepairRefusal.allCases.map(GearWearCopy.refusal) + [GearWearCopy.unconfirmed])
    @MainActor func refused(reason: String) async throws {
        let repairs = JourneyCampRepairs()
        // Even when the bag has nothing below 100 by then.
        await repairs.pay(for: try piece(left: 0, price: 3_000, held: 3_000), repair: { _, _ in reason }, isWhole: { _ in true })
        #expect(repairs.said == JourneyCampRepairs.Said(line: reason, isRefusal: true))
        #expect(repairs.repairing == nil)
    }

    @Test("A repair is sent once at the price shown, and says that a broken piece is still off")
    @MainActor func paid() async throws {
        let repairs = JourneyCampRepairs()
        let broken = try piece(left: 0, price: 3_000, held: 3_000)
        var sent: [Int64] = []
        await repairs.pay(for: broken, repair: { _, price in
            sent.append(price)
            #expect(repairs.repairing == broken.id && !repairs.canPay(for: broken))
            // A second tap while the first is being answered.
            await repairs.pay(for: broken, repair: { _, price in sent.append(price); return nil }, isWhole: { _ in true })
            return nil
        }, isWhole: { $0 == broken.id })
        #expect(sent == [3_000])
        #expect(repairs.said == JourneyCampRepairs.Said(line: "Leather Hood reads 100. It is off until you put it on.", isRefusal: false))
        #expect(repairs.canPay(for: broken))
    }

    @Test("What is too dear is never sent, and a repair the bag let go of says nothing")
    @MainActor func silent() async throws {
        let repairs = JourneyCampRepairs()
        let dear = try piece(left: 0, price: 3_000, held: 2_750)
        #expect(dear.shortfall == "You have 2.75 Kinetics. You need 0.25 more.")
        await repairs.pay(for: dear, repair: { _, _ in Issue.record("it was sent"); return nil }, isWhole: { _ in true })
        #expect(repairs.said == nil)
        await repairs.pay(for: try piece(left: 25, price: 3_000, held: 3_000), repair: { _, _ in nil }, isWhole: { _ in false })
        #expect(repairs.said == nil && repairs.repairing == nil)
    }

    @Test("Every line passes the display vocabulary scan")
    func words() {
        let page = camp(
            at: 2, wakesAt: 9, carried: [ItemStack(itemID: "bread", quantity: 3)],
            worn: GearPayload(kineticsThousandths: 0, pieces: [
                GearConditionPayload(itemID: "leather_hood", left: 0, repairThousandths: 3_000)]))
        let food = page.food ?? []
        var lines = JourneyCampCopy.staticCopy + page.rest
        lines += [JourneyCampCopy.carried(food)] + food.map(JourneyCampCopy.heals) + page.gear.map(JourneyCampCopy.repaired)
        for line in lines {
            #expect(DisplayCopyPolicy.violations(in: line).isEmpty, "\(line)")
            #expect(FightSurfaceStyle.violations(in: line).isEmpty, "\(line)")
        }
    }
}
