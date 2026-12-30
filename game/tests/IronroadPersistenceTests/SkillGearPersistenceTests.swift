import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

private let now = Date(timeIntervalSince1970: 1_790_000_000)
private func hour(_ hours: Double) -> Date { now.addingTimeInterval(hours * 3_600) }

private let abbey = 1.03 * 1.05 * 1.03 * 1.02 * 1.01 * 1.03
private let fellrunner = 1.03 * 1.04 * 1.03 * 1.02 * 1.04 * 1.03

/// One player, or two, on a fresh server. Every skill the gear asks for is
/// at 30 already, so all of the Abbey and the Fellrunner outfits can be worn.
private struct Player {
    static let friend = try! UserID("friend")
    let database: IronroadDatabase

    /// The same player once the server has started again.
    init(again database: IronroadDatabase) { self.database = database }

    init(levelsFrom granted: Date = hour(-2), database: IronroadDatabase? = nil) async throws {
        let database = try database ?? IronroadDatabase.inMemory()
        self.database = database
        let level = Double(LevelCurve.xp(forLevel: 30))
        for user in [UserID.owner, Self.friend] {
            try await SQLiteSkillXPStore(database: database).append(
                workoutID: "grant-\(user.rawValue)", xpBySkill: [.prayer: level, .endurance: level, .flexibility: level], kind: .granted,
                occurredAt: granted, for: user)
        }
    }

    private var bag: SQLiteFightStore { SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database)) }

    /// Puts all five pieces on through the bag, as a player does.
    func wear(_ setID: String, at date: Date, as user: UserID = .owner) async throws {
        let outfit = try #require(SkillGearRules.live.outfits.first { $0.setID == setID })
        for (slot, item) in zip(OutfitLadder.slots, outfit.itemIDs) {
            try await database.writer.write { try bagAdjust($0, item: item, by: 1, at: date, for: user) }
            _ = try await bag.wear(itemID: item, slot: slot, levelsBySkill: SQLiteFightStoreTests.uniform(99), at: date, for: user)
        }
    }

    /// Has the outfit behind it by so many sittings.
    func use(_ setID: String, times: Int, at date: Date) async throws {
        let outfit = try #require(SkillGearRules.live.outfits.first { $0.setID == setID })
        try await database.writer.write { db in
            for index in 0..<times { try wearGear(outfit.itemIDs, by: .workout, id: "earlier-\(index)", at: date, in: db, for: .owner) }
        }
    }

    /// The bag as the apps read it.
    func held() async throws -> BagPayload { try await bag.bag(for: .owner) }

    func uses() async throws -> [ItemID: Int] { try await database.writer.read { try readGearUses(in: $0, for: .owner) } }

    /// What a session's result says broke in it.
    func broke(in id: String) async throws -> [ItemID] {
        let results = try await SQLiteGameEventStore(database: database).unseen(limit: 50, for: .owner).outcomes
        return try #require(results.first { $0.workoutID == id }).brokenGear
    }

    func undress(at date: Date) async throws {
        for slot in OutfitLadder.slots {
            _ = try await bag.wear(itemID: nil, slot: slot, levelsBySkill: SQLiteFightStoreTests.uniform(99), at: date, for: .owner)
        }
    }

    /// A mindful sitting that ended at `date` and arrived at `received`. Hands
    /// back what the phone is told: all the Prayer XP earned so far.
    @discardableResult
    func sit(_ id: String, at date: Date, received: Date? = nil, version: ScoringVersion = .v9, as user: UserID = .owner,
             gearRoll: @escaping @Sendable (ItemID) -> Double = { _ in 0.999 }) async throws -> Double? {
        let source = try #require(DerivedAwardSources.source(id: "healthkit.mindful-minutes"))
        let request = DerivedAwardRequest(awardID: id, source: source.id, skill: .prayer, xp: 1_360, occurredAt: date,
                                          formulaVersion: ScoringVersion.current.id)
        let result = try await SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }, gearRoll: gearRoll, pilotDropRoll: { 0.999 })
            .record(request, source: source, receivedAt: received ?? date, scoringVersion: version.id, for: user)
        guard case .recorded(let totals, _) = result else { return nil }
        return totals.earned
    }

    static let runID = "activity-health-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    @discardableResult
    func run(at date: Date, ladder: OutfitLadder? = .live) async throws -> HealthActivityRecordResult {
        let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        let submission = HealthActivitySubmission(
            submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: .running,
            startedAt: date.addingTimeInterval(-1_860), endedAt: date.addingTimeInterval(-60), activeSeconds: 1_800,
            distanceMetres: 5_000, averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil,
            formulaVersion: ScoringVersion.current.id)
        return try await SQLiteHealthActivityStore(database: database, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 }, outfits: ladder)
            .record(submission, record: HealthActivities.validate(submission, now: date), receivedAt: date, for: .owner)
    }

    func replay() async throws {
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: hour(100), for: .owner)
    }

    /// What one session was paid.
    func xp(_ id: String, as user: UserID = .owner) async throws -> [String: Double] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: Row.fetchAll(
                db, sql: "SELECT skill, xp FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned'",
                arguments: [user.rawValue, id]
            ).map { ($0["skill"] as String, $0["xp"] as Double) })
        }
    }

    func finds(_ id: String) async throws -> Set<String> {
        try await database.writer.read { db in
            Set(try String.fetchAll(db, sql: "SELECT item_id FROM session_drop WHERE workout_id = ?", arguments: [id]))
        }
    }
}

private func expectRatio(_ ratio: Double, _ amounts: [String: Double], over base: [String: Double], in skill: Skill,
                         sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(base[skill.rawValue] != nil && amounts.keys.sorted() == base.keys.sorted(), sourceLocation: sourceLocation)
    for (key, amount) in base {
        #expect(abs((amounts[key] ?? 0) / amount - (key == skill.rawValue ? ratio : 1)) < 1e-9, "\(key)", sourceLocation: sourceLocation)
    }
}

/// `in-equipment-xp-loot`,
/// `docs/superpowers/specs/2026-12-28-equipment-xp-loot-design.md`.
@Suite("Prayer and Endurance gear: real sessions")
struct SkillGearPersistenceTests {

    // MARK: What is paid

    @Test("A sitting is paid for the outfit worn as it arrived, and a replay pays the same")
    func sitting() async throws {
        let bare = try await Player(), dressed = try await Player()
        try await dressed.wear("abbey", at: hour(-1))
        try await bare.sit("sitting", at: now)
        let answered = try #require(try await dressed.sit("sitting", at: now))
        let paid = try await dressed.xp("sitting")
        expectRatio(abbey, paid, over: try await bare.xp("sitting"), in: .prayer)
        #expect(abs(answered - (paid["prayer"] ?? 0)) < 1e-6, "the phone must be told what was saved")
        try await dressed.replay()
        expectRatio(1, try await dressed.xp("sitting"), over: paid, in: .prayer)
    }

    @Test("Gear put on afterwards adds nothing to an earlier sitting, and taking it off takes nothing away")
    func laterChanges() async throws {
        let bare = try await Player(), player = try await Player()
        for one in [bare, player] { try await one.sit("before", at: now) }
        try await player.wear("abbey", at: hour(1))
        for one in [bare, player] { try await one.sit("during", at: hour(2)) }
        try await player.undress(at: hour(3))
        for one in [bare, player] {
            try await one.sit("after", at: hour(4))
            try await one.replay()
        }
        expectRatio(1, try await player.xp("before"), over: try await bare.xp("before"), in: .prayer)
        expectRatio(abbey, try await player.xp("during"), over: try await bare.xp("during"), in: .prayer)
        expectRatio(1, try await player.xp("after"), over: try await bare.xp("after"), in: .prayer)
    }

    @Test("A sitting that arrives late is paid for what was worn when it arrived")
    func lateArrival() async throws {
        let bare = try await Player(), player = try await Player()
        try await player.wear("abbey", at: hour(1))
        for one in [bare, player] {
            try await one.sit("late", at: now, received: hour(2))
            try await one.replay()
        }
        expectRatio(abbey, try await player.xp("late"), over: try await bare.xp("late"), in: .prayer)
    }

    @Test("A sitting scored before gear counted keeps its XP whatever was worn, and so does a server with the engine off")
    func olderVersions() async throws {
        let bare = try await Player(), dressed = try await Player()
        try await dressed.wear("abbey", at: hour(-1))
        for one in [bare, dressed] {
            try await one.sit("sitting", at: now, version: .current)
            try await one.replay()
        }
        #expect(try await dressed.xp("sitting") == bare.xp("sitting"))
        // Version 9 pays a bare sitting what version 7 pays it.
        let nine = try await Player()
        try await nine.sit("sitting", at: now)
        expectRatio(1, try await nine.xp("sitting"), over: try await bare.xp("sitting"), in: .prayer)
    }

    @Test("One player's gear pays the other nothing")
    func twoPlayers() async throws {
        let player = try await Player()
        try await player.wear("abbey", at: hour(-1), as: Player.friend)
        try await player.sit("mine", at: now)
        try await player.sit("theirs", at: now, as: Player.friend)
        expectRatio(abbey, try await player.xp("theirs", as: Player.friend), over: try await player.xp("mine"), in: .prayer)
    }

    @Test("A run is paid for its Endurance alone, and its receipt still adds up")
    func run() async throws {
        let bare = try await Player(), dressed = try await Player()
        try await dressed.wear("fellrunner", at: hour(-1))
        for one in [bare, dressed] {
            try await one.run(at: now)
            try await one.replay()
        }
        expectRatio(fellrunner, try await dressed.xp(Player.runID), over: try await bare.xp(Player.runID), in: .endurance)
        for (one, gear) in [(bare, nil), (dressed, fellrunner)] as [(Player, Double?)] {
            let receipt = try await one.database.writer.read { try readActivityReceipt(activityID: Player.runID, in: $0, for: .owner) }
            let basis = try #require(receipt?.basis, "The receipt must still say how the XP was worked out")
            let endurance = try #require(basis.skills.first { $0.skill == "endurance" })
            #expect(abs((endurance.gearMultiplier ?? 1) - (gear ?? 1)) < 1e-9 && (endurance.gearMultiplier != nil) == (gear != nil))
            #expect(basis.skills.filter { $0.skill != "endurance" }.allSatisfy { $0.gearMultiplier == nil })
        }
        // The engine off: the outfit is on, and pays nothing.
        let off = try await Player(), offBare = try await Player()
        try await off.wear("fellrunner", at: hour(-1))
        for one in [off, offBare] { try await one.run(at: now, ladder: nil) }
        #expect(try await off.xp(Player.runID) == offBare.xp(Player.runID))
    }

    /// The Health recording arrives at t0 + 2,800 seconds and Hevy's row of the
    /// same run at t0 + 5,400.
    @Test("The second recording of one run moves nothing its gear was judged by")
    func secondRecording() async throws {
        let granted = t0.addingTimeInterval(-7_200)
        let bare = try await Player(levelsFrom: granted), dressed = try await Player(levelsFrom: granted)
        try await dressed.wear("fellrunner", at: t0.addingTimeInterval(-3_600))
        let health = healthRow(activity: .running, start: 1_000, active: 1_795, metres: 5_000, duration: 1_800)
        let hevy = hevyRow(activity: .running, active: 1_800, metres: 5_000)
        for (one, undresses) in [(bare, false), (dressed, true)] {
            try arrive(ActivityAwardRequest(record: health.record, rulesVersion: 9), one.database)
            if undresses { try await one.undress(at: t0.addingTimeInterval(4_000)) }
            try arrive(ActivityAwardRequest(record: hevy.record, rulesVersion: 9), one.database)
            #expect(try state(one.database).activities == 1)
        }
        expectRatio(fellrunner, try await dressed.xp(health.activityID), over: try await bare.xp(health.activityID), in: .endurance)
    }

    // MARK: What wears out

    @Test("The sitting that breaks an outfit is paid in full and says so, and the next is paid nothing for it")
    func wearsOut() async throws {
        let bare = try await Player(), player = try await Player()
        let outfit = try #require(SkillGearRules.live.outfits.first { $0.setID == "abbey" }).itemIDs
        try await player.wear("abbey", at: hour(-1))
        try await player.use("abbey", times: 19, at: hour(-1))
        #expect(try await player.held().gearLeft("abbey_robe") == 25)
        for one in [bare, player] {
            try await one.sit("last", at: hour(1))
            try await one.sit("next", at: hour(2))
        }
        #expect(try await player.held().worn.isEmpty)
        #expect(try await Set(player.broke(in: "last")) == Set(outfit))
        #expect(try await player.broke(in: "next").isEmpty)
        let uses = try await player.uses()
        #expect(uses == Dictionary(uniqueKeysWithValues: outfit.map { ($0, 20) }))
        for replayed in [false, true] {
            if replayed { for one in [bare, player] { try await one.replay() } }
            expectRatio(abbey, try await player.xp("last"), over: try await bare.xp("last"), in: .prayer)
            expectRatio(1, try await player.xp("next"), over: try await bare.xp("next"), in: .prayer)
            #expect(try await player.uses() == uses, "a replay wears nothing")
        }
    }

    @Test("While wear is switched off a sitting is paid for its outfit and wears nothing, and it is not charged later")
    func switchedOff() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gear-wear-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("ironroad.sqlite").path
        let bare = try await Player(), before = try await Player(database: IronroadDatabase(path: path))
        try await before.wear("abbey", at: hour(-1))
        try await before.use("abbey", times: 19, at: hour(-1))
        let uses = try await before.uses()

        let off = Player(again: try IronroadDatabase(path: path, gearWears: false))
        for one in [bare, off] { try await one.sit("while-off", at: hour(1)) }
        expectRatio(abbey, try await off.xp("while-off"), over: try await bare.xp("while-off"), in: .prayer)
        #expect(try await off.broke(in: "while-off").isEmpty)

        let after = Player(again: try IronroadDatabase(path: path))
        try await after.sit("while-off", at: hour(1))
        try await after.replay()
        #expect(try await after.uses() == uses)
        #expect(try await after.held().worn.count == 5)
        try await after.sit("after", at: hour(2))
        #expect(try await after.held().worn.isEmpty, "The twentieth")
    }

    @Test("A session wears only the gear that raised it")
    func wearsWhatItUsed() async throws {
        let prayer = try await Player(), endurance = try await Player()
        try await prayer.wear("abbey", at: hour(-1))
        try await endurance.wear("fellrunner", at: hour(-1))
        for one in [prayer, endurance] { try await one.run(at: now) }
        #expect(try await prayer.uses().isEmpty)
        #expect(try await Array(endurance.uses().values) == [1, 1, 1, 1, 1])
    }

    // MARK: What is found

    @Test("A sitting finds Prayer gear and no Endurance gear, and what it finds can be worn")
    func sittingFinds() async throws {
        let player = try await Player()
        try await player.sit("sitting", at: now, gearRoll: { _ in 0 })
        let prayer = Set(SkillGearRules.live.pieces.filter { $0.skill == .prayer }.map(\.itemID.rawValue))
        let everyWorkout = Set(GearDropTable.builtIn.entries.map(\.itemID.rawValue))
        #expect(try await player.finds("sitting") == prayer.union(everyWorkout))
        try await player.replay()
        #expect(try await player.finds("sitting") == prayer.union(everyWorkout), "a replay re-judges what was rolled and nothing else")

        _ = try await SQLiteSessionDropStore(database: player.database).open(workoutID: "sitting", at: hour(1), for: .owner)
        let store = SQLiteFightStore(database: player.database, equipment: SQLiteEquipmentStore(database: player.database))
        let levels = Dictionary(uniqueKeysWithValues: try await SQLiteSkillXPStore(database: player.database).totals(for: .owner)
            .map { ($0.skill, $0.peakLevel) })
        guard case .updated(let bag) = try await store.wear(itemID: "abbey_robe", slot: .body, levelsBySkill: levels, at: hour(1), for: .owner)
        else { Issue.record("the robe asks for Prayer 10"); return }
        #expect(bag.wornBySlot == [.body: "abbey_robe"])
        // The book asks for Prayer 70.
        guard case .updated = try await store.wear(itemID: "book_of_the_dead", slot: .shield, levelsBySkill: levels, at: hour(1), for: .owner)
        else { return }
        Issue.record("the book went on at Prayer 30")
    }

    // MARK: The server

    @Test("The server says what the worn gear adds and scores sittings to match, and does neither with the engine off", arguments: [true, false])
    func composedServer(engine: Bool) async throws {
        let player = try await Player()
        try await player.wear("abbey", at: hour(-1))
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent("skill-gear-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: archive) }
        let outfits: OutfitLadder? = engine ? .live : nil
        let stores = SQLiteStoreSet(
            database: player.database, user: .owner, energyXPDeadlinePolicy: .default, now: { now },
            projectionBodyMassResolver: { _, _, _ in 80 }, outfits: outfits, refreshExerciseTemplates: { [] })
        let composition = try await ServerComposition.build(
            stores: stores.stores,
            settings: ServerSettings(webhookSecret: "secret", webhookPath: "/hook", readAPIKey: "read", appWriteAPIKey: "write",
                                     notificationWriteAPIKey: "notify", bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(60),
                                     energyXPDeadlinePolicy: .default, archiveDirectory: archive, activityScoringEnabled: true),
            fetchWorkout: { _ in throw URLError(.fileDoesNotExist) }, currentUser: SingleOwnerUserResolver(), now: { now },
            outfits: outfits, logger: .init(label: "test.skill-gear"))
        let id = "derived-123e4567-e89b-42d3-a456-426614174001"
        let sitting = DerivedAwardRequest(awardID: id, source: "healthkit.mindful-minutes", skill: .prayer, xp: 1_360,
                                          occurredAt: now, formulaVersion: ScoringVersion.current.id)
        try await Application(router: composition.router).test(.router) { client in
            func bag(_ response: TestResponse) throws -> [SkillGearBoost]? {
                try APIJSONCoding.decode(BagPayload.self, from: Data(response.body.readableBytesView)).skillGear
            }
            try await client.execute(uri: "/bag", method: .get, headers: [.authorization: "read"]) { response in
                let boosts = try bag(response)
                #expect((boosts != nil) == engine)
                if let boosts { #expect(boosts.count == 1 && abs((boosts.multipliers(in: nil)[.prayer] ?? 0) - abbey) < 1e-9) }
            }
            try await client.execute(uri: "/skills/prayer/ledger", method: .get, headers: [.authorization: "read"]) { response in
                let page = try JSONDecoder().decode(SkillLedgerPayload.self, from: Data(response.body.readableBytesView))
                #expect(page.activeEffects.map(\.detail) == (engine ? ["+18% Prayer XP"] : []))
            }
            try await client.execute(uri: "/awards/derived", method: .post,
                                     headers: [.authorization: "write", .contentType: "application/json"],
                                     body: ByteBuffer(data: APIJSONCoding.encode(sitting))) { response in
                #expect(response.status == .ok)
            }
            // One piece off, and the outfit's own bonus goes with it.
            try await client.execute(uri: "/bag/worn/feet", method: .put,
                                     headers: [.authorization: "write", .contentType: "application/json"],
                                     body: ByteBuffer(string: #"{"itemID":null}"#)) { response in
                let boosts = try bag(response)
                #expect((boosts != nil) == engine)
                if let boosts {
                    let expectedPrayer = 1.03 * 1.05 * 1.03 * 1.02
                    let actualPrayer = boosts.multipliers(in: nil)[.prayer] ?? 0
                    #expect(abs(actualPrayer - expectedPrayer) < 1e-9)
                }
            }
        }
        let version = try await player.database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT scoring_version FROM derived_award WHERE award_id = ?", arguments: [id])
        }
        #expect(version == (engine ? ScoringVersion.withOutfits.id : ScoringVersion.current.id))
        let bare = try await Player()
        try await bare.sit(id, at: now)
        expectRatio(engine ? abbey : 1, try await player.xp(id), over: try await bare.xp(id), in: .prayer)
    }
}
