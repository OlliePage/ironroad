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
        var journey: SQLiteJourneyStore

        /// With `outfits` gear falls too, and every roll for it wins.
        init(_ database: IronroadDatabase, tiers: Bool, outfits: OutfitLadder? = nil, opensOnlyWhatWasMet: Bool = false) {
            self.database = database
            fights = SQLiteFightStore(
                database: database, equipment: SQLiteEquipmentStore(database: database), outfits: outfits,
                regionTiersEnabled: tiers, gearRoll: { 0 }, opensOnlyWhatWasMet: opensOnlyWhatWasMet)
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
        #expect(try await back.journey.openEarnedRegions().opened == 0)
    }

    @Test("Start-up opens what a win from before the switch has earned, once")
    func winFromBeforeTheSwitch() async throws {
        let database = try await fundedDatabase()
        try await fight(World(database, tiers: false), to: .won, at: 1)
        // A fight from before v108 kept no region.
        try await database.writer.write { try $0.execute(sql: "UPDATE fight SET region_id = NULL") }

        let world = World(database, tiers: true)
        #expect(try await world.journey.state(for: .owner).regionID == "lowlands")
        #expect(try await world.journey.openEarnedRegions().opened == 1)
        #expect(try await world.journey.openEarnedRegions().opened == 0)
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
        _ = try await walk(
            world, to: camp + 1, through: mainWays(entrance, to: camp + 1), in: entrance.regionID, ordinal: 2, at: 10)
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
            let regionID = try await forkedRoad(world)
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

            _ = try await world.journey.spend(
                regionID: regionID, toLeg: gate.toLeg, by: goesRound ? [gate.id] : [], ordinal: 1, at: Self.minute(5),
                for: .owner)
            var walked: Set<String> = goesRound ? [before] : [before, missed]
            #expect(try await world.journey.walkedBiomes(for: .owner) == walked)
            _ = try await walk(world, to: gate.toLeg + 1, through: ["mill"], in: regionID, ordinal: 2, at: 6)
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
        let regionID = try await forkedRoad(world)
        let best = try await world.database.writer.read { db in
            try readTotals(in: db, for: .owner).first { $0.skill == .chest }?.peakLevel
        }
        let level = try #require(best)

        let shut = try await shortcutOnTheChest(world, level: level + 1)
        #expect(!shut.isOpen)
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
        // Where nobody can go round it, by a short cut or by the other way of a fork.
        let goneRound = (region.shortcuts ?? []).flatMap(\.skippedLegs)
            + (region.forks ?? []).flatMap { Array($0.fromLeg + 1..<$0.toLeg) }
        let leg = try #require(region.stops.indices.last {
            !["den", "boss"].contains(region.stops[$0].kind) && !goneRound.contains($0)
        })
        let arrived = try await walk(
            world, to: leg, through: mainWays(state, to: leg), in: state.regionID, ordinal: 2, at: may + 5)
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

    // MARK: Made aside (`wd-region-made-aside`)

    @Test("The win is saved by itself, others can save while the region is made, and the region goes in by itself")
    func theOrderOfTheWrites() async throws {
        let friend = try UserID("friend")
        var world = World(try await fundedDatabase(for: [.owner, friend]), tiers: true)
        let commits = Commits(), database = world.database, others = world.journey
        world.journey.regions.make = { index, user, levels in
            let ending = try await database.writer.read { db in
                try String.fetchOne(db, sql: "SELECT outcome FROM fight WHERE user_id = 'owner'")
            }
            #expect(ending == "won")
            let walked = try await others.spend(
                regionID: "lowlands", toLeg: 1, ordinal: 1, at: Self.minute(3), for: friend)
            guard case .spent = walked else { throw UnexpectedAnswer(answer: "\(walked)") }
            return try await WorldRegionOpening.regionInTurns(index: index, for: user, levels: levels)
        }
        let ticket = try await opened(world, "anvil", at: 1)
        let winning = try SQLiteBeatenBossTests.play(ticket, to: .won)
        database.writer.add(transactionObserver: commits, extent: .databaseLifetime)
        _ = try await submit(world, winning, at: 2)

        let tables = commits.tables
        #expect(tables.last == ["journey_region"])
        #expect(tables.count { $0.contains("journey_region") } == 1)
        let won = try #require(tables.firstIndex { $0.contains("fight") })
        let walked = try #require(tables.firstIndex { $0.contains("journey_spend") })
        #expect(won < walked && walked < tables.count - 1)
        #expect(try await world.journey.state(for: .owner).region?.index == 1)
    }

    @Test("A server that stops before the region is stored loses nothing: the next start makes it, or the next look, and the same one",
          arguments: [true, false])
    func stoppedInBetween(byTheStart: Bool) async throws {
        let straight = World(try await fundedDatabase(), tiers: true)
        try await fight(straight, to: .won, at: 1)

        let world = World(try await fundedDatabase(), tiers: true)
        _ = try await walk(world, to: 11, in: "lowlands", ordinal: 1, at: 0)
        try await fight(world, to: .won, at: 1, looking: false)
        let between = try await world.journey.state(for: .owner)
        #expect(between.regionID == "lowlands" && between.region == nil && between.bossDefeated == true)

        // Training from after the win is not in it.
        try await world.database.writer.write { db in
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', 'later', 'earned', ?)",
                           arguments: [Self.minute(60).timeIntervalSince1970])
            try db.execute(sql: """
                INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at) VALUES ('owner', 'later', 'back', 90000, 'earned', ?)
                """, arguments: [Self.minute(60).timeIntervalSince1970])
        }
        if byTheStart {
            #expect(try await world.journey.openEarnedRegions().opened == 1)
        } else {
            try await world.journey.openNextRegion(for: .owner)
        }
        let made = try await rows(world), atOnce = try await rows(straight)
        #expect(made.count == 1 && made.map(\.hash) == atOnce.map(\.hash))
    }

    @Test("Two that ask at once end with one region, the same one")
    func twoAtOnce() async throws {
        let world = World(try await fundedDatabase(), tiers: true), other = World(world.database, tiers: true)
        try await fight(world, to: .won, at: 1, looking: false)
        async let one: Void = world.journey.openNextRegion(for: .owner)
        async let two: Void = other.journey.openNextRegion(for: .owner)
        async let start = other.journey.openEarnedRegions()
        _ = try await (one, two, start)
        #expect(try await rows(world).count == 1)
        let (mine, others) = (try await world.journey.state(for: .owner), try await other.journey.state(for: .owner))
        #expect(mine.region?.index == 1 && mine == others)
    }

    @Test("A region is stored once, whoever else has made it too")
    func storedOnce() async throws {
        let world = World(try await fundedDatabase(), tiers: true), regions = world.journey.regions
        try await fight(world, to: .won, at: 1, looking: false)
        let found = try await world.database.writer.read { db in try regions.owed(db, to: .owner) }
        let owed = try #require(found)
        let made = try await regions.make(owed.index, .owner, owed.levels)
        for isFirst in [true, false] {
            let stored = try await world.database.writer.write { db in try regions.store(made, for: owed, in: db, of: .owner) }
            #expect(stored == isFirst)
        }
        #expect(try await rows(world).map(\.hash) == [made.canonicalSHA256])
    }

    @Test("A phone that gives up waiting does not stop the making")
    func thePhoneHangsUp() async throws {
        var world = World(try await fundedDatabase(), tiers: true)
        try await fight(world, to: .won, at: 1, looking: false)
        let (making, begun) = AsyncStream<Void>.makeStream(), (hungUp, hangUp) = AsyncStream<Void>.makeStream()
        world.journey.regions.make = { index, user, levels in
            begun.yield()
            for await _ in hungUp { break }
            return try await WorldRegionOpening.regionInTurns(index: index, for: user, levels: levels)
        }
        let journey = world.journey
        let phone = Task { try await journey.openNextRegion(for: .owner) }
        for await _ in making { break }
        phone.cancel()
        hangUp.yield()
        _ = await phone.result
        #expect(try await rows(world).count == 1)
    }

    @Test("When no seed gives a road the win is kept, and the seeds are not all tried again at every look")
    func noRoadToBeHad() async throws {
        var world = World(try await fundedDatabase(), tiers: true)
        let tries = Tries()
        world.journey.regions.make = { _, _, _ in
            await tries.add()
            throw UnexpectedAnswer(answer: "no road")
        }
        try await fight(world, to: .won, at: 1)
        for _ in 0..<2 { try await world.journey.openNextRegion(for: .owner) }
        #expect(await tries.count == 1)
        #expect(try await world.journey.openEarnedRegions().failed == 1)
        #expect(try await rows(world).isEmpty)
        #expect(try await world.journey.state(for: .owner).bossDefeated == true)
    }

    // MARK: Forks (`wd-route-forks`)

    @Test("A walk into a fork that does not say which way, or says one that is not there, is refused and costs nothing",
          arguments: [
            ([], 4), (["elsewhere"], 4), (["mill", "cave"], 4), (["cave", "cave"], 4), (["garden"], 5), (["cave"], 3),
            (["cave", "well"], 7), (["cave"], 8), ([], 11)
          ] as [([String], Int)])
    func aWalkSaysWhichWay(ways: [String], leg: Int) async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        let regionID = try await forkedRoad(world), before = try await world.journey.state(for: .owner)
        #expect(try await world.journey.spend(
            regionID: regionID, toLeg: leg, through: ways, ordinal: 1, at: Self.minute(5), for: .owner) == .invalidLeg)
        #expect(try await world.journey.state(for: .owner) == before)
        // As far as the fork there is one road, and nothing to say.
        #expect(try await walk(world, to: 3, in: regionID, ordinal: 1, at: 6).position == 3)
    }

    @Test("The way taken is the road from then on, and what is on it is what they come to")
    func theWayTaken() async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        let regionID = try await forkedRoad(world)
        #expect(try await world.journey.state(for: .owner).region?.forks?.map { $0.ways.map(\.id) } == [["mill", "cave"], ["inn", "well"]])

        let arrived = try await walk(world, to: 5, through: ["cave"], in: regionID, ordinal: 1, at: 5)
        #expect(arrived.arrivals.map(\.kind) == ["waypoint", "waypoint", "campfire", "den", "gather"])
        #expect(arrived.nodeKind == "gather" && arrived.balance == 50 - 5 * 2)
        let state = try await world.journey.state(for: .owner)
        #expect(state.region?.stops[4...5].map(\.id) == ["cave", "garden"])
        #expect(state.region?.forks?.map { $0.ways.map(\.id) } == [["cave"], ["inn", "well"]])
        #expect(try await kept(world) == [#"["cave"]"#])

        // One past both decides nothing.
        let next = try await walk(world, to: 9, through: ["well"], in: regionID, ordinal: 2, at: 6)
        #expect(next.arrivals.map(\.kind) == ["waypoint", "waypoint", "event", "merchant"])
        _ = try await walk(world, to: 10, in: regionID, ordinal: 3, at: 7)
        #expect(try await kept(world) == [#"["cave"]"#, #"["well"]"#, nil])
    }

    @Test("One walk may decide both forks")
    func bothForksAtOnce() async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        let regionID = try await forkedRoad(world)
        let arrived = try await walk(world, to: 9, through: ["inn", "cave"], in: regionID, ordinal: 1, at: 5)
        #expect(arrived.arrivals.suffix(6).map(\.kind) == ["den", "gather", "waypoint", "waypoint", "campfire", "merchant"])
        #expect(try await world.journey.state(for: .owner).region?.forks?.contains(where: \.isOpen) == false)
    }

    @Test("The way not taken is closed for good: a knock-out short of the fork opens nothing, and nothing on it is ever told or found")
    func theOtherWayIsClosed() async throws {
        let world = World(try await fundedDatabase(), tiers: true, opensOnlyWhatWasMet: true)
        // The fights that only move things along need not have been met.
        let anywhere = World(world.database, tiers: true)
        let regionID = try await forkedRoad(anywhere)
        _ = try await walk(world, to: 5, through: ["mill"], in: regionID, ordinal: 1, at: 5)
        #expect(try await found(world) == ["treasure"])
        // On the mill's leg they cannot fight what lives in the cave, unless one stepped out on the road there.
        if try await world.journey.state(for: .owner).recentEncounters?.contains(where: { $0.leg == 4 }) != true {
            #expect(try await world.fights.open(
                speciesID: "moor_bandit", onLeg: 4, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 8,
                at: Self.minute(6), for: .owner) == .notMet)
        }

        try await fight(anywhere, "reeve", to: .knockedOut, at: 7)
        let woken = try await world.journey.state(for: .owner)
        #expect(woken.position == 3 && woken.furthestLeg == 5)
        for ways in [["cave"], ["mill"]] {
            #expect(try await world.journey.spend(
                regionID: regionID, toLeg: 4, through: ways, ordinal: 2, at: Self.minute(9), for: .owner) == .invalidLeg)
        }
        let told = String(decoding: try APIJSONCoding.encode(woken), as: UTF8.self)
        #expect(!told.contains("cave") && !told.contains("garden") && !told.contains("herb_patch"))

        // The same way again, unasked, and on to the end of the road.
        let again = try await walk(world, to: 6, in: regionID, ordinal: 2, at: 9)
        #expect(again.arrivals.map(\.kind) == ["treasure", "waypoint", "waypoint"])
        _ = try await walk(world, to: 11, through: ["inn"], in: regionID, ordinal: 3, at: 10)
        #expect(try await found(world) == ["treasure"], "no garden, no well, and the mill once")
    }

    @Test("What lives on the way taken can be fought there")
    func theCaveCanBeFought() async throws {
        let world = World(try await fundedDatabase(), tiers: true, opensOnlyWhatWasMet: true)
        let regionID = try await forkedRoad(World(world.database, tiers: true))
        _ = try await walk(world, to: 5, through: ["cave"], in: regionID, ordinal: 1, at: 5)
        guard case .opened = try await world.fights.open(
            speciesID: "moor_bandit", onLeg: 4, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 8,
            at: Self.minute(6), for: .owner)
        else { Issue.record("the den's creature waits for them"); return }
    }

    @Test("A walk from before a way was named went by the main road, and that is the way it took")
    func aWalkFromBefore() async throws {
        let world = World(try await fundedDatabase(), tiers: true)
        let regionID = try await forkedRoad(world)
        try await world.database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO journey_spend (user_id, ordinal, region_id, from_leg, to_leg, cost, spent_at)
                VALUES ('owner', 1, ?, 0, 5, 10, ?)
                """, arguments: [regionID, Self.minute(5).timeIntervalSince1970])
        }
        let state = try await world.journey.state(for: .owner)
        #expect(state.position == 5 && state.region?.stops[4...5].map(\.id) == ["mill", "bridge"])
        #expect(state.region?.forks?.map { $0.ways.map(\.id) } == [["mill"], ["inn", "well"]])
        #expect(try await world.journey.spend(
            regionID: regionID, toLeg: 6, through: ["cave"], ordinal: 2, at: Self.minute(6), for: .owner) == .invalidLeg)
        #expect(try await walk(world, to: 6, in: regionID, ordinal: 2, at: 6).position == 6)
    }

    @Test("Each player's fork is their own")
    func twoPlayersAtAFork() async throws {
        let friend = try UserID("friend")
        let world = World(try await fundedDatabase(for: [.owner, friend]), tiers: true)
        let mine = try await forkedRoad(world), theirs = try await forkedRoad(world, at: 5, for: friend)
        _ = try await walk(world, to: 4, through: ["cave"], in: mine, ordinal: 1, at: 9)
        #expect(try await world.journey.state(for: friend).region?.forks?.first?.isOpen == true)
        guard case .spent = try await world.journey.spend(
            regionID: theirs, toLeg: 4, through: ["mill"], ordinal: 1, at: Self.minute(9), for: friend)
        else { Issue.record("the friend has not chosen yet"); return }
        #expect(try await world.journey.state(for: .owner).region?.stops[4].id == "cave")
        #expect(try await world.journey.state(for: friend).region?.stops[4].id == "mill")
    }

    @Test("What is beaten on the harder way leaves three times over, once for each creature a walk meets")
    func theHarderWayPays() async throws {
        let world = World(try await fundedDatabase(), tiers: true, outfits: .live)
        let regionID = try await forkedRoad(world)
        _ = try await walk(world, to: 4, through: ["cave"], in: regionID, ordinal: 1, at: 5)
        func left(at minute: Double) async throws -> [ItemID: Int] {
            guard case .opened(let ticket) = try await world.fights.open(
                speciesID: "moor_bandit", onLeg: 4, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 8,
                at: Self.minute(minute), for: .owner) else { throw UnexpectedAnswer(answer: "no fight") }
            let answer = try await submit(world, SQLiteBeatenBossTests.play(ticket, to: .won), at: minute + 0.5)
            guard case .accepted(let result) = answer, case .won(let drops) = result.outcome else {
                throw UnexpectedAnswer(answer: "\(answer)")
            }
            #expect(Set(drops.map(\.itemID)).count == drops.count, "one line for each thing")
            return Dictionary(uniqueKeysWithValues: drops.map { ($0.itemID, $0.quantity) })
        }
        // The second fight with the same creature leaves its own table, once, as any fight does.
        let first = try await left(at: 6), second = try await left(at: 8)
        let bandit = try #require(SpeciesRegistry.species("moor_bandit"))
        // On rolls that all win the road adds one of each of these elsewhere (`FightGearPersistenceTests`).
        for item in WildFinds.roll(from: bandit, nextRoll: { 0 }) + ["leather_hood"] {
            #expect(first[item, default: 0] >= 3 + second[item, default: 0], "\(item)")
        }
        #expect(first["leather_hood"] == 3 && second["leather_hood"] == nil)
        #expect(second.allSatisfy { first[$0.key, default: 0] >= $0.value })
        #expect(first[ItemCatalog.coins] == nil)
    }

    // MARK: Fixtures

    /// Beats the Anvil, and then puts the road of `game/tests/Fixtures/world/forked-road.json` in place of the one that opened,
    /// under its id: twelve stops at two Move Points a leg, by the mill or the cave from the third to the sixth, and by the inn
    /// or the well from the seventh to the ninth.
    private func forkedRoad(_ world: World, at minute: Double = 1, for user: UserID = .owner) async throws -> String {
        try await fight(world, to: .won, at: minute, for: user)
        let regionID = try await world.journey.state(for: user).regionID
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/world/forked-road.json")
        let document = try WorldJSON.parse(String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: "forked_road", with: regionID))
        let text = String(decoding: document.canonicalBytes, as: UTF8.self)
        try await world.database.writer.write { db in
            try db.execute(
                sql: "UPDATE journey_region SET document_json = ? WHERE user_id = ?", arguments: [text, user.rawValue])
        }
        return regionID
    }

    /// The ways to name for a walk that keeps to the main road.
    private func mainWays(_ state: JourneyStatePayload, to leg: Int) -> [String] {
        (state.region?.forks ?? []).filter { $0.isOpen && $0.fromLeg < leg }.map { $0.ways[0].id }
    }

    /// What each walk of the owner's has on record of the ways it took.
    private func kept(_ world: World) async throws -> [String?] {
        try await world.database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT ways FROM journey_spend WHERE user_id = 'owner' ORDER BY ordinal").map { $0["ways"] }
        }
    }

    /// Every chest, event and gathering place that has given the owner something.
    private func found(_ world: World) async throws -> [String] {
        try await world.database.writer.read { db in
            try String.fetchAll(db, sql: """
                SELECT kind FROM journey_node_event WHERE user_id = 'owner' AND kind IN ('treasure', 'event')
                UNION ALL SELECT 'gather' FROM journey_gather WHERE user_id = 'owner'
                """)
        }
    }

    /// The tables each saved transaction changed, in order. The database calls
    /// it on its own queue.
    private final class Commits: TransactionObserver, @unchecked Sendable {
        private let lock = NSLock()
        private var saved: [Set<String>] = []
        private var changing: Set<String> = []

        var tables: [Set<String>] { lock.withLock { saved } }

        func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool { true }
        func databaseDidChange(with event: DatabaseEvent) { _ = lock.withLock { changing.insert(event.tableName) } }
        func databaseDidCommit(_ db: Database) {
            lock.withLock {
                if !changing.isEmpty { saved.append(changing) }
                changing = []
            }
        }
        func databaseDidRollback(_ db: Database) { lock.withLock { changing = [] } }
    }

    private actor Tries {
        private(set) var count = 0
        func add() { count += 1 }
    }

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

    /// Ends a fight, and then asks for the road, as the app does while the
    /// ending is up. `looking` false is a server that stops in between.
    private func submit(
        _ world: World, _ fight: SQLiteBeatenBossTests.PlayedFight, at minute: Double, looking: Bool = true,
        for user: UserID = .owner
    ) async throws -> FightSubmission {
        let answer = try await world.fights.finish(
            fightID: fight.fightID, plays: fight.plays, fingerprint: fight.fingerprint, at: Self.minute(minute), for: user)
        if looking { try await world.journey.openNextRegion(for: user) }
        return answer
    }

    private func fight(
        _ world: World, _ species: SpeciesID = "anvil", to ending: SQLiteFightStoreTests.Ending, at minute: Double,
        looking: Bool = true, for user: UserID = .owner
    ) async throws {
        let ticket = try await opened(world, species, level: ending == .knockedOut ? 1 : 99, at: minute, for: user)
        let answer = try await submit(
            world, SQLiteBeatenBossTests.play(ticket, to: ending), at: minute + 1, looking: looking, for: user)
        guard case .accepted = answer else { throw UnexpectedAnswer(answer: "\(answer)") }
    }

    private func walk(
        _ world: World, to leg: Int, through ways: [String] = [], in region: String, ordinal: Int64, at minute: Double
    ) async throws -> JourneySpendResponsePayload {
        let answer = try await world.journey.spend(
            regionID: region, toLeg: leg, through: ways, ordinal: ordinal, at: Self.minute(minute), for: .owner)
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
