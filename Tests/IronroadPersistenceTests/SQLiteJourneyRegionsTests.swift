import Foundation
import GRDB
import IronroadServer
import Testing

@testable import IronroadCore
@testable import IronroadPersistence

/// `wd-region-tiers`: beating the boss at the end of the road opens the next
/// region, once, and the journey carries on there. Every fight here is really
/// opened, played and submitted.
@Suite("Regions a beaten boss opens")
struct SQLiteJourneyRegionsTests {
    private static func minute(_ minutes: Double) -> Date { Date(timeIntervalSince1970: 1_788_270_000 + minutes * 60) }

    private struct UnexpectedAnswer: Error { let answer: String }

    /// One database under a server with `IRONROAD_REGION_TIERS` on or off.
    private struct World {
        let database: IronroadDatabase
        let fights: SQLiteFightStore
        let journey: SQLiteJourneyStore

        init(_ database: IronroadDatabase, tiers: Bool) {
            self.database = database
            fights = SQLiteFightStore(
                database: database, equipment: SQLiteEquipmentStore(database: database), regionTiersEnabled: tiers)
            journey = SQLiteJourneyStore(database: database, regionTiersEnabled: tiers)
        }
    }

    @Test("One win opens one region: a dearer road from its entrance, with the purse and the ordinals carried on")
    func aWinOpensTheNextRegion() async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        _ = try await walk(world, to: 11, in: "lowlands", ordinal: 1, at: 0)
        let ticket = try await opened(world, "anvil", at: 1)
        let winning = try SQLiteBeatenBossTests.play(ticket, to: .won)
        let first = try await submit(world, winning, at: 2)
        #expect(try await submit(world, winning, at: 3) == first, "a repeated submission is answered as it was")

        let state = try await world.journey.state(for: .owner)
        let region = try #require(state.region)
        #expect(region.index == 1)
        #expect(state.regionID != "lowlands")
        #expect(state.position == 0 && state.respawnLeg == nil && state.bossDefeated == false)
        #expect(state.balance == 50 - 11 && state.lastSpendOrdinal == 1)
        #expect(state.movePointsPerLeg == 2 && state.spendable == 39 / 2)
        #expect(region.stops.last?.speciesID == "moss_witch")

        // The Lowlands are closed, and the Anvil stays dead for a phone that
        // has not read the journey since.
        #expect(try await world.fights.open(
            speciesID: "anvil", levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 8, at: Self.minute(4), for: .owner
        ) == .bossDefeated)
        #expect(try await world.journey.spend(
            regionID: "lowlands", toLeg: 11, ordinal: 2, at: Self.minute(4), for: .owner) == .unknownRegion)

        let arrived = try await walk(world, to: 3, in: state.regionID, ordinal: 2, at: 5)
        #expect(arrived.balance == 39 - 3 * 2)
        #expect(arrived.arrivals.map(\.kind) == region.stops[1...3].map(\.kind))
        #expect(try await rows(world).count == 1)
    }

    @Test("A knock-out, an escape and a win in a den open nothing", arguments: [
        ("anvil", .knockedOut), ("anvil", .fled), ("moor_bandit", .won)
    ] as [(String, SQLiteFightStoreTests.Ending)])
    func nothingElseOpensOne(species: String, ending: SQLiteFightStoreTests.Ending) async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        try await fight(world, SpeciesID(rawValue: species), to: ending, at: 1)
        #expect(try await rows(world).isEmpty)
        #expect(try await world.journey.state(for: .owner).region == nil)
    }

    @Test("Each player opens a region of their own, and only with their own win")
    func twoPlayers() async throws {
        let friend = try UserID("friend")
        let world = World(try await fundedDatabase(for: [.owner, friend]), tiers: true)
        try await fight(world, to: .won, at: 1)
        #expect(try await world.journey.state(for: friend).regionID == "lowlands")

        try await fight(world, to: .won, at: 5, for: friend)
        let mine = try await world.journey.state(for: .owner), theirs = try await world.journey.state(for: friend)
        #expect(theirs.region != nil && mine.regionID != theirs.regionID)
        #expect(try await world.journey.spend(
            regionID: mine.regionID, toLeg: 1, ordinal: 1, at: Self.minute(9), for: friend) == .unknownRegion)
    }

    @Test("With the switch off a server answers as if no region had opened, and opens none")
    func switchedOff() async throws {
        let plain = World(try await fundedDatabase(), tiers: false)
        let tiered = World(try await fundedDatabase(), tiers: true)
        for world in [plain, tiered] {
            _ = try await walk(world, to: 11, in: "lowlands", ordinal: 1, at: 0)
            try await fight(world, to: .won, at: 1)
        }
        #expect(try await rows(plain).isEmpty)
        #expect(try await rows(tiered).count == 1)

        let back = World(tiered.database, tiers: false)
        let expected = try await plain.journey.state(for: .owner)
        #expect(expected.regionID == "lowlands" && expected.bossDefeated == true && expected.archive == nil)
        #expect(try await back.journey.state(for: .owner) == expected)
        #expect(try await back.journey.openEarnedRegions(at: Self.minute(9)).opened == 0)
    }

    @Test("Start-up opens what a win from before the switch has earned, once")
    func winFromBeforeTheSwitch() async throws {
        let database = try await fundedDatabase()
        try await fight(World(database, tiers: false), to: .won, at: 1)
        // A fight from before v108 kept no region.
        try await database.writer.write { try $0.execute(sql: "UPDATE fight SET region_id = NULL") }

        let world = World(database, tiers: true)
        #expect(try await world.journey.state(for: .owner).regionID == "lowlands")
        #expect(try await world.journey.openEarnedRegions(at: Self.minute(9)).opened == 1)
        #expect(try await world.journey.openEarnedRegions(at: Self.minute(10)).opened == 0)
        #expect(try await world.journey.state(for: .owner).region?.index == 1)
    }

    @Test("A knock-out in the second region wakes the traveller at its entrance, and later at its own campfire")
    func knockedOutInTheSecondRegion() async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        _ = try await walk(world, to: 11, in: "lowlands", ordinal: 1, at: 0)
        try await fight(world, to: .won, at: 1)
        try await fight(world, "reeve", to: .knockedOut, at: 5)
        let entrance = try await world.journey.state(for: .owner)
        #expect(entrance.region?.index == 1 && entrance.position == 0 && entrance.respawnLeg == nil)

        let stops = try #require(entrance.region).stops
        let camp = try #require(stops.firstIndex { $0.kind == "campfire" })
        _ = try await walk(world, to: camp + 1, in: entrance.regionID, ordinal: 2, at: 10)
        try await fight(world, "reeve", to: .knockedOut, at: 11)
        #expect(try await world.journey.state(for: .owner).position == camp)
    }

    /// `wd-region-lifecycle`: the boss's win closes its road for good.
    @Test("What was left on a road is lost when its boss falls, and could be picked up until then")
    func aPileIsLostWithItsRoad() async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        try await SQLiteFightStoreTests.farmPurse(
            world.fights, above: CombatRules.default.keptItemsOnDeath,
            openedAt: Self.minute(0), submittedAt: Self.minute(0), for: .owner)
        _ = try await walk(world, to: 11, in: "lowlands", ordinal: 1, at: 1)
        try await fight(world, to: .knockedOut, at: 2)
        let fallen = try await world.journey.state(for: .owner)
        #expect(fallen.position == 9 && fallen.furthestLeg == 11, "back at the campfire, with the boss still on the chart")
        #expect(fallen.archive == [])

        _ = try await walk(world, to: 11, in: "lowlands", ordinal: 2, at: 4)
        let pile = try await world.fights.pile(at: Self.minute(5), for: .owner)
        #expect(pile.piles?.map(\.isReached) == [true])
        let left = pile.remaining
        try await fight(world, to: .won, at: 5)
        #expect(try await world.fights.pile(at: Self.minute(7), for: .owner) == .empty)
        #expect(try await world.fights.recoverPile(at: Self.minute(7), for: .owner) == .empty)
        let after = try await world.journey.state(for: .owner)
        #expect(after.furthestLeg == 0)
        // The finished road says what it kept.
        #expect(after.archive?.map(\.legs) == [11])
        #expect(Set(after.archive?.first?.lost ?? []) == Set(left) && !left.isEmpty)
    }

    @Test("A pile picked up late has lost to the road only what had rotted, and one picked up in time nothing",
          arguments: [(0.0, 0), (4.0, 1)])
    func aFinishedRoadCountsWhatRotted(days: Double, rotted: Int) async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        try await SQLiteFightStoreTests.farmPurse(
            world.fights, above: CombatRules.default.keptItemsOnDeath + 3,
            openedAt: Self.minute(0), submittedAt: Self.minute(0), for: .owner)
        _ = try await walk(world, to: 11, in: "lowlands", ordinal: 1, at: 1)
        try await fight(world, to: .knockedOut, at: 2)
        _ = try await walk(world, to: 11, in: "lowlands", ordinal: 2, at: 4)
        let later = 5 + days * 24 * 60
        #expect(try await world.fights.recoverPile(at: Self.minute(later), for: .owner) != .empty)
        try await fight(world, to: .won, at: later + 1)

        let lost = try #require(try await world.journey.state(for: .owner).archive?.first).lost
        #expect(lost.reduce(0) { $0 + $1.quantity } == rotted)
    }

    @Test("Each player is given the region they are in, as it was stored, under the name the journey gives it")
    func theRegionToDraw() async throws {
        let friend = try UserID("friend")
        let world = World(try await fundedDatabase(for: [.owner, friend]), tiers: true)
        try await fight(world, to: .won, at: 1)

        for (user, index) in [(UserID.owner, 1), (friend, 0)] {
            let state = try await world.journey.state(for: user)
            let document = try WorldJSON.parse(try await world.journey.regionDocument(for: user))
            let region = try WorldRegion(document: document)
            #expect(region.id == state.regionID && region.params.regionIndex == index)
            #expect(state.regionDocument == region.documentKey && document.canonicalSHA256 == region.canonicalSHA256)
        }
        let switchedOff = try await World(world.database, tiers: false).journey.regionDocument(for: .owner)
        #expect(try WorldRegion(document: WorldJSON.parse(switchedOff)) == .lowlands)
    }

    /// `fi-compendium` lists what lives in country the player has been through.
    @Test("Country is walked once a leg through it is, on the player's own roads, and stays walked")
    func countryWalked() async throws {
        let friend = try UserID("friend")
        let world = World(try await fundedDatabase(for: [.owner, friend]), tiers: true)
        #expect(try await world.journey.walkedBiomes(for: .owner).isEmpty)
        _ = try await walk(world, to: 11, in: "lowlands", ordinal: 1, at: 0)
        #expect(try await world.journey.walkedBiomes(for: .owner) == ["lowland_moor"])

        try await fight(world, to: .won, at: 1)
        #expect(try await world.journey.walkedBiomes(for: .owner) == ["lowland_moor"], "nothing of the next road yet")
        let state = try await world.journey.state(for: .owner)
        let region = try WorldRegion(document: WorldJSON.parse(try await world.journey.regionDocument(for: .owner)))
        _ = try await walk(world, to: 1, in: state.regionID, ordinal: 2, at: 5)
        #expect(try await world.journey.walkedBiomes(for: .owner) == ["lowland_moor", region.biome(atDepth: 0).id])
        #expect(try await world.journey.walkedBiomes(for: friend).isEmpty)
    }

    /// The road is laid out in three kinds of country: up to where the short cut
    /// leaves it, what that goes round, and the rest.
    @Test("Country a short cut goes round is not walked, and by the road it is")
    func countryGoneRound() async throws {
        for goesRound in [false, true] {
            let world = World(try await fundedDatabase(), tiers: true)
            try await fight(world, to: .won, at: 1)
            let gate = try await shortcutOnTheChest(world, level: 1)
            let (before, missed, after) = ("pine_scarp", "high_fell", "still_grove")
            let bands = [(before, gate.fromLeg + 1), (missed, gate.toLeg), (after, 99)].map { biome, end in
                WorldJSON.object(["biome": .string(biome), "to_depth": .int(end)])
            }
            guard case .object(var fields) = try WorldJSON.parse(try await world.journey.regionDocument(for: .owner)) else {
                Issue.record("no document"); return
            }
            fields["biome_bands"] = .array(bands)
            let text = String(decoding: WorldJSON.object(fields).canonicalBytes, as: UTF8.self)
            try await world.database.writer.write { db in
                try db.execute(sql: "UPDATE journey_region SET document_json = ?", arguments: [text])
            }

            let regionID = try await world.journey.state(for: .owner).regionID
            _ = try await world.journey.spend(
                regionID: regionID, toLeg: gate.toLeg, by: goesRound ? [gate.id] : [], ordinal: 1, at: Self.minute(5),
                for: .owner)
            var walked: Set<String> = goesRound ? [before] : [before, missed]
            #expect(try await world.journey.walkedBiomes(for: .owner) == walked)
            _ = try await walk(world, to: gate.toLeg + 1, in: regionID, ordinal: 2, at: 6)
            walked.insert(after)
            #expect(try await world.journey.walkedBiomes(for: .owner) == walked)
        }
    }

    /// Boss choice repeats from the tenth region on (D19). The second region's
    /// boss is swapped for the first's to meet one sooner.
    @Test("A boss met again at the end of another region has to be beaten there too, and opens the one after")
    func sameBossAgain() async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        try await fight(world, to: .won, at: 1)
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE journey_region SET document_json = replace(document_json, 'moss_witch', 'anvil')")
        }
        #expect(try await world.journey.state(for: .owner).bossDefeated == false)

        try await fight(world, to: .won, at: 5)
        let third = try await world.journey.state(for: .owner)
        #expect(third.region?.index == 2 && third.movePointsPerLeg == 4)
        // Both roads behind are on record, with what ended each.
        #expect(third.archive?.map(\.index) == [0, 1])
        #expect(third.archive?.map(\.bossSpeciesID) == ["anvil", "anvil"])
        #expect(third.archive?.map(\.endedAt) == [Self.minute(2), Self.minute(6)])
        #expect(third.archive?.first?.regionID == "lowlands" && third.archive?.first?.name == nil)
        #expect(third.archive?.last?.name?.isEmpty == false)
        #expect(try await rows(world).map(\.index) == [1, 2])
    }

    @Test("A short cut is refused while its gate is shut; once the best level is there it costs less, and it stays open when the skill fades")
    func shortCut() async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        try await fight(world, to: .won, at: 1)
        let best = try await world.database.writer.read { db in
            try readTotals(in: db, for: .owner).first { $0.skill == .chest }?.peakLevel
        }
        let level = try #require(best)

        let shut = try await shortcutOnTheChest(world, level: level + 1)
        #expect(!shut.isOpen)
        let regionID = try await world.journey.state(for: .owner).regionID
        func take(_ shortcut: JourneyRegionPayload.Shortcut) async throws -> JourneySpendResult {
            try await world.journey.spend(
                regionID: regionID, toLeg: shortcut.toLeg, by: [shortcut.id], ordinal: 1, at: Self.minute(9), for: .owner)
        }
        #expect(try await take(shut) == .invalidLeg)

        let open = try await shortcutOnTheChest(world, level: level)
        try await world.database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES ('owner', 'chest', '2026-09-01', 40000, 1)
                """)
        }
        #expect(try await world.journey.state(for: .owner).region?.shortcuts?.first?.isOpen == true)
        guard case .spent(let arrived) = try await take(open) else { Issue.record("the gate is open"); return }
        #expect(arrived.position == open.toLeg)
        #expect(arrived.balance == 50 - open.fromLeg * 2 - open.cost)
        #expect(arrived.arrivals.map(\.leg) == Array(1..<open.fromLeg + 1) + [open.toLeg])
        // Its row alone says so too, for a phone that lost the answer.
        let walked = try await world.database.writer.read { db in try journeyLastWalk(db, for: .owner)?.steps.map(\.to) }
        #expect(walked == arrived.arrivals.map(\.leg))
        // What it went round is told as not stood on.
        #expect(try await world.journey.state(for: .owner).goneRoundLegs == Array(open.fromLeg + 1..<open.toLeg))
    }

    /// `fi-former-self` meets one in every region. Beaten in the Lowlands, it
    /// is on the next road too.
    @Test("The next road has a former self of its own, met and fought there")
    func formerSelfOnTheNextRoad() async throws {
        // 1 May 2027, so that what was worn 90 days before is known.
        let may = 348_380.0, day = 1_440.0
        let database = try IronroadDatabase.inMemory()
        for (id, xp, minute) in [("then", 20_000.0, may - 91 * day), ("since", 40_000.0, may - day)] {
            let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance"))
            _ = try await SQLiteDerivedAwardStore(
                database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 }
            ).record(
                DerivedAwardRequest(awardID: "derived-\(id)", source: source.id, skill: .endurance, xp: xp,
                                    occurredAt: Self.minute(minute), formulaVersion: 1),
                source: source, receivedAt: Self.minute(minute), for: .owner)
        }
        let world = World(database, tiers: true)
        _ = try await walk(world, to: 10, in: "lowlands", ordinal: 1, at: may)
        try await fight(world, "former_self", to: .won, at: may + 1)
        try await fight(world, to: .won, at: may + 3)

        let state = try await world.journey.state(for: .owner)
        let region = try #require(state.region)
        // Where nobody can go round it.
        let goneRound = (region.shortcuts ?? []).flatMap(\.skippedLegs)
        let leg = try #require(region.stops.indices.last {
            !["den", "boss"].contains(region.stops[$0].kind) && !goneRound.contains($0)
        })
        let arrived = try await walk(world, to: leg, in: state.regionID, ordinal: 2, at: may + 5)
        #expect(arrived.arrivals.last?.wildSpeciesID == "former_self")
        #expect(try await world.journey.state(for: .owner).recentEncounters?.last?.speciesID == "former_self")
        try await fight(world, "former_self", to: .won, at: may + 6)
        #expect(try await world.fights.open(
            speciesID: "former_self", levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 8,
            at: Self.minute(may + 8), for: .owner) == .bossDefeated)
        #expect(try await rows(world).count == 1, "it is not the boss at the end of the road")
    }

    @Test("A region's row holds all it takes to make the same region again")
    func theRecordRebuildsItsRegion() async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        try await fight(world, to: .won, at: 1)
        let row = try #require(try await rows(world).first)

        var params = WorldGenParams(generator: row.version)
        guard case .object(let recorded) = try WorldJSON.parse(row.params) else { Issue.record("no params"); return }
        try params.apply(overrides: recorded)
        let levels = try #require(try WorldJSON.parse(row.levels).arrayValue).compactMap(\.intValue)
        // The one workout there is trained the chest, the first of the fifteen,
        // so it is the busiest of the last ninety days.
        #expect(levels.count == 15 && levels[0] == 99 && levels.dropFirst().allSatisfy { $0 == 1 })

        let again = try WorldGenerator.generate(
            version: row.version, seed: try #require(UInt64(row.seed, radix: 16)), levels: levels, params: params)
        #expect(again.canonicalSHA256 == row.hash)
        #expect(Array(row.document.utf8) == again.document.canonicalBytes)
    }

    // MARK: Fixtures

    private struct Record: Sendable {
        let index: Int
        let version, seed, levels, params, document, hash: String
    }

    private func rows(_ world: World) async throws -> [Record] {
        try await world.database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM journey_region ORDER BY user_id, region_index").map { row in
                Record(index: row["region_index"], version: row["generator_version"], seed: row["seed"],
                       levels: row["levels_json"], params: row["params_json"], document: row["document_json"],
                       hash: row["document_sha256"])
            }
        }
    }

    /// The opened region's first short cut, once its gate asks for the chest,
    /// the one skill trained here.
    private func shortcutOnTheChest(_ world: World, level: Int) async throws -> JourneyRegionPayload.Shortcut {
        let found = try #require(try await world.journey.state(for: .owner).region?.shortcuts?.first)
        let old = #""gate":{"level":\#(found.level),"skill":"\#(found.skill.rawValue)"}"#
        let new = #""gate":{"level":\#(level),"skill":"chest"}"#
        try await world.database.writer.write { db in
            try db.execute(
                sql: "UPDATE journey_region SET document_json = replace(document_json, ?, ?)", arguments: [old, new])
        }
        let changed = try #require(try await world.journey.state(for: .owner).region?.shortcuts?.first)
        #expect(changed.skill == .chest && changed.level == level)
        return changed
    }

    private func opened(
        _ world: World, _ species: SpeciesID, level: Int = 99, at minute: Double, for user: UserID = .owner
    ) async throws -> FightTicket {
        let opening = try await world.fights.open(
            speciesID: species, levelsBySkill: SQLiteFightStoreTests.uniform(level), seed: 8,
            at: Self.minute(minute), for: user)
        guard case .opened(let ticket) = opening else { throw UnexpectedAnswer(answer: "\(opening)") }
        return ticket
    }

    private func submit(
        _ world: World, _ fight: SQLiteBeatenBossTests.PlayedFight, at minute: Double, for user: UserID = .owner
    ) async throws -> FightSubmission {
        try await world.fights.finish(
            fightID: fight.fightID, plays: fight.plays, fingerprint: fight.fingerprint, at: Self.minute(minute), for: user)
    }

    private func fight(
        _ world: World, _ species: SpeciesID = "anvil", to ending: SQLiteFightStoreTests.Ending, at minute: Double,
        for user: UserID = .owner
    ) async throws {
        let ticket = try await opened(world, species, level: ending == .knockedOut ? 1 : 99, at: minute, for: user)
        let answer = try await submit(world, SQLiteBeatenBossTests.play(ticket, to: ending), at: minute + 1, for: user)
        guard case .accepted = answer else { throw UnexpectedAnswer(answer: "\(answer)") }
    }

    private func walk(
        _ world: World, to leg: Int, in region: String, ordinal: Int64, at minute: Double
    ) async throws -> JourneySpendResponsePayload {
        let answer = try await world.journey.spend(
            regionID: region, toLeg: leg, ordinal: ordinal, at: Self.minute(minute), for: .owner)
        guard case .spent(let arrived) = answer else { throw UnexpectedAnswer(answer: "\(answer)") }
        return arrived
    }

    /// One settled workout worth 50 Move Points for each of `users`.
    private func fundedDatabase(for users: [UserID] = [.owner]) async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        for user in users {
            // Letting somebody in gives them this row (`SQLiteAccountCommands.admit`).
            try await database.writer.write { db in
                try provisionDefaultNotificationPreferences(for: user, at: Self.minute(-180), in: db)
            }
            try await SQLiteBeatenBossTests.fundWalks(in: database, for: user)
        }
        return database
    }
}
