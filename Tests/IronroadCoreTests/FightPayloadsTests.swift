import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight payloads")
struct FightPayloadsTests {

    @Test("Seeds are sixteen lowercase hex digits and round-trip")
    func seedHex() {
        #expect(SeedHex.encode(0) == "0000000000000000")
        #expect(SeedHex.encode(.max) == "ffffffffffffffff")
        #expect(SeedHex.decode(SeedHex.encode(0xDEAD_BEEF)) == 0xDEAD_BEEF)
        #expect(SeedHex.decode("DEADBEEF") == nil)
        #expect(SeedHex.decode("00000000000000000") == nil)
        #expect(SeedHex.decode("zz00000000000000") == nil)
    }

    @Test("A worn-slot update needs the key and accepts null")
    func wornSlotUpdate() throws {
        let unequip = try APIJSONCoding.decode(WornSlotUpdateRequest.self, from: Data(#"{"itemID":null}"#.utf8))
        #expect(unequip.itemID == nil)
        let equip = try APIJSONCoding.decode(WornSlotUpdateRequest.self, from: Data(#"{"itemID":"iron_maul"}"#.utf8))
        #expect(equip.itemID == "iron_maul")
        #expect(throws: DecodingError.self) {
            try APIJSONCoding.decode(WornSlotUpdateRequest.self, from: Data("{}".utf8))
        }
        #expect(String(data: try APIJSONCoding.encode(WornSlotUpdateRequest(itemID: nil)), encoding: .utf8) == #"{"itemID":null}"#)
    }

    @Test("Reveal states follow the counts and the threshold")
    func revealStates() {
        let threshold = CombatRules.default.killedRepeatedlyThreshold
        let records = [
            SpeciesRecordCounts(speciesID: "anvil", fought: 0, killed: 0, killedYou: 0, dropsSeen: []),
            SpeciesRecordCounts(speciesID: "moor_bandit", fought: 2, killed: 0, killedYou: 2, dropsSeen: []),
            SpeciesRecordCounts(speciesID: "bog_zombie", fought: 3, killed: 1, killedYou: 0, dropsSeen: ["bread"]),
            SpeciesRecordCounts(speciesID: "fell_wolf", fought: 9, killed: threshold, killedYou: 1, dropsSeen: ["stew"])
        ]
        let compendium = Compendium.build(records: records)
        #expect(compendium.records.count == SpeciesRegistry.all.count)
        #expect(compendium.speciesCount == SpeciesRegistry.all.count)
        #expect(compendium.encounteredCount == 3)
        #expect(compendium.killedCount == 2)
        func record(_ id: String) -> SpeciesRecordPayload {
            compendium.records.first { $0.speciesID == id }!
        }
        #expect(record("anvil").revealState == .undiscovered && record("anvil").card == nil)
        #expect(record("anvil").art == "boss_anvil")
        #expect(record("moor_bandit").revealState == .encountered)
        #expect(record("moor_bandit").card?.weakness == .crush)
        #expect(record("moor_bandit").card?.moves.allSatisfy { $0.tell == nil } == true)
        #expect(record("moor_bandit").card?.dropTable == nil)
        #expect(record("bog_zombie").revealState == .killed)
        #expect(record("bog_zombie").card?.dropsSeen == ["bread"])
        #expect(record("bog_zombie").card?.dropTable == nil)
        #expect(record("fell_wolf").revealState == .killedRepeatedly)
        #expect(record("fell_wolf").card?.moves.contains { $0.tell != nil } == true)
        #expect(record("fell_wolf").card?.dropTable == SpeciesRegistry.species("fell_wolf")!.drops)

        let merged = Compendium.build(records: [
            SpeciesRecordCounts(speciesID: "anvil", fought: 1, killed: 0, killedYou: 1, dropsSeen: []),
            SpeciesRecordCounts(speciesID: "anvil", fought: 2, killed: 1, killedYou: 0, dropsSeen: ["coins"])
        ])
        let anvil = merged.records.first { $0.speciesID == "anvil" }!
        #expect(anvil.fought == 3 && anvil.killed == 1 && anvil.killedYou == 1)
        #expect(anvil.revealState == .killed)
        #expect(anvil.card?.dropsSeen == ["coins"])

        #expect(compendium.records.map(\.speciesID) == SpeciesRegistry.all.map(\.id.rawValue))
        #expect(record("bog_zombie").card?.moves.allSatisfy { $0.tell == nil } == true)
    }

    @Test("Compendium.build resolves each reveal state from counts alone",
          arguments: [
            (fought: 0, killed: 0, expected: RevealState.undiscovered),
            (fought: 3, killed: 0, expected: .encountered),
            (fought: 3, killed: 1, expected: .killed),
            (fought: 9, killed: CombatRules.default.killedRepeatedlyThreshold, expected: .killedRepeatedly)
          ])
    func revealStatePerCount(fought: Int, killed: Int, expected: RevealState) {
        let compendium = Compendium.build(records: [
            SpeciesRecordCounts(speciesID: "anvil", fought: fought, killed: killed, killedYou: 0, dropsSeen: [])
        ])
        let anvil = compendium.records.first { $0.speciesID == "anvil" }!
        #expect(anvil.revealState == expected)
    }

    @Test("SpeciesCardPayload round-trips with its one optional populated and empty")
    func speciesCardPayloadRoundTrip() throws {
        let withDropTable = SpeciesCardPayload(
            name: "Anvil", kind: "boss", tier: 5, lean: .maxHit, weakness: .crush,
            resistances: [.slash], maxHit: 20, accuracy: 80, defence: 40, hitPoints: 200,
            escapeThreshold: 30, moves: [EnemyMove(name: "Smash", power: 10, tell: "raises its hammer")],
            dropsSeen: ["coins"], dropTable: SpeciesRegistry.species("anvil")!.drops
        )
        #expect(try APIJSONCoding.decode(
            SpeciesCardPayload.self, from: try APIJSONCoding.encode(withDropTable)
        ) == withDropTable)

        let withoutDropTable = SpeciesCardPayload(
            name: "Moor Bandit", kind: "species", tier: 1, lean: .accuracy, weakness: .crush,
            resistances: [], maxHit: 5, accuracy: 60, defence: 10, hitPoints: 30,
            escapeThreshold: 5, moves: [EnemyMove(name: "Jab", power: 3, tell: nil)],
            dropsSeen: [], dropTable: nil
        )
        #expect(try APIJSONCoding.decode(
            SpeciesCardPayload.self, from: try APIJSONCoding.encode(withoutDropTable)
        ) == withoutDropTable)
    }

    @Test("Payloads round-trip through the API coding")
    func roundTrip() throws {
        let species = SpeciesRegistry.species("anvil")!
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill: [:]), weapon: nil, armourDefence: 0,
            prayersUnlocked: [], bag: [], speciesID: species.id, seed: 7, rulesVersion: CombatRules.default.schemaVersion
        )
        let ticket = FightTicketPayload(fightID: 12, seed: SeedHex.encode(7), input: input, species: species)
        #expect(try APIJSONCoding.decode(FightTicketPayload.self, from: try APIJSONCoding.encode(ticket)) == ticket)

        let submit = FightSubmitRequest(
            plays: [.play(.attack(1)), .play(.block), .pray("ward", lit: true), .play(.eat("stew")), .endTurn, .run],
            fingerprint: "00"
        )
        #expect(try APIJSONCoding.decode(FightSubmitRequest.self, from: try APIJSONCoding.encode(submit)) == submit)

        let bag = BagPayload(stacks: [ItemStack(itemID: "coins", quantity: 3)],
                             worn: [WornItemPayload(slot: "weapon", itemID: "iron_maul")], coins: 3)
        let result = FightResultPayload(fightID: 12, outcome: .knockedOut, turns: 4, fingerprint: "00",
                                        kept: [], dropped: [ItemStack(itemID: "coins", quantity: 3)], bag: bag)
        #expect(try APIJSONCoding.decode(FightResultPayload.self, from: try APIJSONCoding.encode(result)) == result)

        let pile = PilePayload(fightID: 12, speciesID: "anvil", droppedAt: Date(timeIntervalSince1970: 1_788_270_000),
                               remaining: [ItemStack(itemID: "coins", quantity: 3)])
        #expect(try APIJSONCoding.decode(PilePayload.self, from: try APIJSONCoding.encode(pile)) == pile)
    }
}
