import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Private rival equipment wagers")
struct RivalWagerTests {
    private static let start = Date(timeIntervalSince1970: 1_743_375_600)
    private static let terms = RivalWagerRequest(revision: 1, season: 1, yourItem: "leather_jerkin", rivalItem: "leather_hood")

    /// The comparison requires previous working sets on both sides.
    static func priorSession(in database: IronroadDatabase, at date: Date) async throws {
        let when = date.addingTimeInterval(-86_400).timeIntervalSinceReferenceDate
        try await database.writer.write { db in
            let session = #"""
                {"id":"prior","title":"Press","work":["Prior sets"],"skillXP":{},"found":[],
                 "beforeLevels":{},"afterLevels":{},"energyBefore":100,"energyAfter":90,
                 "lifts":{"press":[{"kilograms":80,"reps":8}],
                          "79D0BB3A":[{"kilograms":80,"reps":8}],
                          "bench":[{"kilograms":80,"reps":5},{"kilograms":80,"reps":5},{"kilograms":80,"reps":5},{"kilograms":80,"reps":5},{"kilograms":80,"reps":5}],
                          "row":[{"kilograms":80,"reps":5},{"kilograms":80,"reps":5},{"kilograms":80,"reps":5},{"kilograms":80,"reps":5},{"kilograms":80,"reps":5}]}}
                """#
            try db.execute(sql: """
                UPDATE rival_profile SET career_json =
                    json_set(career_json, '$.history', json_array(json_set(?, '$.date', ?)))
                WHERE user_id = 'owner'
                """, arguments: [session, when])
        }
    }

    /// A previous win, separate from the empty introductory wardrobe.
    static func giveRivalKit(in database: IronroadDatabase, for user: UserID = .owner) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE rival_profile SET career_json =
                    json_insert(career_json, '$.wardrobe.kit[#]', json_object('id', 'leather_hood'))
                WHERE user_id = ?
                """, arguments: [user.rawValue])
        }
    }

    private static func seedTraining(in db: Database, for user: UserID) throws {
        // Two days per week makes it certain the opponent will train.
        for offset in [1, 2, 8, 9, 15, 16, 22, 23] {
            let end = Self.start.timeIntervalSince1970 - Double(offset) * 86400 + 7200
            let id = "before-\(user.rawValue)-\(offset)"
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, ?, 'earned', ?)",
                           arguments: [user.rawValue, id, end])
            try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, ended_at) VALUES (?, ?, 'Lift', ?)",
                           arguments: [user.rawValue, id, end])
            try db.execute(sql: "INSERT INTO workout_exercise (user_id, workout_id, exercise_index, title) VALUES (?, ?, 0, 'Press')",
                           arguments: [user.rawValue, id])
        }
    }

    private static let gloves = "stoker_gauntlets"
    private static let nextSeason = start.addingTimeInterval(85 * 86_400)

    /// Use a real wager and the normal season rollover. Both the race ledger
    /// and the wardrobe tests start with the same lost piece.
    static func loseGauntlets(in database: IronroadDatabase, for user: UserID = .owner) async throws -> String {
        try await database.writer.write { db in
            try seedTraining(in: db, for: user)
            try bagAdjust(db, item: ItemID(rawValue: gloves), by: 1, at: start, for: user)
        }
        let store = SQLiteRivalProfileStore(database: database)
        _ = try await store.save(.init(state: .active), at: start, for: user)
        try await giveRivalKit(in: database, for: user)
        let terms = RivalWagerRequest(revision: 1, season: 1, yourItem: gloves, rivalItem: Self.terms.rivalItem)
        _ = try await store.wager(terms, at: start, for: user)
        #expect(try await database.writer.read { try SQLiteRowRivalDrop.candidate(in: $0, for: user) } == nil)
        let settled = try await store.profile(at: nextSeason, for: user)
        #expect(settled.wager?.last?.status == "lost")
        #expect(settled.season?.equipped.contains(gloves) == true)
        return try #require(try await database.writer.read { try SQLiteRowRivalDrop.candidate(in: $0, for: user) })
    }

    private func setup() async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try bagAdjust(db, item: "leather_jerkin", by: 1, at: Self.start, for: .owner)
            try bagAdjust(db, item: "coins", by: 12, at: Self.start, for: .owner)
            try db.execute(sql: "UPDATE bag_item SET worn_slot = 'body' WHERE user_id = 'owner' AND item_id = 'leather_jerkin'")
            try Self.seedTraining(in: db, for: .owner)
        }
        let store = SQLiteRivalProfileStore(database: database)
        let initial = try await store.save(.init(state: .active), at: Self.start, for: .owner)
        #expect(initial.wager?.available == ["leather_jerkin"])
        #expect(initial.season?.daysPerWeek == 2)
        #expect(initial.season?.equipped == [])
        try await Self.giveRivalKit(in: database)
        return database
    }

    @Test("Earned gear keeps its source and a spare cannot bypass wear or skill requirements")
    func privateGear() throws {
        let raw = #"""
            {"id":"prior","date":0,"title":"Push","work":[],"skillXP":{},"found":["leather_hood","blackiron_helm"],
             "beforeLevels":{},"afterLevels":{},"energyBefore":100,"energyAfter":90}
            """#
        let session = try JSONDecoder().decode(RivalSession.self, from: Data(raw.utf8))
        var wardrobe = RivalWardrobe()
        let novice = FriendLevels(levelsBySkill: [:])
        wardrobe.dress(at: novice, after: session)
        #expect(wardrobe.equipped == ["leather_hood"])
        #expect(wardrobe.reserve == ["blackiron_helm"])
        #expect(wardrobe.sources["leather_hood"] == "prior")
        for _ in 0..<GearWear.lifetime(.workout) { wardrobe.wear(["leather_hood"]) }
        wardrobe.dress(at: novice, after: session)
        #expect(wardrobe.equipped.isEmpty)
        wardrobe.dress(at: FriendLevels(levelsBySkill: [.chest: 99]))
        #expect(wardrobe.equipped == ["blackiron_helm"])
    }

    @Test("Upgrade preserves a live stake and retires only the unproven starter copies")
    func legacyHold() async throws {
        let database = try await setup()
        let store = SQLiteRivalProfileStore(database: database)
        _ = try await store.wager(Self.terms, at: Self.start, for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE rival_profile SET career_json = json_set(json_remove(career_json, '$.version'),
                    '$.wardrobe.hold.rival.id', 'blackiron_cuirass',
                    '$.wardrobe.kit', json_array(json_object('id', 'blackiron_helm'), json_object('id', 'leather_hood')))
                WHERE user_id = 'owner'
                """)
        }
        let migrated = try await store.profile(at: Self.start, for: .owner)
        #expect(migrated.wager?.locked?.rivalItem == "blackiron_cuirass")
        #expect(migrated.season?.equipped == ["leather_hood"])
        #expect(migrated.reserveGear == [])
        let after = try await store.profile(at: Self.nextSeason, for: .owner)
        #expect(after.wager?.last?.status == "lost")
        #expect(after.wager?.locked == nil)
        #expect(after.season?.equipped.contains("blackiron_cuirass") == false)
        #expect(after.reserveGear?.contains("blackiron_cuirass") == false)
        #expect(try await store.profile(at: Self.nextSeason, for: .owner) == after)
        let held = try await database.writer.read { db in
            try Int.fetchOne(db, sql: """
                SELECT json_array_length(career_json, '$.wardrobe.quarantine')
                FROM rival_profile WHERE user_id = 'owner' AND json_extract(career_json, '$.original') IS NOT NULL
                """)
        }
        #expect(held == 2)
    }

    @Test("Only the exact lost gloves can return, once, to the same player")
    func riverReturn() async throws {
        let world = try SQLiteActivityTrackStoreTests.World()
        let database = world.database, friend = SQLiteActivityTrackStoreTests.friend
        let token = try await Self.loseGauntlets(in: database)
        let other = try await Self.loseGauntlets(in: database, for: friend)
        let now = Self.nextSeason
        #expect(token != other)
        try await database.writer.write { db in
            #expect(try SQLiteRowRivalDrop.transfer(in: db, for: friend, candidate: token, at: now) == nil)
            #expect(try SQLiteRowRivalDrop.candidate(in: db, for: friend) == other)
            // A failure in the surrounding race transaction must roll back both owners.
            try db.inSavepoint {
                let returned = try SQLiteRowRivalDrop.transfer(in: db, for: .owner, candidate: token, at: now)
                #expect(returned == Self.gloves)
                return .rollback
            }
            #expect(try SQLiteRowRivalDrop.candidate(in: db, for: .owner) == token)
            #expect(try SQLiteRowRivalDrop.transfer(in: db, for: .owner, candidate: token, at: now) == Self.gloves)
            #expect(try SQLiteRowRivalDrop.transfer(in: db, for: .owner, candidate: token, at: now) == nil)
            let stacks = try bagReadStacks(db, for: .owner)
            #expect(stacks == [BagStackRow(itemID: ItemID(rawValue: Self.gloves), quantity: 1, wornSlot: nil)])
        }
        let store = SQLiteRivalProfileStore(database: database)
        let profile = try await store.profile(at: now, for: .owner)
        #expect(profile.season?.equipped.contains(Self.gloves) == false)
        #expect(profile.wager?.last?.status == "lost")
        // A win that used the first loss can never redeem a later loss.
        let terms = RivalWagerRequest(revision: 1, season: 2, yourItem: Self.gloves, rivalItem: Self.terms.rivalItem)
        _ = try await store.wager(terms, at: now, for: .owner)
        let later = now.addingTimeInterval(85 * 86_400)
        _ = try await store.profile(at: later, for: .owner)
        try await database.writer.write { db in
            let second = try #require(try SQLiteRowRivalDrop.candidate(in: db, for: .owner))
            #expect(second != token)
            #expect(try SQLiteRowRivalDrop.transfer(in: db, for: .owner, candidate: token, at: later) == nil)
            #expect(try SQLiteRowRivalDrop.candidate(in: db, for: .owner) == second)
        }
    }

    @Test("A new copy, paused profile or open wager blocks both the offer and the return")
    func riverRecheck() async throws {
        let database = try IronroadDatabase.inMemory()
        let token = try await Self.loseGauntlets(in: database)
        let store = SQLiteRivalProfileStore(database: database)
        let now = Self.nextSeason
        func refused() async throws {
            try await database.writer.write { db in
                let candidate = try SQLiteRowRivalDrop.candidate(in: db, for: .owner)
                let returned = try SQLiteRowRivalDrop.transfer(in: db, for: .owner, candidate: token, at: now)
                #expect(candidate == nil)
                #expect(returned == nil)
            }
        }
        let id = ItemID(rawValue: Self.gloves)
        try await database.writer.write { try bagAdjust($0, item: id, by: 1, at: now, for: .owner) }
        try await refused()
        try await database.writer.write { try bagAdjust($0, item: id, by: -1, at: now, for: .owner) }
        _ = try await store.save(.init(revision: 1, state: .paused), at: now, for: .owner)
        try await refused()
        _ = try await store.save(.init(revision: 2, state: .active), at: now, for: .owner)
        #expect(try await database.writer.read { try SQLiteRowRivalDrop.candidate(in: $0, for: .owner) } == token)
        try await database.writer.write { try bagAdjust($0, item: "leather_jerkin", by: 1, at: now, for: .owner) }
        let terms = RivalWagerRequest(revision: 3, season: 2, yourItem: Self.terms.yourItem, rivalItem: Self.terms.rivalItem)
        _ = try await store.wager(terms, at: now, for: .owner)
        try await refused()
        #expect(try await store.profile(at: now, for: .owner).season?.equipped.contains(Self.gloves) == true)
    }

    @Test("Only owned kit may be accepted, simultaneous devices cannot take it twice, the winner wears it next season",
          arguments: [true, false], [true, false])
    func settlement(win: Bool, visitAtRollover: Bool) async throws {
        let database = try await setup()
        let store = SQLiteRivalProfileStore(database: database)
        // Keep training and loot repeatable. A separate find can have the same
        // item ID as the stake, and shares its wear count.
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE rival_profile SET career_json = json_set(career_json, '$.checkpoint.training.seed', 17)
                WHERE user_id = 'owner'
                """)
        }
        for refused in ["coins", "pet", "blackiron_helm"] {
            let request = RivalWagerRequest(revision: 1, season: 1, yourItem: refused, rivalItem: Self.terms.rivalItem)
            await #expect(throws: RivalError.unavailable) { try await store.wager(request, at: Self.start, for: .owner) }
        }
        async let one = store.wager(Self.terms, at: Self.start, for: .owner)
        async let two = store.wager(Self.terms, at: Self.start, for: .owner)
        let (locked, retry) = try await (one, two)
        #expect(locked == retry)
        #expect(locked.wager?.locked?.status == "locked")
        #expect(locked.season?.equipped.contains(Self.terms.rivalItem) == false)
        #expect(try await database.writer.read { try bagReadWorn($0, for: .owner).isEmpty })
        let change = RivalSettings(revision: 1, state: .active, difficulty: .easy)
        await #expect(throws: RivalError.unavailable) { try await store.save(change, at: Self.start, for: .owner) }
        if win {
            try await SQLiteSkillXPStore(database: database).append(workoutID: "big", xpBySkill: [.back: 100_000_000], kind: .earned,
                                                                  occurredAt: Self.start.addingTimeInterval(3600), for: .owner)
        }
        if visitAtRollover {
            let rollover = try await store.profile(at: Self.start.addingTimeInterval(84 * 86400), for: .owner)
            #expect(rollover.season?.number == 2)
            #expect(rollover.season?.equipped.contains(Self.terms.yourItem) == !win)
        }
        // Also exercise catching up both seasons in one visit. By season
        // three a won item can be worn out and sitting in reserve.
        let after = Self.start.addingTimeInterval(170 * 86400)
        let settled = try await store.profile(at: after, for: .owner)
        #expect(settled.season?.number == 3)
        #expect(settled.wager?.locked == nil && settled.wager?.last?.season == 1)
        #expect(settled.wager?.last?.status == (win ? "won" : "lost"))
        let wardrobe = (settled.season?.equipped ?? []) + (settled.reserveGear ?? [])
        if !win { #expect(wardrobe.contains(Self.terms.yourItem)) }
        let transferred = try await database.writer.read { db in
            try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM rival_profile, json_each(career_json, '$.wardrobe.kit') AS piece
                WHERE user_id = 'owner' AND json_extract(piece.value, '$.id') = ?
                    AND json_extract(piece.value, '$.sessionID') IS NULL
                """, arguments: [Self.terms.yourItem])
        }
        #expect(transferred == (win ? 0 : 1))
        #expect(try await store.wager(Self.terms, at: after, for: .owner) == settled)
        let stacks = try await database.writer.read { try bagReadStacks($0, for: .owner) }
        for item in [Self.terms.yourItem, Self.terms.rivalItem] {
            let quantity = stacks.first { $0.itemID.rawValue == item }?.quantity ?? 0
            #expect(quantity == (win ? 1 : 0))
        }
    }

    @Test("The staked workout has one plan across devices and settles from its recorded sets or returns both pieces on timeout",
          arguments: [(true, 601), (true, 86401), (false, 86401)])
    func workout(finish: Bool, firstCheck: Int) async throws {
        let database = try await setup()
        let store = SQLiteRivalProfileStore(database: database)
        let now = Self.start, id = UUID()
        try await Self.priorSession(in: database, at: now)
        let lift = LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8)
        let start = TrainStartPayload(
            schemaVersion: 1, routineID: "push", title: "Push",
            exercises: [.init(templateID: "79D0BB3A", title: "Press", notes: nil, supersetID: nil, restSeconds: 90, targets: [lift])],
            figures: .init(
                player: .init(schemaVersion: 1, scoringVersion: 9, instant: now, bodyMassKilograms: 80, energyMultiplier: 1,
                              trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []),
                exercises: [.init(templateID: "79D0BB3A", title: "Press", entryKind: .weighted, needsWeight: true,
                                  shares: [.init(skill: "chest", share: 1)],
                                  rollingBest: .init(exerciseID: "79D0BB3A", peak: 100, referenceValue: 100, lastObservation: now),
                                  lastSets: [lift])]),
            lastXP: 900)
        let invite = RivalMeetingRequest(workoutID: id, revision: 1, weekStart: now, routineID: start.routineID)
        _ = try await store.meet(invite, start: start, at: now, for: .owner)
        let terms = RivalWagerRequest(revision: 1, season: 1, yourItem: Self.terms.yourItem,
                                      rivalItem: Self.terms.rivalItem, workoutID: id)
        let locked = try await store.wager(terms, at: now, for: .owner)
        let match = try #require(locked.match)
        #expect(try await store.wager(terms, at: now, for: .owner).match == match)
        #expect(try await store.meet(invite, start: start, at: now, for: .owner).match == match)
        if finish {
            // Match the rival's set exactly so a valid finish is a draw too.
            let rival = try #require(match.turns.first?.lift)
            let set = LoggedSet(kind: "normal", weightKilograms: rival.kilograms, repetitions: rival.reps)
            let sent = LoggedWorkoutSubmission(schemaVersion: 1, id: id.uuidString.lowercased(), routineID: "push",
                                               title: "Push", startedAt: now, endedAt: now.addingTimeInterval(600),
                                               keepBoth: false, exercises: [.init(templateID: "79D0BB3A", title: "Press",
                                                                                 supersetID: nil, sets: [set])])
            try await database.writer.write { db in
                let key = LoggedWorkouts.workoutID(for: sent.id)
                let end = sent.endedAt.timeIntervalSince1970
                try db.execute(sql: "INSERT INTO account(user_id,local_tag,joined_at) VALUES ('owner',?,1)",
                               arguments: [String(repeating: "a", count: 64)])
                try db.execute(sql: "INSERT INTO xp_award(user_id, workout_id, kind, occurred_at) VALUES ('owner',?,'earned',?)",
                               arguments: [key, end])
                try db.execute(sql: "INSERT INTO workout_log(user_id, workout_id, title, ended_at) VALUES ('owner',?,'Push',?)",
                               arguments: [key, end])
                try db.execute(sql: """
                    INSERT INTO logged_workout(user_id,workout_id,routine_id,body,started_at,ended_at,received_at)
                    VALUES ('owner',?,'push',?,?,?,?)
                    """, arguments: [key, try APIJSONCoding.encode(sent), now.timeIntervalSince1970, end, end])
            }
        }
        let later = now.addingTimeInterval(Double(firstCheck))
        let settled = try await store.profile(at: later, for: .owner)
        #expect(settled.wager?.last?.status == "draw")
        #expect(((settled.wager?.last?.playerXP ?? 0) > 0) == finish)
        #expect(settled.wager?.available == [Self.terms.yourItem])
        #expect(settled.season?.equipped.contains(Self.terms.rivalItem) == true)
        #expect(try await store.wager(terms, at: later, for: .owner) == settled)
        let snapshots = try await database.writer.read {
            try Int.fetchOne($0, sql: "SELECT count(match_json) FROM rival_meeting")
        }
        #expect(snapshots == 0)
        let result = try await database.writer.read {
            try String.fetchOne($0, sql: "SELECT outcome FROM rook_result WHERE mode = 'gear'")
        }
        #expect(result == (finish ? "draw" : nil))
        // Opening the result after midnight must still use the joint lift
        // for the first unsettled day. A second read cannot roll it again.
        let tomorrow = now.addingTimeInterval(86401)
        let profile = try await store.profile(at: tomorrow, for: .owner)
        let sessions = (profile.season?.sessions ?? []).filter { $0.date == now.addingTimeInterval(600) }
        if finish {
            #expect(sessions.count == 1)
            #expect(sessions.first?.lifts == match.careerLifts)
        } else {
            #expect(sessions.isEmpty)
        }
        #expect(try await store.profile(at: tomorrow, for: .owner) == profile)
        let next = now.addingTimeInterval(21 * 86400)
        let fresh = RivalMeetingRequest(workoutID: UUID(), revision: 1, weekStart: next, routineID: start.routineID)
        #expect(try await store.meet(fresh, start: start, at: next, for: .owner).match != nil)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM rival_meeting") } == 1)
    }

    @Test("Deleting a workout revokes its held barbell, refunds the other side and leaves the equipped spare intact")
    func barbell() async throws {
        let database = try await setup()
        let store = SQLiteRivalProfileStore(database: database)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO equipment_drop(user_id, item_id, slot, source_workout_id, base_workout_xp,
                                           roll, chance, acquired_at, equipped_at)
                VALUES ('owner', 'ironbound_barbell', 'weapon', 'before-owner-1', 100, 0.01, 0.1, 10, 12),
                       ('owner', 'ironbound_barbell', 'weapon', 'before-owner-2', 100, 0.01, 0.1, 11, NULL)
                """)
        }
        let terms = RivalWagerRequest(revision: 1, season: 1, yourItem: "ironbound_barbell", rivalItem: Self.terms.rivalItem)
        let locked = try await store.wager(terms, at: Self.start, for: .owner)
        #expect(locked.wager?.locked?.yourItem == "ironbound_barbell")
        let remaining = try await SQLiteEquipmentStore(database: database).state(for: .owner)
        #expect(remaining.items.map(\.sourceWorkoutID) == ["before-owner-1"] && remaining.items.first?.isEquipped == true)
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM equipment_drop WHERE user_id = 'owner' AND source_workout_id = 'before-owner-2'")
        }
        let cleared = try await store.profile(at: Self.start, for: .owner)
        #expect(cleared.wager?.locked == nil && cleared.wager?.last?.status == "draw")
        #expect(cleared.season?.equipped.contains(Self.terms.rivalItem) == true)
        #expect(try await SQLiteEquipmentStore(database: database).state(for: .owner) == remaining)
    }

    @Test("No late season wagers or wagers against an unreserved workout")
    func stale() async throws {
        let store = SQLiteRivalProfileStore(database: try await setup())
        let tooLate = Self.start.addingTimeInterval(7 * 86400)
        await #expect(throws: RivalError.unavailable) { try await store.wager(Self.terms, at: tooLate, for: .owner) }
        let workout = RivalWagerRequest(revision: 1, season: 1, yourItem: Self.terms.yourItem,
                                        rivalItem: Self.terms.rivalItem, workoutID: UUID())
        await #expect(throws: RivalError.stale) { try await store.wager(workout, at: tooLate, for: .owner) }
        #expect(try await store.profile(at: tooLate, for: .owner).wager?.available == [Self.terms.yourItem])
    }
}
