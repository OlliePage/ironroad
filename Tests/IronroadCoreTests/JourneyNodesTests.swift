import Foundation
import Testing

@testable import IronroadCore

@Suite("Journey nodes")
struct JourneyNodesTests {

    // MARK: The lowlands mirror

    @Test(
        "The default constants mirror every authored lowlands leg's kind",
        arguments: [
            (0, JourneyNodeKind.waypoint), (1, .waypoint), (2, .campfire), (3, .merchant),
            (4, .gather), (5, .treasure), (6, .event), (7, .waypoint), (8, .den),
            (9, .campfire), (10, .gather), (11, .boss)
        ]
    )
    func mirrorsEveryLowlandsLeg(leg: Int, expected: JourneyNodeKind) {
        #expect(Journey.Constants.default.nodeKind(regionID: "lowlands", leg: leg) == expected)
    }

    @Test("An unknown region or leg reports no node kind")
    func unknownRegionOrLegIsNil() {
        #expect(Journey.Constants.default.nodeKind(regionID: "nowhere", leg: 0) == nil)
        #expect(Journey.Constants.default.nodeKind(regionID: "lowlands", leg: 99) == nil)
    }

    // MARK: Arrival range (Decision 2)

    @Test("A single-leg spend arrives at exactly the one leg it moved to")
    func singleLegSpendArrivesAtOneLeg() {
        #expect(Journey.arrivals(from: 2, to: 3) == [3])
    }

    @Test("A multi-leg spend arrives at every leg walked through, in order")
    func multiLegSpendArrivesAtEveryLeg() {
        #expect(Journey.arrivals(from: 2, to: 6) == [3, 4, 5, 6])
    }

    @Test("A spend that does not advance the position arrives nowhere")
    func nonAdvancingSpendArrivesNowhere() {
        #expect(Journey.arrivals(from: 5, to: 5) == [])
        #expect(Journey.arrivals(from: 5, to: 3) == [])
    }

    @Test("A spend from zero arrives at every leg from one to the destination")
    func spendFromZero() {
        #expect(Journey.arrivals(from: 0, to: 2) == [1, 2])
    }

    // MARK: TreasureTable

    @Test("A treasure pick is deterministic for the same seed, name and ordinal")
    func treasurePickIsDeterministic() {
        func pick() -> ItemStack {
            var stream = SeededStream(seed: 42, name: "treasure:lowlands", ordinals: [5])
            return TreasureTable.pick(stream: &stream)
        }
        #expect(pick() == pick())
    }

    @Test("Different legs draw independently, not the same pick every time")
    func treasurePickVariesByLeg() {
        var sawDifferentPicks = false
        var firstPick: ItemStack?
        for leg in Int64(0)..<50 {
            var stream = SeededStream(seed: 42, name: "treasure:lowlands", ordinals: [leg])
            let stack = TreasureTable.pick(stream: &stream)
            if let firstPick, firstPick != stack {
                sawDifferentPicks = true
                break
            }
            firstPick = stack
        }
        #expect(sawDifferentPicks)
    }

    @Test("Every default treasure entry is reachable and quantity is always one")
    func treasurePickCoversEveryEntry() {
        var seen = Set<ItemID>()
        for seed in UInt64(0)..<2_000 {
            var stream = SeededStream(seed: seed, name: "treasure:lowlands", ordinals: [0])
            let stack = TreasureTable.pick(stream: &stream)
            #expect(stack.quantity == 1)
            seen.insert(stack.itemID)
        }
        let expectedItems = Set(TreasureTable.default.map(\.itemID))
        #expect(seen == expectedItems)
    }

    @Test("The default treasure weights sum to a thousand")
    func defaultWeightsSumToOneThousand() {
        #expect(TreasureTable.default.reduce(0) { $0 + $1.perMille } == 1_000)
    }

    @Test("The lamp grade weights sum to a thousand")
    func lampWeightsSumToOneThousand() {
        #expect(TreasureTable.lampWeights.reduce(0) { $0 + $1.perMille } == 1_000)
    }

    @Test("A weighted pick roughly matches its stated proportions over many draws")
    func weightedPickRoughlyMatchesProportions() {
        var counts: [ItemID: Int] = [:]
        let trials = 20_000
        for seed in UInt64(0)..<UInt64(trials) {
            var stream = SeededStream(seed: seed, name: "treasure:lowlands", ordinals: [0])
            let stack = TreasureTable.pick(stream: &stream)
            counts[stack.itemID, default: 0] += 1
        }
        for entry in TreasureTable.default {
            let expected = Double(trials) * Double(entry.perMille) / 1_000
            let actual = Double(counts[entry.itemID] ?? 0)
            // Generous tolerance: this pins "roughly weighted", not an exact
            // statistical bound, over a fixed and therefore reproducible
            // sample of seeds.
            #expect(abs(actual - expected) < expected * 0.25 + 50, "\(entry.itemID)")
        }
    }

    @Test("The lamp grade weights are ordered from most common to rarest")
    func lampWeightsAreOrdered() {
        // "Favour the lesser lamp, as authored" means the weights descend
        // grade by grade, not merely that a pick lands on one of the four —
        // that weaker claim passed even with the weights in any order.
        let weights = TreasureTable.lampWeights.map(\.perMille)
        #expect(weights == weights.sorted(by: >))
    }

    // MARK: Calibration numbers (fixer pass L1)
    //
    // These pin the authored figures themselves, not just their shape —
    // moves only if `JourneyNodeRules.default`, `TreasureTable.default` or
    // `TreasureTable.lampWeights` is deliberately recalibrated.

    @Test("The default event lamp chance is pinned at 500 per mille")
    func eventLampPerMilleIsPinned() {
        #expect(JourneyNodeRules.default.eventLampPerMille == 500)
    }

    @Test("Every default treasure weight is pinned individually")
    func treasureWeightsArePinned() {
        #expect(TreasureTable.default.map(\.itemID.rawValue) == [
            "lamp_standard", "lamp_greater", "lamp_radiant", "stew", "pie"
        ])
        #expect(TreasureTable.default.map(\.perMille) == [400, 150, 50, 200, 200])
    }

    @Test("Every lamp grade weight is pinned individually")
    func lampGradeWeightsArePinned() {
        #expect(TreasureTable.lampWeights.map(\.itemID.rawValue) == [
            "lamp_lesser", "lamp_standard", "lamp_greater", "lamp_radiant"
        ])
        #expect(TreasureTable.lampWeights.map(\.perMille) == [500, 300, 150, 50])
    }

    // MARK: JourneyNodeRules.validate()

    @Test("The default rules validate")
    func defaultRulesValidate() throws {
        try JourneyNodeRules.default.validate()
    }

    @Test("The boundary values zero and a thousand both validate")
    func boundaryValuesValidate() throws {
        try JourneyNodeRules(eventLampPerMille: 0).validate()
        try JourneyNodeRules(eventLampPerMille: 1_000).validate()
    }

    @Test("A negative or over-large eventLampPerMille is rejected")
    func outOfRangeIsRejected() {
        #expect(throws: JourneyNodeRules.ValidationError.invalidEventLampPerMille) {
            try JourneyNodeRules(eventLampPerMille: -1).validate()
        }
        #expect(throws: JourneyNodeRules.ValidationError.invalidEventLampPerMille) {
            try JourneyNodeRules(eventLampPerMille: 1_001).validate()
        }
    }

    // MARK: maximumRecentGathersListed (fixer item 8)

    @Test("The default names 20 recent gathers")
    func defaultMaximumRecentGathersListed() {
        #expect(JourneyNodeRules.default.maximumRecentGathersListed == 20)
    }

    @Test("A zero or negative maximumRecentGathersListed is rejected")
    func maximumRecentGathersListedMustBePositive() {
        #expect(throws: Never.self) { try JourneyNodeRules(maximumRecentGathersListed: 1).validate() }
        #expect(throws: JourneyNodeRules.ValidationError.invalidMaximumRecentGathersListed) {
            try JourneyNodeRules(maximumRecentGathersListed: 0).validate()
        }
        #expect(throws: JourneyNodeRules.ValidationError.invalidMaximumRecentGathersListed) {
            try JourneyNodeRules(maximumRecentGathersListed: -1).validate()
        }
    }

    // MARK: Journey.Constants.validate() (fixer pass L7)

    @Test("The default constants validate: every mirrored leg names a node kind")
    func defaultConstantsValidate() throws {
        try Journey.Constants.default.validate()
    }

    @Test("A region with a leg count but no node-kind mirror is rejected")
    func mismatchedRegionsAreRejected() {
        let constants = Journey.Constants(
            regionLegCounts: ["lowlands": 12, "highlands": 5],
            regionNodeKinds: Journey.Constants.default.regionNodeKinds
        )
        #expect(throws: Journey.Constants.ValidationError.mismatchedRegions) {
            try constants.validate()
        }
    }

    @Test("A region missing a node kind for one of its legs is rejected")
    func missingLegNodeKindIsRejected() {
        var kinds = Journey.Constants.default.regionNodeKinds
        kinds["lowlands"]?[7] = nil
        let constants = Journey.Constants(
            regionLegCounts: Journey.Constants.default.regionLegCounts,
            regionNodeKinds: kinds
        )
        #expect(throws: Journey.Constants.ValidationError.missingNodeKind(regionID: "lowlands", leg: 7)) {
            try constants.validate()
        }
    }

    // MARK: Gather tables mirror (fi-gathering)

    @Test("The default constants mirror every gather leg's table id")
    func mirrorsGatherTables() {
        #expect(Journey.Constants.default.gatherTableID(regionID: "lowlands", leg: 4) == "orchard")
        #expect(Journey.Constants.default.gatherTableID(regionID: "lowlands", leg: 10) == "spring")
    }

    @Test("A non-gather leg names no gather table")
    func nonGatherLegHasNoGatherTable() {
        #expect(Journey.Constants.default.gatherTableID(regionID: "lowlands", leg: 3) == nil)
    }

    @Test("An unknown region or leg reports no gather table")
    func unknownRegionOrLegHasNoGatherTable() {
        #expect(Journey.Constants.default.gatherTableID(regionID: "nowhere", leg: 4) == nil)
        #expect(Journey.Constants.default.gatherTableID(regionID: "lowlands", leg: 99) == nil)
    }

    @Test("A gather leg missing a gather-table entry is rejected")
    func missingGatherTableIsRejected() {
        var tables = Journey.Constants.default.regionGatherTables
        tables["lowlands"]?[4] = nil
        let constants = Journey.Constants(
            regionLegCounts: Journey.Constants.default.regionLegCounts,
            regionNodeKinds: Journey.Constants.default.regionNodeKinds,
            regionGatherTables: tables
        )
        #expect(throws: Journey.Constants.ValidationError.missingGatherTable(regionID: "lowlands", leg: 4)) {
            try constants.validate()
        }
    }

    @Test("A gather leg naming an unknown table id is rejected")
    func unknownGatherTableIsRejected() {
        var tables = Journey.Constants.default.regionGatherTables
        tables["lowlands"]?[4] = "not-a-real-table"
        let constants = Journey.Constants(
            regionLegCounts: Journey.Constants.default.regionLegCounts,
            regionNodeKinds: Journey.Constants.default.regionNodeKinds,
            regionGatherTables: tables
        )
        #expect(throws: Journey.Constants.ValidationError.unknownGatherTable(
            regionID: "lowlands", leg: 4, tableID: "not-a-real-table"
        )) {
            try constants.validate()
        }
    }

    // MARK: The region's boss (fi-bosses)

    @Test("The default constants name the lowlands' boss, and an unknown region has none")
    func namesTheRegionsBoss() {
        #expect(Journey.Constants.default.regionBoss(for: "lowlands") == "anvil")
        #expect(Journey.Constants.default.regionBoss(for: "nowhere") == nil)
    }

    @Test("A den's creature and the boss live on their own legs, and nothing lives on the rest")
    func namesWhoLivesOnALeg() {
        let constants = Journey.Constants.default
        #expect(constants.resident(regionID: "lowlands", leg: 8) == "moor_bandit")
        #expect(constants.resident(regionID: "lowlands", leg: 11) == "anvil")
        #expect(constants.resident(regionID: "lowlands", leg: 7) == nil)
        #expect(constants.resident(regionID: "nowhere", leg: 8) == nil)
    }

    @Test("A den that names no creature, or an unknown one, is rejected: nobody could ever fight there",
          arguments: [[:], [8: "nobody"]] as [[Int: SpeciesID]])
    func missingDenIsRejected(dens: [Int: SpeciesID]) {
        let constants = Journey.Constants(regionDens: ["lowlands": dens])
        #expect(throws: Journey.Constants.ValidationError.missingDen(regionID: "lowlands", leg: 8)) {
            try constants.validate()
        }
    }

    @Test("A boss leg in a region that names no boss is rejected")
    func missingBossIsRejected() {
        let constants = Journey.Constants(regionBosses: [:])
        #expect(throws: Journey.Constants.ValidationError.missingBoss(regionID: "lowlands")) {
            try constants.validate()
        }
    }

    @Test("A region's boss must be one of the registry's bosses", arguments: ["nobody", "moor_bandit"] as [SpeciesID])
    func unknownBossIsRejected(speciesID: SpeciesID) {
        let constants = Journey.Constants(regionBosses: ["lowlands": speciesID])
        #expect(throws: Journey.Constants.ValidationError.unknownBoss(regionID: "lowlands", speciesID: speciesID)) {
            try constants.validate()
        }
    }

    @Test("A spend's answer says about the boss what the journey says, and both leave it out when there is nothing to say",
          arguments: [nil, false, true] as [Bool?])
    func bossDefeatedIsCarried(value: Bool?) throws {
        let state = JourneyStatePayload(
            balance: 1, position: 11, regionID: "lowlands", spendable: 1, bossDefeated: value)
        let answer = JourneySpendResponsePayload(state: state, arrivals: [])
        #expect(answer.bossDefeated == value)

        let stateJSON = try APIJSONCoding.encode(state)
        let answerJSON = try APIJSONCoding.encode(answer)
        #expect(try APIJSONCoding.decode(JourneyStatePayload.self, from: stateJSON) == state)
        #expect(try APIJSONCoding.decode(JourneySpendResponsePayload.self, from: answerJSON) == answer)
        for json in [stateJSON, answerJSON] {
            #expect(String(decoding: json, as: UTF8.self).contains("bossDefeated") == (value != nil))
        }
    }

    @Test("Bodies from before bossDefeated existed still decode, as nil")
    func journeyDecodesWithoutBossDefeated() throws {
        let state = #"{"balance":10,"position":11,"regionID":"lowlands","spendable":10,"nodeKind":"boss","lastSpendOrdinal":3}"#
        let decoded = try APIJSONCoding.decode(JourneyStatePayload.self, from: Data(state.utf8))
        #expect(decoded.position == 11 && decoded.lastSpendOrdinal == 3)
        #expect(decoded.bossDefeated == nil)

        let answer = #"{"balance":10,"position":11,"regionID":"lowlands","spendable":10,"nodeKind":"boss","arrivals":[]}"#
        #expect(try APIJSONCoding.decode(JourneySpendResponsePayload.self, from: Data(answer.utf8)).bossDefeated == nil)
    }

    // MARK: JourneyStatePayload.nodeKind is optional (fixer pass L4)

    @Test("A response body from before nodeKind existed still decodes, as nil")
    func stateDecodesWithoutNodeKind() throws {
        let json = """
            {"balance": 10, "position": 2, "regionID": "lowlands", "spendable": 10}
            """
        let decoded = try JSONDecoder().decode(JourneyStatePayload.self, from: Data(json.utf8))
        #expect(decoded.balance == 10)
        #expect(decoded.position == 2)
        #expect(decoded.regionID == "lowlands")
        #expect(decoded.spendable == 10)
        #expect(decoded.respawnLeg == nil)
        #expect(decoded.nodeKind == nil)
        #expect(decoded.recentGathers == nil)
    }
}
