import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("The page at a campfire")
struct JourneyCampTests {
    private let region = WorldMapRegion.lowlands

    private func camp(
        at leg: Int, wakesAt respawnLeg: Int?, price: Int? = 2, bossDefeated: Bool? = false, carried: [ItemStack]? = []
    ) -> JourneyCamp {
        JourneyCamp(
            leg: leg,
            state: JourneyStatePayload(
                balance: 0, position: leg, regionID: region.id, spendable: 0, respawnLeg: respawnLeg,
                movePointsPerLeg: price, bossDefeated: bossDefeated),
            region: region, carried: carried)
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

    @Test("Every line passes the display vocabulary scan")
    func words() {
        let page = camp(at: 2, wakesAt: 9, carried: [ItemStack(itemID: "bread", quantity: 3)])
        let food = page.food ?? []
        for line in JourneyCampCopy.staticCopy + page.rest + [JourneyCampCopy.carried(food)] + food.map(JourneyCampCopy.heals) {
            #expect(DisplayCopyPolicy.violations(in: line).isEmpty, "\(line)")
            #expect(FightSurfaceStyle.violations(in: line).isEmpty, "\(line)")
        }
    }
}
