import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// The Floating Llama, the Stoker and the Willow, behind `HEALTH_VISITORS_ENABLED`.
@Suite("Health visitors who ask for minutes")
struct SQLiteHealthVisitorTests {
    /// 2026-08-29 10:40 UTC.
    private static let start = Date(timeIntervalSince1970: 1_788_000_000)
    private static let day = 86_400.0
    private static let certain = RandomEventRules(arrivalChancePercent: 100, cosmeticChancePercent: 100)

    private static func uuid(_ number: Int) -> String { String(format: "00000000-0000-4000-8000-%012d", number) }

    private static func visits(_ database: IronroadDatabase, roadwarden: Bool = true, others: Bool = true) -> SQLiteRandomEventStore {
        SQLiteRandomEventStore(database: database, enabled: roadwarden, healthVisitorsEnabled: others)
    }

    /// Records a sitting, a class or an outing as the phone sends it, a minute
    /// after it ended, and gives the claim the phone would make with it.
    @discardableResult
    private static func send(
        _ number: Int, _ activity: ActivityType?, seconds: Double, endedAt end: Date, showsTheSitting: Bool = true,
        isOn: Bool = true, for user: UserID = .owner, to database: IronroadDatabase
    ) async throws -> RandomEventCompletionRequest {
        let began = end.addingTimeInterval(-seconds), received = end.addingTimeInterval(60)
        if let activity {
            let heartRate: Double? = activity == .yoga ? nil : 1_500
            let submission = HealthActivitySubmission(
                submissionID: "health-\(uuid(number))", workoutUUID: uuid(number), sourceRevision: 1, activity: activity,
                startedAt: began, endedAt: end, activeSeconds: seconds, distanceMetres: nil, averageWatts: nil,
                method: heartRate == nil ? .flexibilityMinutes : .heartRateFallback, heartRateBaseXP: heartRate, formulaVersion: 6)
            let store = SQLiteHealthActivityStore(
                database: database, randomEventsEnabled: isOn, randomEventRules: certain, healthVisitorsEnabled: isOn,
                dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
            guard case .recorded = try await store.record(
                submission, record: HealthActivities.validate(submission, now: received), receivedAt: received, for: user)
            else { throw NotRecorded() }
        } else {
            let source = try #require(DerivedAwardSources.source(id: "healthkit.mindful-minutes"))
            let version = ScoringVersion.current
            let xp = try PrayerCredit.awardXP(sessionMinutes: seconds / 60, dayMinutesBefore: 0, constants: version.cardio)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0)!
            let request = showsTheSitting
                ? DerivedAwardRequest(
                    awardID: "derived-\(uuid(number))", source: source.id, skill: .prayer, xp: xp, occurredAt: end,
                    formulaVersion: version.id, startedAt: began, creditedMinutes: seconds / 60,
                    localDay: PrayerCredit.dayKey(for: end, calendar: calendar))
                : DerivedAwardRequest(
                    awardID: "derived-\(uuid(number))", source: source.id, skill: .prayer, xp: xp, occurredAt: end,
                    formulaVersion: version.id)
            let store = SQLiteDerivedAwardStore(
                database: database, randomEventsEnabled: isOn, randomEventRules: certain, healthVisitorsEnabled: isOn,
                dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
            guard case .recorded = try await store.record(request, source: source, receivedAt: received, for: user)
            else { throw NotRecorded() }
        }
        return RandomEventCompletionRequest(awardID: "derived-\(uuid(number))", startedAt: began, endedAt: end)
    }
    private struct NotRecorded: Error {}

    /// What each visitor counts. Nil is a mindful sitting.
    private static func activity(for visitorID: RandomEventVisitorID) -> ActivityType? {
        switch visitorID {
        case .stoker: .intervals
        case .willow: .yoga
        default: nil
        }
    }

    /// The visitor, brought by ten minutes of their own skill at `start`.
    private static func arrival(of visitorID: RandomEventVisitorID, in database: IronroadDatabase) async throws -> RandomEventPayload {
        let store = visits(database)
        try await store.setCapability(.init([visitorID: true]), at: start.addingTimeInterval(-day), for: .owner)
        try await send(1, activity(for: visitorID), seconds: 600, endedAt: start, to: database)
        let event = try #require(try await store.events(at: start.addingTimeInterval(60), for: .owner).active)
        #expect(event.visitorID == visitorID)
        return event
    }

    // MARK: The Roadwarden

    /// The live visitor. One player for each proof, so that no visit is ever
    /// held back by the one before.
    @Test("With only the Roadwarden to send, the new switch changes no visit")
    func theRoadwardenAloneComesAsBefore() throws {
        func arrivals(isOn: Bool) throws -> [String] {
            let database = try IronroadDatabase.inMemory()
            return try database.writer.write { db in
                for number in 0..<3_000 {
                    let user = try UserID("player-\(number)")
                    let proofID = "derived-\(Self.uuid(number))"
                    try db.execute(sql: "INSERT INTO random_event_capability(user_id, enabled, enabled_at) VALUES (?, 1, 0)",
                                   arguments: [user.rawValue])
                    guard isOn else {
                        try issueRoadwardenAfterHealthSession(
                            proofID: proofID, enduranceBaseXP: 1_000, occurredAt: Self.start, receivedAt: Self.start,
                            rules: .default, in: db, for: user)
                        continue
                    }
                    try issueHealthVisitorAfterHealthSession(
                        proofID: proofID, skills: [.endurance, .conditioning], occurredAt: Self.start, receivedAt: Self.start,
                        rules: HealthSessionRewardRules(clueScrollRules: .default, randomEventsEnabled: true,
                                                        randomEventRules: .default, healthVisitorsEnabled: true),
                        in: db, for: user)
                }
                return try String.fetchAll(db, sql: """
                    SELECT user_id || ' ' || source_ref || ' ' || arrived_at || ' ' || payload_json FROM random_event ORDER BY id
                    """)
            }
        }
        let before = try arrivals(isOn: false)
        #expect(before.count > 100)
        #expect(try arrivals(isOn: true) == before)
    }

    @Test("Answering for one visitor never moves another's date, and a server with them off refuses the answer")
    func eachAnswerStandsAlone() async throws {
        let database = try IronroadDatabase.inMemory(), store = Self.visits(database)
        func dates() async throws -> [String: Double] {
            try await database.writer.read { db in
                let rows = try Row.fetchAll(db, sql: """
                    SELECT 'roadwarden' AS visitor, enabled_at FROM random_event_capability
                    UNION ALL SELECT visitor_id, enabled_at FROM random_event_visitor_capability
                    """)
                return rows.reduce(into: [:]) { $0[$1["visitor"] as String] = $1["enabled_at"] as Double }
            }
        }
        let (first, second, third) = (Self.start, Self.start.addingTimeInterval(10), Self.start.addingTimeInterval(20))
        try await store.setCapability(.init(roadwardenHealth: true), at: first, for: .owner)
        try await store.setCapability(.init([.stoker: true, .willow: true]), at: second, for: .owner)
        try await store.setCapability(.init([.stoker: true, .willow: false]), at: third, for: .owner)
        #expect(try await dates() == ["roadwarden": first.timeIntervalSince1970, "stoker": second.timeIntervalSince1970,
                                      "willow": third.timeIntervalSince1970])
        let shown = try await store.events(at: third, for: .owner)
        #expect(shown.enabled && shown.healthVisitors == ["floating_llama": false, "stoker": true, "willow": false])
        #expect(try await store.events(at: third, for: UserID("friend")).healthVisitors?.values.contains(true) == false)

        let off = Self.visits(database, others: false)
        await #expect(throws: RandomEventStoreError.unavailable) {
            try await off.setCapability(.init([.stoker: false]), at: third, for: .owner)
        }
        #expect(try await off.events(at: third, for: .owner).healthVisitors == nil)
        try await off.setCapability(.init(roadwardenHealth: false), at: third, for: .owner)
        #expect(try await off.events(at: third, for: .owner).enabled == false)
    }

    // MARK: Arriving

    @Test("Nobody comes for a session from before the phone's answer, or with the switch off",
          arguments: RandomEventVisitors.healthMinutes)
    func arrivalNeedsBothSwitches(visitorID: RandomEventVisitorID) async throws {
        let database = try IronroadDatabase.inMemory(), store = Self.visits(database)
        let activity = Self.activity(for: visitorID)
        func isHere(_ days: Double) async throws -> Bool {
            try await store.events(at: Self.start.addingTimeInterval(days * Self.day + 60), for: .owner).active != nil
        }
        try await Self.send(1, activity, seconds: 600, endedAt: Self.start, to: database)
        #expect(try await !isHere(0))
        try await store.setCapability(.init([visitorID: true]), at: Self.start.addingTimeInterval(1), for: .owner)
        try await Self.send(2, activity, seconds: 600, endedAt: Self.start.addingTimeInterval(Self.day), isOn: false, to: database)
        #expect(try await !isHere(1))
        // Somebody else's session is not this player's.
        try await Self.send(3, activity, seconds: 600, endedAt: Self.start.addingTimeInterval(2 * Self.day),
                            for: UserID("friend"), to: database)
        #expect(try await !isHere(2))
        try await Self.send(4, activity, seconds: 600, endedAt: Self.start.addingTimeInterval(3 * Self.day), to: database)
        #expect(try await isHere(3))
    }

    @Test("A visitor may come on another's session while their own skill was trained inside the window")
    func theHistoryWindow() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.visits(database).setCapability(.init([.roadwarden: true, .willow: true]),
                                                      at: Self.start.addingTimeInterval(-Self.day), for: .owner)
        try await Self.send(1, .yoga, seconds: 1_800, endedAt: Self.start, isOn: false, to: database)
        /// Who comes, over many runs that day.
        func visitors(after days: Double) async throws -> Set<String> {
            let ran = Self.start.addingTimeInterval(days * Self.day)
            return try await database.writer.write { db in
                var seen: Set<String> = []
                for number in 0..<80 {
                    try db.inSavepoint {
                        try issueHealthVisitorAfterHealthSession(
                            proofID: "derived-\(Self.uuid(1_000 + number))", skills: [.endurance], occurredAt: ran, receivedAt: ran,
                            rules: HealthSessionRewardRules(clueScrollRules: .default, randomEventsEnabled: true,
                                                            randomEventRules: Self.certain, healthVisitorsEnabled: true),
                            in: db, for: .owner)
                        seen.formUnion(try String.fetchAll(db, sql: "SELECT json_extract(payload_json, '$.visitorID') FROM random_event"))
                        return .rollback
                    }
                }
                return seen
            }
        }
        #expect(try await visitors(after: 89) == ["roadwarden", "willow"])
        #expect(try await visitors(after: 91) == ["roadwarden"])
    }

    @Test("Trouble with the visitors never costs the session its XP")
    func theSessionIsPaidWhateverHappens() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { try $0.execute(sql: "DROP TABLE random_event_visitor_capability") }
        try await Self.send(1, nil, seconds: 600, endedAt: Self.start, to: database)
        let prayer = try await SQLiteSkillXPStore(database: database).totals(for: .owner).first { $0.skill == .prayer }
        #expect(try #require(prayer).total > 0)
    }

    // MARK: Being answered

    @Test("One long enough sitting answers a visitor, once", arguments: RandomEventVisitors.healthMinutes)
    func oneSittingAnswers(visitorID: RandomEventVisitorID) async throws {
        let database = try IronroadDatabase.inMemory(), store = Self.visits(database)
        let event = try await Self.arrival(of: visitorID, in: database)
        let activity = Self.activity(for: visitorID), target = Double(event.params.target) * 60
        func ended(_ days: Double) -> Date { Self.start.addingTimeInterval(days * Self.day) }

        // Two that are each a second short are more than enough together, and still not one.
        for number in 2...3 {
            let short = try await Self.send(number, activity, seconds: target - 1, endedAt: ended(Double(number) / 2), to: database)
            await #expect(throws: RandomEventStoreError.invalidEvidence) {
                try await store.complete(eventID: event.id, request: short, at: ended(1.6), for: .owner)
            }
        }
        // Health keeps thousandths, so a timer set for the whole minutes may read a hair under.
        let claim = try await Self.send(4, activity, seconds: target - 0.4, endedAt: ended(2), to: database)
        await #expect(throws: RandomEventStoreError.notFound) {
            try await store.complete(eventID: event.id, request: claim, at: ended(2.1), for: UserID("friend"))
        }
        let receipt = try await store.complete(eventID: event.id, request: claim, at: ended(2.1), for: .owner)
        #expect(receipt == RandomEventCompletionReceipt(eventID: event.id, duplicate: false, rewardWorkoutID: claim.awardID))
        #expect(try await store.complete(eventID: event.id, request: claim, at: ended(2.2), for: .owner).duplicate)
        let given = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT SUM(quantity) FROM bag_item WHERE user_id = ?", arguments: [UserID.owner.rawValue])
        }
        #expect(given == 2)

        // The same sitting never answers a second visit.
        let another = try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO random_event(user_id, source_ref, arrived_at, payload_json)
                SELECT user_id, 'another', arrived_at, payload_json FROM random_event WHERE id = ?
                """, arguments: [event.id])
            return db.lastInsertedRowID
        }
        await #expect(throws: RandomEventStoreError.invalidEvidence) {
            try await store.complete(eventID: another, request: claim, at: ended(2.2), for: .owner)
        }
    }

    @Test("Another kind of session, one begun too early, or one since removed answers nobody",
          arguments: RandomEventVisitors.healthMinutes)
    func whatAnswersNobody(visitorID: RandomEventVisitorID) async throws {
        let database = try IronroadDatabase.inMemory(), store = Self.visits(database)
        let event = try await Self.arrival(of: visitorID, in: database)
        let activity = Self.activity(for: visitorID), enough = Double(event.params.target) * 60 + 60
        let later = Self.start.addingTimeInterval(Self.day), asked = later.addingTimeInterval(3_600)
        func isRefused(_ claim: RandomEventCompletionRequest) async {
            await #expect(throws: RandomEventStoreError.invalidEvidence) {
                try await store.complete(eventID: event.id, request: claim, at: asked, for: .owner)
            }
        }
        await isRefused(try await Self.send(2, visitorID == .willow ? .intervals : .yoga, seconds: enough, endedAt: later, to: database))
        // An app from before sittings were sent says only what the day's minutes were worth.
        if visitorID == .floatingLlama {
            await isRefused(try await Self.send(3, nil, seconds: enough, endedAt: later, showsTheSitting: false, to: database))
        }
        let early = try await Self.send(4, activity, seconds: enough, endedAt: event.arrivedAt.addingTimeInterval(enough - 1), to: database)
        await isRefused(RandomEventCompletionRequest(awardID: early.awardID, startedAt: event.arrivedAt, endedAt: early.endedAt))

        let removed = try await Self.send(5, activity, seconds: enough, endedAt: later.addingTimeInterval(3_000), to: database)
        let id = activity == nil ? removed.awardID : "activity-health-\(Self.uuid(5))"
        #expect(try await SQLiteWorkoutHistoryStore(database: database, now: { asked }).removeWorkout(id: id, for: .owner))
        await isRefused(removed)
    }

    @Test("Switched off or no longer judged, a visitor is neither shown, answered nor said goodbye to", arguments: [true, false])
    func switchedOffMidVisit(byTheServer: Bool) async throws {
        let database = try IronroadDatabase.inMemory(), on = Self.visits(database)
        let event = try await Self.arrival(of: .stoker, in: database)
        let ended = Self.start.addingTimeInterval(Self.day), departed = try #require(event.departsAt).addingTimeInterval(60)
        let claim = try await Self.send(2, .intervals, seconds: Double(event.params.target) * 60, endedAt: ended, to: database)
        #expect(try await on.events(at: departed, for: .owner).departed.map(\.id) == [event.id])
        if !byTheServer { try await on.setCapability(.init([.stoker: false]), at: ended, for: .owner) }
        let off = Self.visits(database, others: !byTheServer)
        #expect(try await off.events(at: ended, for: .owner).active == nil)
        #expect(try await off.events(at: departed, for: .owner).departed.isEmpty)
        await #expect(throws: RandomEventStoreError.unavailable) {
            try await off.complete(eventID: event.id, request: claim, at: ended, for: .owner)
        }
        // On again, the sitting done inside the visit still counts.
        try await on.setCapability(.init([.stoker: true]), at: ended, for: .owner)
        #expect(try await on.complete(eventID: event.id, request: claim, at: departed, for: .owner).duplicate == false)
    }
}
