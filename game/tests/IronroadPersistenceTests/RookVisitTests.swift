import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("A free visit from the private rival")
struct RookVisitTests {
    private static let now = Date(timeIntervalSince1970: 1_788_270_000)
    private static let day = 86_400.0
    private static let rules: RandomEventRules = {
        var rules = RandomEventRules(arrivalChancePercent: 100, cosmeticChancePercent: 100)
        rules.rookVisitsEnabled = true
        return rules
    }()

    private func events(_ db: IronroadDatabase) -> SQLiteRandomEventStore {
        .init(database: db, enabled: true, liftingVisitorsEnabled: true, rookVisitsEnabled: true)
    }

    @Test("An active visitor follows the owner's wardrobe without changing either player's scorecard")
    func currentVisitorOutfit() async throws {
        let database = try IronroadDatabase.inMemory(), now = Self.now, board = events(database)
        let profiles = SQLiteRivalProfileStore(database: database, roadVisits: true)
        let other = try UserID("friend")
        let visit = RookVisit(name: "Kit", race: .init(kind: .walking, metres: 2_000, seconds: 1_800))
        let event = visit.payload(id: 0, grade: .standard, arrival: now, deadline: now.addingTimeInterval(Self.day))
        let json = String(decoding: try APIJSONCoding.encode(event), as: UTF8.self)
        for player in [UserID.owner, other] {
            _ = try await profiles.save(.init(state: .active, name: "Kit"), at: now, for: player)
            try await board.setCapability(.init([.roadwarden: true], rookVisits: true), at: now, for: player)
            try await database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO random_event(user_id, source_ref, arrived_at, payload_json) VALUES (?, ?, ?, ?)
                    """, arguments: [player.rawValue, "visit-\(player.rawValue)", now.timeIntervalSince1970, json])
            }
        }
        let before = try await board.events(at: now, for: .owner)
        #expect(before.active?.rook == visit && before.rivalBody?.worn.isEmpty == true)
        try await RivalWagerTests.giveRivalKit(in: database)
        let friends = try await profiles.profile(at: now, for: .owner)
        let latest = try await board.events(at: now, for: .owner)
        #expect(latest.active == before.active)
        #expect(latest.rivalBody == friends.season?.rivalBody)
        #expect(latest.rivalBody?.worn[.head] == "leather_hood")
        #expect(try await board.events(at: now, for: other).rivalBody?.worn.isEmpty == true)
        let wire = try APIJSONCoding.encode(latest)
        #expect(try APIJSONCoding.decode(RandomEventsPayload.self, from: wire).rivalBody == latest.rivalBody)
        let legacy = latest.forClient(rookVisits: false)
        #expect(legacy.active == nil && legacy.rivalBody == nil)
        #expect(try APIJSONCoding.decode(RandomEventsPayload.self, from: APIJSONCoding.encode(legacy)).rivalBody == nil)
        _ = try await profiles.save(.init(revision: 1, state: .paused, name: "Kit"), at: now, for: .owner)
        #expect(try await board.events(at: now, for: .owner).rivalBody == nil)
    }

    @Test("Every ordinary visitor gets one ticket, a rival gets two regardless of scene count")
    func tickets() {
        for count in 0...4 {
            let visitors = Array(RandomEventVisitors.all.prefix(count))
            let tickets = RandomEventGenerator.visitorTickets(ordinary: visitors, rookEligible: true, consecutiveRookVisits: 1)
            #expect(tickets.count == count + 2)
            #expect(tickets.filter { $0.id == .rook }.count == 2)
            for visitor in visitors { #expect(tickets.filter { $0.id == visitor.id }.count == 1) }
            let rested = RandomEventGenerator.visitorTickets(ordinary: visitors, rookEligible: true, consecutiveRookVisits: 2)
            #expect(rested == (count == 0 ? tickets : visitors))
            #expect(RandomEventGenerator.visitorTickets(ordinary: visitors, rookEligible: false, consecutiveRookVisits: 0) == visitors)
        }
    }

    private func chosen(_ id: String) -> Bool {
        var stream = RandomEventGenerator.stream(seed: FNV1a64.hash(UserID.owner.rawValue.utf8), sourceRef: id)
        _ = stream.passes(percent: 100)
        return stream.draw(0, 2) > 0
    }

    private func health(_ n: Int, kind: ActivityType, duration: Double, metres: Double, end: Date,
                        in db: IronroadDatabase, for user: UserID = .owner) async throws {
        let uuid = String(format: "00000000-0000-4000-8000-%012d", n)
        let input = HealthActivitySubmission(submissionID: "health-" + uuid, workoutUUID: uuid, sourceRevision: 1,
            activity: kind, startedAt: end.addingTimeInterval(-duration), endedAt: end, activeSeconds: duration,
            distanceMetres: metres, averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        let store = SQLiteHealthActivityStore(database: db, randomEventsEnabled: true, randomEventRules: Self.rules,
            healthVisitorsEnabled: true, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
        _ = try await store.record(input, record: HealthActivities.validate(input, now: end), receivedAt: end, for: user)
    }

    @Test("A walk needs a real, faster walk on this account. Pausing hides it and blocks payment.")
    func measuredRace() async throws {
        let db = try IronroadDatabase.inMemory(), now = Self.now, day = Self.day
        let rival = SQLiteRivalProfileStore(database: db, roadVisits: true), board = events(db)
        _ = try await rival.save(.init(state: .active, name: "Pip"), at: now, for: .owner)
        try await board.setCapability(.init([.roadwarden: true], rookVisits: true), at: now.addingTimeInterval(-day), for: .owner)
        let n = try #require((1...50).first { chosen(String(format: "derived-00000000-0000-4000-8000-%012d", $0)) })
        try await health(n, kind: .walking, duration: 1800, metres: 2000, end: now, in: db)
        let visit = try #require(try await board.events(at: now, for: .owner).active)
        #expect(visit.rook?.name == "Pip" && visit.rook?.race?.metres == 2000)
        #expect(visit.reward.count == 1 && visit.departsAt == now.addingTimeInterval(14 * day))
        #expect(try await rival.profile(at: now, for: .owner).meetingsThisWeek == 1)
        #expect(try await db.writer.read { try RookVisitPool.available(at: now, in: $0, for: .owner) } == nil)
        // Health can return a new UUID for an Ironroad outing. A practice
        // race joined inside the interval cannot also settle this visitor.
        try await db.writer.write { sql in
            try sql.execute(sql: "INSERT INTO rival_meeting(user_id, week_start, workout_id, joined_at) VALUES (?, ?, ?, ?)",
                            arguments: [UserID.owner.rawValue, now.timeIntervalSince1970, UUID().uuidString,
                                        now.timeIntervalSince1970 + 900])
        }
        try await health(56, kind: .walking, duration: 1500, metres: 2000, end: now.addingTimeInterval(1800), in: db)
        #expect(try await board.events(at: now.addingTimeInterval(1800), for: .owner).active == visit)
        try await health(51, kind: .running, duration: 1000, metres: 2000, end: now.addingTimeInterval(day), in: db)
        let other = try UserID("different")
        try await health(52, kind: .walking, duration: 1500, metres: 2000, end: now.addingTimeInterval(day), in: db, for: other)
        #expect(try await board.events(at: now.addingTimeInterval(day), for: .owner).active == visit)
        #expect(try await board.events(at: now.addingTimeInterval(day), for: other).active == nil)
        _ = try await rival.save(.init(revision: 1, state: .paused, name: "Pip"), at: now.addingTimeInterval(day), for: .owner)
        try await health(53, kind: .walking, duration: 1600, metres: 2000, end: now.addingTimeInterval(2 * day), in: db)
        #expect(try await board.events(at: now.addingTimeInterval(2 * day), for: .owner).active == nil)
        _ = try await rival.save(.init(revision: 2, state: .active, name: "Pip"), at: now.addingTimeInterval(2 * day), for: .owner)
        try await health(54, kind: .walking, duration: 1800, metres: 2100, end: now.addingTimeInterval(3 * day), in: db)
        let tied = try #require(try await board.events(at: now.addingTimeInterval(3 * day), for: .owner).active)
        #expect(tied.rook?.attempt?.seconds == 1800 && tied.lampGrade == visit.lampGrade)
        try await health(57, kind: .running, duration: 1000, metres: 2000, end: now.addingTimeInterval(4 * day), in: db)
        try await health(58, kind: .walking, duration: 1800, metres: 2100, end: now.addingTimeInterval(5 * day), in: db)
        let results = try await db.writer.read { sql in
            try String.fetchAll(sql, sql: "SELECT outcome FROM rook_result WHERE user_id = ?", arguments: [UserID.owner.rawValue])
        }
        #expect(results == ["draw", "draw"])
        let next = now.addingTimeInterval(7 * day - 3600)
        let profile = try await rival.profile(at: next, for: .owner)
        #expect(profile.meetingsThisWeek == 0 && profile.effectiveLimit > 0)
        let meeting = RivalMeetingRequest(workoutID: UUID(), revision: profile.settings.revision, weekStart: profile.weekStart)
        await #expect(throws: RivalError.unavailable) { try await rival.meet(meeting, activity: .walking, at: next, for: .owner) }
        let swim = try await rival.meet(meeting, activity: .swimming, at: next, for: .owner)
        #expect(swim.meetingsThisWeek == 1)
        for _ in 0...1 {
            try await health(55, kind: .walking, duration: 1780, metres: 2000, end: now.addingTimeInterval(7 * day), in: db)
        }
        let win = try #require(try await board.events(at: now.addingTimeInterval(7 * day), for: .owner).completed.first)
        #expect(win.id == visit.id && win.reward == visit.reward + [.init(itemID: "rook_plum_knot", quantity: 1)] && win.rook?.won == true)
        let old = try await board.events(at: now.addingTimeInterval(7 * day), for: .owner).forClient(rookVisits: false)
        #expect(old.completed.isEmpty && old.records?.isEmpty == true && old.enabled && old.rookEnabled == nil)
        let off = SQLiteRandomEventStore(database: db)
        #expect(try await off.events(at: now.addingTimeInterval(7 * day), for: .owner).completed.first == win)
        #expect(try await db.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM random_event_reward") } == 2)
    }

    private func lift(_ id: String, at end: Date, loads: [Double], in db: IronroadDatabase, template: String = "bench",
                      enabled: Bool = true, visits: Bool = true) async throws {
        var rules = Self.rules
        rules.rookVisitsEnabled = visits
        let start = end.addingTimeInterval(-900)
        let sets = loads.enumerated().map { i, kg in
            WorkoutSetPayload(index: i, type: "normal", weightKilograms: kg, repetitions: 5, distanceMetres: nil,
                durationSeconds: nil, rpe: nil, attributions: [.init(skill: .chest, xp: 50)], isScored: true, message: nil)
        }
        let xp = Double(sets.count * 50)
        let debit = RecoveryEnergyWorkoutDebit(workoutID: id, startedAt: start, occurredAt: end, title: "Session", cost: 20, formulaVersion: 1)
        let workout = WorkoutDetailPayload(id: id, title: "Session", startedAt: start, endedAt: end,
            attributions: [.init(skill: .chest, xp: xp)], exercises: [
                .init(index: 0, title: "Bench press", templateID: template, sets: sets, primarySkill: .chest, isWeightAndReps: true)
            ], detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit)
        let store = SQLiteWorkoutScoreStore(database: db, bodyMassResolver: { _, _, _ in 80 }, now: { end }, user: .owner,
            liftingVisitorsEnabled: enabled, randomEventRules: rules, pilotDropRoll: { 0.999 })
        _ = try await store.commit(workoutID: id, xpBySkill: [.chest: xp], kind: .earned, occurredAt: end,
            rollingBests: [template: .init(peak: 115, referenceValue: 115, lastObservation: end)],
            workout: workout, recoveryEnergyDebit: debit, equipmentDrops: [], petRolls: [:], sessionDrops: [],
            clueScrollRoll: nil, clueScrollChance: nil, scoringVersion: ScoringVersion.current.id,
            attribution: [0: [.chest: 1]], unitRolls: [])
    }

    @Test("A real score commit fixes three marks. No extra set, attempt or reply can reroll them.")
    func yardAndInn() async throws {
        let db = try IronroadDatabase.inMemory(), now = Self.now, day = Self.day
        let board = events(db)
        _ = try await SQLiteRivalProfileStore(database: db).save(.init(state: .active, name: "Finn"), at: now, for: .owner)
        #expect(try await board.events(at: now, for: .owner).rookEnabled == false)
        #expect(try await db.writer.read { try RookVisitPool.available(at: now, in: $0, for: .owner) } == nil)
        try await board.setCapability(.init([:], rookVisits: true), at: now, for: .owner)
        #expect(try await board.events(at: now, for: .owner).rookEnabled == true)
        let profiles = SQLiteRivalProfileStore(database: db, liftingVisits: Self.rules)
        let sets = Array(repeating: LoggedSet(kind: "normal", weightKilograms: 100, repetitions: 5), count: 3)
        let start = TrainStartPayload(schemaVersion: 1, routineID: "a", title: "A", exercises: [
            .init(templateID: "bench", title: "Bench", notes: nil, supersetID: nil, restSeconds: 180, targets: sets)
        ], figures: .init(player: .init(schemaVersion: 1, scoringVersion: ScoringVersion.current.id, instant: now,
            bodyMassKilograms: 80, energyMultiplier: 1, trainingMultiplier: nil, comebackMultiplier: nil,
            drinkMultiplier: nil, totalsBefore: []), exercises: [
                .init(templateID: "bench", title: "Bench", entryKind: .weighted, needsWeight: true,
                      shares: [.init(skill: "chest", share: 1)],
                      rollingBest: .init(exerciseID: "bench", peak: 115, referenceValue: 115,
                                         lastObservation: now.addingTimeInterval(-day)), lastSets: sets)
            ]), lastXP: nil)
        let ids = (1...80).map { String(format: "00000000-0000-4000-8000-%012d", $0) }
            .map { LoggedWorkouts.workoutID(for: $0) }.filter(chosen)
        try await lift("baseline", at: now.addingTimeInterval(-day), loads: [100,100,100], in: db, enabled: false)
        let initial = try await profiles.profile(at: now, for: .owner)
        #expect(RivalMatch(start, settings: initial.settings) != nil)
        let firstID = try #require(UUID(uuidString: String(ids[0].dropFirst(LoggedWorkouts.idPrefix.count))))
        let automatic = RivalMeetingRequest(workoutID: firstID, revision: initial.settings.revision,
                                             weekStart: initial.weekStart, routineID: start.routineID)
        await #expect(throws: RivalError.unavailable) { try await profiles.meet(automatic, start: start, at: now, for: .owner) }
        #expect(try await profiles.profile(at: now, for: .owner).meetingsThisWeek == 0)
        try await lift(ids[0], at: now, loads: [100,100,100], in: db)
        let event = try #require(try await board.events(at: now, for: .owner).active)
        let yard = try #require(event.rook)
        #expect(yard.scene == .yard && yard.rounds.count == 3 && yard.rematch(name: "Finn") == nil)
        // A compatible server with the feature disabled must read stored
        // visits, honour the slot and leave the original marks recoverable.
        let recovery = SQLiteRandomEventStore(database: db, enabled: true, liftingVisitorsEnabled: true)
        let hidden = try await recovery.events(at: now, for: .owner)
        #expect(hidden.active == nil && hidden.rookEnabled == nil)
        try await lift("recovery", at: now.addingTimeInterval(3000), loads: [140,140,140], in: db, visits: false)
        #expect(try await board.events(at: now.addingTimeInterval(3000), for: .owner).active == event)
        let practice = UUID()
        try await db.writer.write { sql in
            try sql.execute(sql: "INSERT INTO rival_meeting(user_id, week_start, workout_id, joined_at) VALUES (?, ?, ?, ?)",
                            arguments: [UserID.owner.rawValue, now.timeIntervalSince1970, practice.uuidString,
                                        now.timeIntervalSince1970 + 4000])
        }
        try await lift(LoggedWorkouts.workoutID(for: practice.uuidString.lowercased()),
                       at: now.addingTimeInterval(5000), loads: [140,140,140], in: db)
        #expect(try await board.events(at: now.addingTimeInterval(5000), for: .owner).active == event)
        try await lift("other", at: now.addingTimeInterval(day), loads: [150,150,150], in: db, template: "row")
        try await lift("weak", at: now.addingTimeInterval(2 * day), loads: [20,20,20,150], in: db)
        let retry = try #require(try await board.events(at: now.addingTimeInterval(2 * day), for: .owner).active)
        #expect(retry.rook?.scores.count == 3 && retry.rook?.progress == 0 && retry.rook?.rounds == yard.rounds)
        try await lift("pin", at: now.addingTimeInterval(3 * day), loads: [140,140,140], in: db)
        let won = try #require(try await board.events(at: now.addingTimeInterval(3 * day), for: .owner).completed.first)
        #expect(won.rook?.won == true && won.reward == event.reward + [.init(itemID: "rook_plum_knot", quantity: 1)])
        let next = now.addingTimeInterval(7 * day)
        try await lift(ids[1], at: next, loads: [100,100,100], in: db)
        let offer = try #require(try await board.events(at: next, for: .owner).active)
        #expect(offer.rook?.needsReply == true && offer.rook?.rounds == yard.rounds)
        #expect(try await board.events(at: next, for: .owner).forClient(rookVisits: false).active == nil)
        let choice = RookVisitReply(id: offer.id, stretch: true)
        let other = try UserID("another")
        await #expect(throws: RandomEventStoreError.notFound) { try await board.replyToRook(choice, at: next, for: other) }
        try await board.setCapability(.init([:], rookVisits: false), at: next, for: .owner)
        await #expect(throws: RandomEventStoreError.notFound) { try await board.replyToRook(choice, at: next, for: .owner) }
        try await board.setCapability(.init([:], rookVisits: true), at: next, for: .owner)
        let accepted = try await board.replyToRook(choice, at: next, for: .owner)
        #expect(accepted.lampGrade == offer.lampGrade.next && accepted.pitch == .stretch)
        #expect(try await board.replyToRook(choice, at: next, for: .owner) == accepted)
        await #expect(throws: RandomEventStoreError.conflict) {
            try await board.replyToRook(.init(id: offer.id, stretch: false), at: next, for: .owner)
        }
        let following = next.addingTimeInterval(7 * day)
        let free = try await profiles.profile(at: following, for: .owner)
        #expect(free.meetingsThisWeek == 0)
        let request = RivalMeetingRequest(workoutID: UUID(), revision: free.settings.revision,
                                           weekStart: free.weekStart, routineID: start.routineID)
        await #expect(throws: RivalError.unavailable) {
            try await profiles.meet(request, start: start, at: following, for: .owner)
        }
        let expiry = try #require(accepted.departsAt)
        // Turning off the compatible reader's draws must not extend a visit.
        let switchedOff = try await recovery.events(at: expiry, for: .owner)
        #expect(switchedOff.active == nil && switchedOff.departed.isEmpty && switchedOff.completed.count == 1)
        try await lift("late", at: expiry, loads: [140,140,140], in: db)
        let final = try await board.events(at: expiry, for: .owner)
        let oldBoard = final.forClient(rookVisits: false)
        #expect(oldBoard.departed.isEmpty && oldBoard.completed.isEmpty && oldBoard.records?.isEmpty == true)
        #expect(final.departed.first?.lampGrade == accepted.lampGrade && final.completed.count == 1)
        #expect(try await db.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM random_event_reward") } == 2)
    }
}

extension RookVisitTests {
    @Test("No history, deferred profile and paid workouts cannot produce a free challenge")
    func ineligible() async throws {
        let db = try IronroadDatabase.inMemory(), now = Self.now
        let profiles = SQLiteRivalProfileStore(database: db)
        try await events(db).setCapability(.init([:], rookVisits: true), at: now, for: .owner)
        #expect(try await db.writer.read { try RookVisitPool.available(at: now, in: $0, for: .owner) } == nil)
        _ = try await profiles.save(.init(state: .deferred), at: now, for: .owner)
        #expect(try await db.writer.read { try RookVisitPool.available(at: now, in: $0, for: .owner) } == nil)
        _ = try await profiles.save(.init(revision: 1, state: .active, name: "Pip"), at: now, for: .owner)
        try await db.writer.write { db in
            let empty = try RookVisitPool.road(proof: "derived-missing", at: now, since: .distantPast, in: db, for: .owner)
            #expect(empty == nil)
            let id = UUID().uuidString.lowercased()
            let key = LoggedWorkouts.workoutID(for: id)
            try db.execute(sql: """
                INSERT INTO rook_wager(user_id, id, workout_id, state, expires_at, accepted_at, stake)
                VALUES (?, 'wager', ?, 'accepted', ?, ?, 4)
                """, arguments: [UserID.owner.rawValue, key, now.timeIntervalSince1970 + 600, now.timeIntervalSince1970])
            #expect(try !RookVisitPool.availableForVisit(key, in: db, for: .owner))
            #expect(try RookVisitPool.availableForVisit(key, in: db, for: UserID("someone-else")))
        }
        try await lift("no-three-sets", at: now, loads: [100], in: db)
        let first = try #require(try await events(db).events(at: now, for: .owner).active)
        #expect(first.visitorID == .quarryman && first.rook == nil)
    }

    @Test("A tie earns no mark, a rematch must beat the sum, and a stretch rounds up")
    func marks() throws {
        let now = Self.now
        let figures = TrainFiguresPayload(player: .init(schemaVersion: 1, scoringVersion: ScoringVersion.current.id,
            instant: now, bodyMassKilograms: 80, energyMultiplier: 1, trainingMultiplier: nil,
            comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []), exercises: [
                .init(templateID: "press", title: "Press", entryKind: .weighted,
                      shares: [.init(skill: "chest", share: 1)],
                      rollingBest: .init(exerciseID: "press", peak: 115, referenceValue: 115, lastObservation: now))
            ])
        let equal = RookLift(kilograms: 100, reps: 5)
        let scorer = try #require(LiveWorkoutScorer(figures))
        let mark = Int(try scorer.wagerXP([("press", .init(kind: "normal", weightKilograms: 100, repetitions: 5))]).rounded())
        let round = RookVisit.Round(kilograms: 100, reps: 5, roll: 7, sides: 20, xp: mark)
        var yard = RookVisit(name: "Pip", templateID: "press", lift: "Press",
                             rounds: Array(repeating: round, count: 3), usual: mark * 3 + 1, callback: nil)
        yard.record([equal, equal, equal], using: figures)
        #expect(yard.progress == 0 && !yard.won && yard.resultLine == "You 0 · Pip 0")
        let db = try IronroadDatabase.inMemory()
        try db.writer.write { sql in
            try yard.recordResult(workoutID: "tie", at: now, in: sql, for: .owner)
            #expect(try String.fetchOne(sql, sql: "SELECT outcome FROM rook_result") == "draw")
        }
        let invalid = RookLift(kilograms: 0, reps: 0)
        let accepted = yard.record([equal, equal, invalid], using: figures)
        #expect(!accepted)
        var inn = try #require(yard.rematch(name: "Pip"))
        #expect(!inn.quote.contains("clear"))
        var stretch = inn
        stretch.reply(stretch: true, at: now)
        #expect(stretch.target == Int(ceil(Double(mark * 3 + 1) * 1.05)))
        inn.reply(stretch: false, at: now)
        #expect(inn.target == mark * 3 + 1)
        inn.record([equal, equal, equal], using: figures)
        #expect(!inn.won)
        inn.record([equal, equal, .init(kilograms: 110, reps: 5)], using: figures)
        #expect(inn.won)
    }
}

extension RookVisitTests {
    @Test("Five road wins, including duplicate submissions, give three permanent keepsakes to just one player")
    func keepsakes() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = Self.now, day = Self.day, board = events(database)
        let rival = SQLiteRivalProfileStore(database: database, roadVisits: true)
        let friend = try UserID("friend")
        for player in [UserID.owner, friend] {
            _ = try await rival.save(.init(state: .active, name: "Kit"), at: now, for: player)
            try await board.setCapability(.init([.roadwarden: true], rookVisits: true), at: now.addingTimeInterval(-day), for: player)
        }
        for n in 1...5 {
            let date = now.addingTimeInterval(Double(n - 1) * 7 * day)
            let visit = RookVisit(name: "Kit", race: .init(kind: .walking, metres: 2000, seconds: 1800))
            let payload = visit.payload(id: 0, grade: .standard, arrival: date, deadline: date.addingTimeInterval(day))
            try await database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO random_event(user_id, source_ref, arrived_at, payload_json) VALUES (?, ?, ?, ?)
                    """, arguments: [UserID.owner.rawValue, "start-\(n)", date.timeIntervalSince1970,
                                       String(decoding: try APIJSONCoding.encode(payload), as: UTF8.self)])
            }
            let end = date.addingTimeInterval(4000)
            for _ in 0...1 {
                try await health(100 + n, kind: .walking, duration: 1700, metres: 2000, end: end, in: database)
            }
            let profile = try await rival.profile(at: end, for: .owner)
            let collection = try #require(profile.keepsakes)
            #expect(collection.visitorWins == n)
            let boardState = try await board.events(at: end, for: .owner)
            #expect(boardState.plumKnot == .active)
            #expect(boardState.forClient(rookVisits: false).plumKnot == nil)
            #expect(try APIJSONCoding.decode(RandomEventsPayload.self, from: APIJSONCoding.encode(boardState)).plumKnot == .active)
            if n == 1 {
                #expect(collection.owned == [.plumKnot] && collection.scores == nil)
            } else {
                #expect(collection.scores?.count == n)
                #expect(collection.scores?.first?.mode == .walk)
                #expect(collection.scores?.first?.outcome == .won)
                #expect(collection.scores?.first?.targetLine == "Under 30:00")
            }
            if n == 5 { #expect(collection.owned == RookKeepsake.allCases) }
            let bonuses = try await database.writer.read { db in
                try Int.fetchOne(db, sql: """
                    SELECT COUNT(*) FROM xp_award WHERE user_id = ? AND workout_id LIKE 'plum-knot-%' AND kind = 'granted'
                    """, arguments: [UserID.owner.rawValue])
            }
            #expect(bonuses == n - 1)
        }
        let untouched = try await rival.profile(at: now.addingTimeInterval(30 * day), for: friend)
        #expect(untouched.keepsakes == RookCollection(owned: [], visitorWins: 0, scores: nil))
        let log = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let entries = log.groups.flatMap(\.entries).filter { RookKeepsake(rawValue: $0.id) != nil }
        #expect(entries.count == 3 && entries.allSatisfy { $0.timesFound == 1 })
    }
}
