import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight payloads")
struct FightPayloadsTests {

    @Test("A preview from a pre-v4 server still decodes and uses legacy Flee rules",
          arguments: [CombatRules.v2, .v3])
    func legacyFightPreview(rules: CombatRules) throws {
        let species = SpeciesRegistry.species("moor_bandit")!
        let character = CombatStatistics.project(
            levelsBySkill: [.endurance: 10, .conditioning: 40], weapon: nil, rules: rules
        )
        let preview = FightPreviewPayload(species: species, character: character, weapon: nil,
                                          rulesVersion: rules.schemaVersion)
        var wire = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(preview)) as? [String: Any])
        wire.removeValue(forKey: "rulesVersion")
        let decoded = try APIJSONCoding.decode(FightPreviewPayload.self, from: JSONSerialization.data(withJSONObject: wire))
        #expect(decoded.character == character)
        let displayRules = try #require(CombatRules.supported(schemaVersion: decoded.rulesVersion))
        #expect(!Flee.locked(escape: decoded.character.escape, species: species, rules: displayRules))
        #expect(Flee.unlockLevel(species: species, rules: displayRules) == 5)
        #expect(Flee.chancePercent(escape: decoded.character.escape, species: species, rules: displayRules) == 90)
    }

    @Test("A ticket carries its plays and its day, and one from before either still reads")
    func openTicket() throws {
        let rules = CombatRules.default
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill: [:], weapon: nil), weapon: nil, armourDefence: 0,
            prayersUnlocked: [], bag: [], speciesID: "reeve", seed: 4, rulesVersion: rules.schemaVersion
        )
        let opened = Date(timeIntervalSince1970: 1_788_270_000)
        let ticket = FightTicketPayload(
            fightID: 7, seed: SeedHex.encode(4), input: input, species: SpeciesRegistry.species("reeve")!,
            plays: [.endTurn, .play(.attack(0))], lostAt: OpenFight.lostAt(openedAt: opened)
        )
        let decoded = try APIJSONCoding.decode(FightTicketPayload.self, from: APIJSONCoding.encode(ticket))
        #expect(decoded == ticket)
        #expect(decoded.lostAt == opened.addingTimeInterval(7 * 86_400))

        var wire = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(ticket)) as? [String: Any])
        for key in ["plays", "lostAt"] { #expect(wire.removeValue(forKey: key) != nil) }
        let older = try APIJSONCoding.decode(FightTicketPayload.self, from: JSONSerialization.data(withJSONObject: wire))
        #expect(older.plays == nil && older.lostAt == nil && older.holding([.endTurn]).plays == [.endTurn])
    }

    @Test("A versioned preview retains the server's selected rules", arguments: [2, 3, 4])
    func versionedFightPreview(version: Int) throws {
        let rules = try #require(CombatRules.supported(schemaVersion: version))
        let preview = FightPreviewPayload(
            species: SpeciesRegistry.species("moor_bandit")!,
            character: CombatStatistics.project(levelsBySkill: [:], weapon: nil, rules: rules),
            weapon: nil, rulesVersion: version
        )
        #expect(try APIJSONCoding.decode(FightPreviewPayload.self, from: APIJSONCoding.encode(preview)) == preview)
    }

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

    @Test("Only land already walked says what it follows, in the names the skills go by")
    func landsWalked() throws {
        #expect(Compendium.build(records: []).biomes == [])
        #expect(Compendium.build(records: [], walkedBiomes: ["lowland_moor", "nowhere"]).biomes == [
            BiomeNotePayload(id: "lowland_moor", name: "Lowland moor", line: "Follows no skill. It is there for everyone.")
        ])
        func line(_ id: String) throws -> String {
            BiomeNotePayload(try #require(WorldRegistry.biomes.first { $0.id == id })).line
        }
        #expect(try line("still_grove") == "Follows Prayer and Flexibility.")
        #expect(try line("pine_scarp") == "Follows Quads, Calves and Hamstrings.")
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
        let fled = Compendium.build(records: [
            SpeciesRecordCounts(speciesID: "fell_wolf", fought: 6, killed: 2, killedYou: 1, dropsSeen: [], walkedPast: 1),
            SpeciesRecordCounts(speciesID: "fell_wolf", fought: 1, killed: 0, killedYou: 0, dropsSeen: [], walkedPast: 2)
        ]).records.first { $0.speciesID == "fell_wolf" }
        #expect(fled?.fled == 4)
        #expect(fled?.walkedPast == 3)

        let anvil = merged.records.first { $0.speciesID == "anvil" }!
        #expect(anvil.fought == 3 && anvil.killed == 1 && anvil.killedYou == 1)
        #expect(anvil.revealState == .killedRepeatedly)
        #expect(anvil.card?.dropsSeen == ["coins"])

        #expect(compendium.records.map(\.speciesID) == SpeciesRegistry.all.map(\.id.rawValue))
        #expect(record("bog_zombie").card?.moves.allSatisfy { $0.tell == nil } == true)
    }

    @Test("Compendium.build resolves each reveal state from counts alone; a boss skips the steps after its first kill",
          arguments: [
            (id: "moor_bandit", fought: 0, killed: 0, expected: .undiscovered),
            (id: "moor_bandit", fought: 3, killed: 0, expected: .encountered),
            (id: "moor_bandit", fought: 3, killed: 1, expected: .killed),
            (id: "moor_bandit", fought: 9, killed: 4, expected: .killed),
            (id: "moor_bandit", fought: 9, killed: 5, expected: .killedRepeatedly),
            (id: "anvil", fought: 0, killed: 0, expected: .undiscovered),
            (id: "anvil", fought: 3, killed: 0, expected: .encountered),
            (id: "anvil", fought: 3, killed: 1, expected: .killedRepeatedly)
          ] as [(id: SpeciesID, fought: Int, killed: Int, expected: RevealState)])
    func revealStatePerCount(id: SpeciesID, fought: Int, killed: Int, expected: RevealState) {
        #expect(Self.record(fought: fought, killed: killed, for: id).revealState == expected)
    }

    /// Ollie, 22 December 2026: a beaten boss cannot be fought again, so the
    /// one kill it can give has to teach everything.
    @Test("What a move means, how hard it hits and the full drop table show after five kills, and after one for a boss",
          arguments: SpeciesRegistry.all.map(\.id))
    func everythingIsKnown(id: SpeciesID) throws {
        let species = try #require(SpeciesRegistry.species(id))
        try #require(species.moves.contains { $0.tell != nil })
        for killed in [0, 1, 4, 5] {
            let known = killed >= (species.isBoss ? 1 : 5)
            let card = try #require(Self.record(fought: 5, killed: killed, for: id).card)
            #expect(card.moves.map(\.tell) == species.moves.map { known ? $0.tell : nil }, "\(killed) kills")
            #expect(card.moves.map(\.ceiling) == species.moves.map {
                known ? MaxHit.ceiling(of: $0, species: species, rules: .v6) : nil
            }, "\(killed) kills")
            #expect(card.dropTable == (known ? species.drops : nil), "\(killed) kills")
        }
    }

    @Test("SpeciesCardPayload round-trips with its optionals populated and empty")
    func speciesCardPayloadRoundTrip() throws {
        let ceiling = MaxHitCeiling(rulesVersion: 2, maximum: 42, withoutCritical: 28)
        let withDropTable = SpeciesCardPayload(
            name: "Anvil", kind: "boss", tier: 5, lean: .maxHit, weakness: .crush,
            resistances: [.slash], accuracy: 80, defence: 40, hitPoints: 200, escapeThreshold: 30,
            ceiling: ceiling,
            moves: [BestiaryMovePayload(name: "Smash", tell: "raises its hammer", ceiling: ceiling)],
            dropsSeen: ["coins"], dropTable: SpeciesRegistry.species("anvil")!.drops
        )
        #expect(try APIJSONCoding.decode(
            SpeciesCardPayload.self, from: try APIJSONCoding.encode(withDropTable)
        ) == withDropTable)

        let withoutDropTable = SpeciesCardPayload(
            name: "Moor Bandit", kind: "species", tier: 1, lean: .accuracy, weakness: .crush,
            resistances: [], accuracy: 60, defence: 10, hitPoints: 30, escapeThreshold: 5,
            ceiling: nil, moves: [BestiaryMovePayload(name: "Jab", tell: nil, ceiling: nil)],
            dropsSeen: [], dropTable: nil
        )
        #expect(try APIJSONCoding.decode(
            SpeciesCardPayload.self, from: try APIJSONCoding.encode(withoutDropTable)
        ) == withoutDropTable)
    }

    static func record(_ state: RevealState, for id: SpeciesID) -> SpeciesRecordPayload {
        let counts: (fought: Int, killed: Int) = switch state {
        case .undiscovered: (0, 0)
        case .encountered: (1, 0)
        case .killed: (1, 1)
        case .killedRepeatedly: (9, CombatRules.default.killedRepeatedlyThreshold)
        }
        return record(fought: counts.fought, killed: counts.killed, for: id)
    }

    static func record(fought: Int, killed: Int, for id: SpeciesID) -> SpeciesRecordPayload {
        let payload = Compendium.build(records: [
            SpeciesRecordCounts(speciesID: id, fought: fought, killed: killed, killedYou: 0, dropsSeen: [])
        ], rules: .v6)
        return payload.records.first { $0.speciesID == id.rawValue }!
    }

    @Test("The creature's Max Hit shows from the first encounter; each move's once the move is learned")
    func maxHitRevealGates() throws {
        for species in SpeciesRegistry.all {
            let creature = MaxHit.ceiling(of: species, rules: .v6)
            let moves = species.moves.map { MaxHit.ceiling(of: $0, species: species, rules: .v6) }

            #expect(Self.record(.undiscovered, for: species.id).card == nil)
            // A boss has no killed-once step: its one kill teaches it all.
            for state in species.isBoss ? [RevealState.encountered] : [.encountered, .killed] {
                let card = try #require(Self.record(state, for: species.id).card)
                #expect(card.ceiling == creature, "\(species.id.rawValue) \(state)")
                #expect(card.moves.allSatisfy { $0.ceiling == nil }, "\(species.id.rawValue) \(state)")
            }
            let learned = try #require(Self.record(.killedRepeatedly, for: species.id).card)
            #expect(learned.ceiling == creature)
            #expect(learned.moves.map(\.ceiling) == moves, "\(species.id.rawValue)")
            #expect(learned.moves.map(\.name) == species.moves.map(\.name))
        }
    }

    @Test("The Max Hit reveal gates are rules, not code")
    func maxHitRevealGatesAreConfigurable() throws {
        let rules = CombatRules(creatureMaxHitRevealState: .killed, moveMaxHitRevealState: .killed)
        let anvil = SpeciesRegistry.species("anvil")!
        func card(fought: Int, killed: Int) -> SpeciesCardPayload? {
            Compendium.build(
                records: [SpeciesRecordCounts(speciesID: anvil.id, fought: fought, killed: killed,
                                              killedYou: 0, dropsSeen: [])],
                rules: rules
            ).records.first { $0.speciesID == "anvil" }?.card
        }
        let encountered = try #require(card(fought: 1, killed: 0))
        #expect(encountered.ceiling == nil)
        let killed = try #require(card(fought: 1, killed: 1))
        #expect(killed.ceiling == MaxHit.ceiling(of: anvil, rules: rules))
        #expect(killed.moves.allSatisfy { $0.ceiling != nil })
    }

    /// The compendium exactly as phone builds before 2026-09-23 decode it,
    /// frozen here. Those builds require the card's `maxHit` and every move's
    /// `power`; while one may still be installed, the server must satisfy this.
    private struct PreCeilingCompendium: Codable {
        struct Move: Codable {
            let name: String
            let power: Int
            let tell: String?
        }
        struct Card: Codable {
            let name: String
            let kind: String
            let tier: Int
            let lean: Lean
            let weakness: DamageType
            let resistances: [DamageType]
            let maxHit: Int
            let accuracy: Int
            let defence: Int
            let hitPoints: Int
            let escapeThreshold: Int
            let moves: [Move]
            let dropsSeen: [ItemID]
            let dropTable: DropTable?
        }
        struct Record: Codable {
            let speciesID: String
            let art: String
            let isBoss: Bool
            let revealState: RevealState
            let fought: Int
            let killed: Int
            let killedYou: Int
            let card: Card?
        }
        let records: [Record]
        let speciesCount: Int
        let encounteredCount: Int
        let killedCount: Int
        let killedRepeatedlyThreshold: Int
    }

    @Test("A phone build from before the ceilings still decodes the compendium the server now sends")
    func installedPhoneStillDecodes() throws {
        let current = Compendium.build(records: [
            SpeciesRecordCounts(speciesID: "moor_bandit", fought: 2, killed: 0, killedYou: 2, dropsSeen: []),
            SpeciesRecordCounts(speciesID: "bog_zombie", fought: 3, killed: 1, killedYou: 0, dropsSeen: ["bread"]),
            SpeciesRecordCounts(speciesID: "anvil", fought: 9, killed: CombatRules.default.killedRepeatedlyThreshold,
                                killedYou: 1, dropsSeen: ["stew"])
        ])
        let decoded = try APIJSONCoding.decode(PreCeilingCompendium.self, from: try APIJSONCoding.encode(current))
        #expect(decoded.records.map(\.revealState) == current.records.map(\.revealState))
        #expect(decoded.records.map(\.speciesID) == current.records.map(\.speciesID))
    }

    @Test("The current decoder reads an old server's compendium, and one without the retired keys")
    func currentPhoneDecodesEitherServer() throws {
        let anvil = SpeciesRegistry.species("anvil")!
        let weakness = try #require(anvil.weakness)
        let oldServer = PreCeilingCompendium(
            records: [PreCeilingCompendium.Record(
                speciesID: "anvil", art: anvil.art, isBoss: true, revealState: .killed,
                fought: 1, killed: 1, killedYou: 0,
                card: PreCeilingCompendium.Card(
                    name: anvil.name, kind: anvil.kind, tier: anvil.tier, lean: anvil.lean,
                    weakness: weakness, resistances: anvil.resistances, maxHit: anvil.maxHit,
                    accuracy: anvil.accuracy, defence: anvil.defence, hitPoints: anvil.hitPoints,
                    escapeThreshold: anvil.escapeThreshold,
                    moves: anvil.moves.map { PreCeilingCompendium.Move(name: $0.name, power: $0.power, tell: nil) },
                    dropsSeen: [], dropTable: nil
                )
            )],
            speciesCount: 1, encounteredCount: 1, killedCount: 1, killedRepeatedlyThreshold: 5
        )
        let fromOldServer = try APIJSONCoding.decode(CompendiumPayload.self, from: try APIJSONCoding.encode(oldServer))
        let card = try #require(fromOldServer.records.first?.card)
        #expect(fromOldServer.records.first?.revealState == .killed)
        #expect(card.ceiling == nil)
        #expect(card.moves.map(\.name) == anvil.moves.map(\.name))

        let withoutRetiredKeys = SpeciesCardPayload(
            name: anvil.name, kind: anvil.kind, tier: anvil.tier, lean: anvil.lean,
            weakness: weakness, resistances: anvil.resistances, accuracy: anvil.accuracy,
            defence: anvil.defence, hitPoints: anvil.hitPoints, escapeThreshold: anvil.escapeThreshold,
            ceiling: MaxHit.ceiling(of: anvil),
            moves: anvil.moves.map { BestiaryMovePayload(name: $0.name, tell: nil, ceiling: nil) },
            dropsSeen: [], dropTable: nil
        )
        let json = try APIJSONCoding.encode(withoutRetiredKeys)
        let object = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        #expect(object["maxHit"] == nil)
        let firstMove = try #require((object["moves"] as? [[String: Any]])?.first)
        #expect(firstMove["power"] == nil)
        #expect(try APIJSONCoding.decode(SpeciesCardPayload.self, from: json) == withoutRetiredKeys)
    }

    @Test("A bag says what the worn outfit adds, and says nothing new where outfits do not count")
    func bagLiftingBoost() throws {
        func decoded(_ bag: BagPayload) throws -> BagPayload { try APIJSONCoding.decode(BagPayload.self, from: APIJSONCoding.encode(bag)) }
        let bag = BagPayload(stacks: [], worn: [WornItemPayload(slot: "head", itemID: "leather_hood")], coins: 0)
        #expect(try decoded(bag.withLiftingXPMultiplier(1.5).withMixingAvailable(true)).liftingXPMultiplier == 1.5)
        #expect(try decoded(bag.withMixingAvailable(true).withLiftingXPMultiplier(1.5)).mixingAvailable)
        #expect(try decoded(bag).liftingXPMultiplier == nil)
        let object = try #require(try JSONSerialization.jsonObject(with: APIJSONCoding.encode(bag.withLiftingXPMultiplier(nil))) as? [String: Any])
        #expect(Set(object.keys) == ["stacks", "worn", "coins"])
    }

    @Test("A bag says that the shop is open only when it is, and keeps saying so beside everything else")
    func bagShopOpen() throws {
        func decoded(_ bag: BagPayload) throws -> BagPayload { try APIJSONCoding.decode(BagPayload.self, from: APIJSONCoding.encode(bag)) }
        let bag = BagPayload(stacks: [ItemStack(itemID: "bread", quantity: 1)], worn: [], coins: 0)
        let open = bag.withShopOpen(true)
        #expect(try decoded(open).shopOpen)
        #expect(try decoded(open.withMixingAvailable(true).withLiftingXPMultiplier(1.5).withSkillGear([])).shopOpen)
        // Shut, the bag is sent as an older server sends it, and an older server's bag shows no way in.
        #expect(try APIJSONCoding.encode(bag.withShopOpen(false)) == APIJSONCoding.encode(bag))
        let older = Data(#"{"coins":0,"stacks":[],"worn":[]}"#.utf8)
        #expect(try !APIJSONCoding.decode(BagPayload.self, from: older).shopOpen)
    }

    @Test("A bag says what the worn Prayer and Endurance gear raises, and keeps it beside everything else")
    func bagSkillGear() throws {
        func decoded(_ bag: BagPayload) throws -> BagPayload { try APIJSONCoding.decode(BagPayload.self, from: APIJSONCoding.encode(bag)) }
        let bag = BagPayload(stacks: [], worn: [WornItemPayload(slot: "body", itemID: "abbey_robe")], coins: 0)
        let boosts: [SkillGearBoost] = [.init(skill: .prayer, activity: nil, multiplier: 1.05),
                                        .init(skill: .endurance, activity: .swimming, multiplier: 1.1)]
        let full = bag.withSkillGear(boosts).withLiftingXPMultiplier(1.5).withMixingAvailable(true)
        #expect(try decoded(full) == full && full.skillGear == boosts && full.liftingXPMultiplier == 1.5)
        // Nothing on is not the same as a server that does not count it.
        #expect(try decoded(bag.withSkillGear([])).skillGear == [])
        #expect(try decoded(bag).skillGear == nil)
    }

    @Test("Payloads round-trip through the API coding")
    func roundTrip() throws {
        let species = SpeciesRegistry.species("anvil")!
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill: [:], weapon: nil), weapon: nil, armourDefence: 0,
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
        let written = try APIJSONCoding.encode(result)
        #expect(try APIJSONCoding.decode(FightResultPayload.self, from: written) == result)
        #expect(!String(decoding: written, as: UTF8.self).contains("formerSelfLeg"), "only a former self stands anywhere next")

        let pile = PilePayload(fightID: 12, speciesID: "anvil", droppedAt: Date(timeIntervalSince1970: 1_788_270_000),
                               remaining: [ItemStack(itemID: "coins", quantity: 3)])
        #expect(try APIJSONCoding.decode(PilePayload.self, from: try APIJSONCoding.encode(pile)) == pile)
    }
}
