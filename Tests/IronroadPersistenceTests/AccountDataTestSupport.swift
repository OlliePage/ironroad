import Foundation
import GRDB
import HevyKit
import IronroadServer
import Testing

@testable import IronroadCore
@testable import IronroadPersistence

/// A database holding two accounts, `owner` and `friend`, for the export and
/// erase tests. `played` is what the game itself writes, made through the
/// public stores. `fillEmptyTables` then gives each account a made-up row in
/// any account table that left empty, so every table is covered, one that a
/// later migration adds included, without anyone touching these tests.
enum AccountDataFixture {
    static let friend = try! UserID("friend")
    static let users: [UserID] = [.owner, friend]
    /// 08:00 UTC on 15 January 2027.
    static let at = Date(timeIntervalSince1970: 1_800_000_000)
    static func day(_ offset: Double) -> Date { at.addingTimeInterval(offset * 86_400) }

    /// The `n`th id made up for a player. No two players share one.
    static func uuid(_ n: Int, of user: UserID) -> String {
        HealthSessionTestSupport.uuid((users.firstIndex(of: user)! + 1) * 1_000 + n).uuidString.lowercased()
    }

    static func token(_ user: UserID) -> Data { Data("push-token-of-\(user)".utf8) }
    static func hevyKeyFingerprint(_ user: UserID) -> String { "hevy-key-fingerprint-of-\(user)" }

    /// The account tables `played` leaves empty (as of v79), so these tests
    /// only ever see made-up rows in them. The first two are written by one-off
    /// operator repairs of old mistakes, `shop_transaction` holds trades in
    /// coins, and the shop is shut until the world opens.
    static let notPlayed: Set<String> = ["activity_correction_operation", "recovery_energy_debit_revision", "shop_transaction",
                                         "kinetics_ledger"]

    // MARK: Files

    /// Playing two accounts takes seconds, so it is done once and copied.
    private static let played = Task { () async throws -> (file: Data, unfilled: Data, emptyTables: Set<String>) in
        try await inFolder { folder in
            let path = folder.appendingPathComponent("played.sqlite").path
            let database = try IronroadDatabase(path: path)
            try await SQLiteBonusWeekendStore(database: database).configure(enabled: true, at: day(-90), seed: 42)
            for user in users { try await play(user, in: database) }
            let empty = try await database.writer.read { db in
                try Set(AccountTableManifest.accountTables.filter { table in
                    try users.contains { try rowCount(table, for: $0, in: db) == 0 }
                })
            }
            try await database.writer.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
            let unfilled = try Data(contentsOf: URL(fileURLWithPath: path))
            try fillEmptyTables(database)
            try befriend(in: database)
            try await database.writer.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
            try database.writer.close()
            return (try Data(contentsOf: URL(fileURLWithPath: path)), unfilled, empty)
        }
    }

    static func tablesLeftEmptyByPlaying() async throws -> Set<String> { try await played.value.emptyTables }

    /// A fresh copy of the two accounts, as a file nothing has open. Without the
    /// made-up rows it holds only what a server can read back.
    static func copy(in folder: URL, filled: Bool = true) async throws -> String {
        let path = folder.appendingPathComponent("server.sqlite").path
        let played = try await played.value
        try (filled ? played.file : played.unfilled).write(to: URL(fileURLWithPath: path))
        return path
    }

    /// Runs `body` with an empty folder that is deleted afterwards.
    static func inFolder<T>(_ body: (URL) async throws -> T) async throws -> T {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("account-data-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try await body(folder)
    }

    // MARK: Played through the stores

    static let standardBench = HevyExerciseTemplate(id: "bench", title: "Bench Press", type: "weight_reps",
        primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
    static let standardRow = HevyExerciseTemplate(id: "row", title: "Bent Row", type: "weight_reps",
        primaryMuscleGroup: .upperBack, secondaryMuscleGroups: [.biceps], isCustom: false)
    static let rowingMachine = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
        primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
    /// Four names someone typed: one each account uses alone, one both use,
    /// one no stored workout uses. The last is missing Hevy's custom mark.
    static let customs = ["owner", "friend", "both", "nobody"].map {
        HevyExerciseTemplate(id: "custom-\($0)", title: "Typed by \($0)", type: "weight_reps",
                             primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: true)
    }
    static let unmarked = HevyExerciseTemplate(id: "unmarked-friend", title: "Unmarked by friend", type: "weight_reps",
                                               primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: nil)
    static let templates = [standardBench, standardRow, rowingMachine, unmarked] + customs

    /// Every visitor arrives, so the fixture does not depend on a roll.
    private static let certain = RandomEventRules(arrivalChancePercent: 100, cosmeticChancePercent: 100)

    private static func play(_ user: UserID, in database: IronroadDatabase) async throws {
        let set = SQLiteStoreSet(
            database: database, user: user, energyXPDeadlinePolicy: .default, now: { day(0) },
            deliveryCreationEnabled: true, decayDigestEnabled: true, randomEventsEnabled: true, randomEventRules: certain,
            liftingVisitorsEnabled: true, projectionBodyMassResolver: { _, _, _ in 80 }, diariesEnabled: true,
            diaryPushEnabled: true, refreshExerciseTemplates: { templates })
        func uuid(_ n: Int) -> String { Self.uuid(n, of: user) }

        for platform in PushPlatform.allCases {
            _ = try await set.devicePushRegistrations.register(
                installationID: uuid(platform == .ios ? 1 : 2), platform: platform, environment: .sandbox,
                token: PushToken(bytes: token(user)), expectedRevision: nil, appVersion: "0.1.0", at: day(-80), for: user)
        }
        try await set.randomEvents.setCapability(.init(roadwardenHealth: true), at: day(-80), for: user)

        // Two Health awards, which also give a new account its notification
        // settings: the first brings the Roadwarden, the second satisfies him.
        let endurance = HealthSessionTestSupport.endurance
        let derived = SQLiteDerivedAwardStore(database: database, bodyMassResolver: { _, _, _ in 80 }, randomEventsEnabled: true,
            randomEventRules: certain, deliveryCreationEnabled: true, dropRoll: { 0 }, gearRoll: { _ in 0 }, pilotDropRoll: { 0 })
        for (n, hour) in [(5, 0.0), (6, 4.0)] {
            let when = day(-79).addingTimeInterval(hour * 3_600)
            _ = try await derived.record(DerivedAwardRequest(awardID: "derived-\(uuid(n))", source: endurance.id, skill: .endurance,
                xp: 1_000, occurredAt: when, formulaVersion: 1), source: endurance, receivedAt: when, for: user)
        }
        let visitor = try #require(try await set.randomEvents.events(at: day(-79), for: user).active)
        _ = try await set.randomEvents.complete(eventID: visitor.id, request: RandomEventCompletionRequest(
            awardID: "derived-\(uuid(6))", startedAt: day(-79).addingTimeInterval(3 * 3_600),
            endedAt: day(-79).addingTimeInterval(4 * 3_600)), at: day(-78), for: user)

        try await recordRun(uuid(3), startedAt: day(-70), for: user, in: database)

        // Hevy workouts: a heavy old one, so later ones meet decay and
        // catch-up, and one while level-up notices are switched off, which
        // sends the plain summary instead.
        func levelUpNotices(_ on: Bool) async throws {
            let revision = try await set.notificationPreferences.current(for: user).revision
            _ = try await set.notificationPreferences.replace(NotificationPreferenceSet(
                workoutSummaries: true, levelUps: on, lootReady: true, zeroXPDiagnostics: true, decayWarnings: true,
                bonusEvents: true), expectedRevision: revision, at: day(-1), for: user)
        }
        for (name, offset, sets) in [("old", -60.0, 20), ("custom", -10.0, 3), ("latest", -1.0, 3), ("quiet", -0.9, 1)] {
            try await levelUpNotices(name != "quiet")
            try await score("\(name)-\(user)", at: day(offset), sets: sets, for: user, in: database, templates: set.exerciseTemplates)
        }
        try await levelUpNotices(true)
        let ledger = set.ingestLedger
        _ = try await ledger.claim(workoutID: "latest-\(user)", staleAfter: 60)
        try await ledger.markCompleted(workoutID: "latest-\(user)")

        // Energy: a reading, then the phone's answer for the last workout.
        let reading = RecoveryEnergySnapshotUploadPayload(
            snapshotID: uuid(4), storeInstanceID: "phone-of-\(user)", ledgerRevision: 1, balance: 40, asOf: day(-2),
            workoutCursor: 0, passiveAnchor: day(-3))
        _ = try await set.energySnapshots.store(reading, body: APIJSONCoding.encode(reading), receivedAt: day(-2), for: user)
        for challenge in try await set.workoutEnergyXP.pendingChallenges(limit: 50, for: user).challenges {
            _ = try await set.workoutEnergyXP.apply(RecoveryEnergyXPAttestationPayload(
                formulaVersion: challenge.formulaVersion, evidenceVersion: challenge.evidenceVersion,
                workoutID: challenge.workoutID, challenge: challenge.challenge, preWorkoutBalance: 7,
                energyRulesVersion: challenge.energyRulesVersion, storeInstanceID: "phone-of-\(user)", ledgerRevision: 2,
                workoutCursor: challenge.requiredDebitCursor, computedAt: day(0), evidenceStatus: .complete), for: user)
        }

        // Items: granted, spent, mixed and worn.
        let grants = SQLiteOperatorItemGrantStore(database: database)
        for item in ["lamp_lesser", "creatine_salts", "whey_shake"] as [ItemID] {
            _ = try grants.grant(item: item, quantity: 5, operationID: "fixture", at: day(0), for: user)
        }
        _ = try await set.lamps.spend(LampSpendRequest(requestID: "lamp-\(uuid(7))", itemID: "lamp_lesser", skill: .chest,
                                                       quantity: 1), at: day(0), for: user)
        _ = try await set.mixing.mix(ItemMixRequest(requestID: uuid(8), firstItemID: "creatine_salts",
                                                    secondItemID: "whey_shake"), at: day(0), for: user)
        if let find = try await set.equipmentDiscoveries.list(workoutID: nil, unseenOnly: true, limit: 10, for: user).items.first {
            _ = try await set.equipmentDiscoveries.act(id: find.id, request: EquipmentDiscoveryActionRequest(
                operationID: uuid(9), choice: .keep, expectedSlotItemID: nil,
                expectedEquipmentStateToken: find.equipmentStateToken), levelsBySkill: [:], at: day(0), for: user)
        }

        // The road: the merchant, then the orchard.
        for (ordinal, leg) in [(Int64(1), 3), (2, 4)] {
            _ = try await set.journey.spend(regionID: "lowlands", toLeg: leg, ordinal: ordinal, at: day(0), for: user)
        }

        // A fight won, for something to lose, and one lost.
        let held = try await set.fights.bag(for: user).stacks.reduce(0) { $0 + $1.quantity }
        try await SQLiteFightStoreTests.farmPurse(set.fights, above: held, openedAt: day(0), submittedAt: day(0), for: user)
        if case .opened(let lost) = try await set.fights.open(
            speciesID: "reeve", levelsBySkill: SQLiteFightStoreTests.uniform(1), seed: 8, at: day(0), for: user) {
            let play = try SQLiteFightStoreTests.play(lost)
            _ = try await set.fights.submit(fightID: lost.fightID, plays: play.plays, fingerprint: try play.log.fingerprint(),
                                            at: day(0), for: user)
        }

        // Records an account keeps about itself.
        _ = try await set.bodyMass.record(BodyMassReadingRequest(readingID: "mass-\(uuid(10))", kilograms: 81.4, measuredAt: day(-1),
                                                                 source: .manual), receivedAt: day(0), for: user)
        try await playDiaries(user, in: database, outingID: uuid(11))
        _ = try await set.decayPause.start(at: day(-30), for: user)
        _ = try await set.decayPause.end(at: day(-29), for: user)
        _ = try await set.skillDecay.evaluate(at: day(0), for: user)
        for offset in 1...30 {
            if case .issued = try await set.decayDigest.evaluate(at: day(Double(offset)), for: user) { break }
        }

        // What Hevy import and planning leave behind.
        let old = try HistoricalWorkout(workoutID: "history-\(user)", endedAt: day(-200), exercises: [
            HistoricalExercise(index: 0, title: "Typed by \(user)", templateID: "custom-\(user)",
                               sets: [HistoricalSet(index: 0, setType: "normal", weightKilograms: 60, repetitions: 8)])
        ])
        _ = try await set.liftHistoryImport.acceptPage([old], page: 1, pageCount: 1, cutoff: day(-100), at: day(0), for: user)
        _ = try await set.workoutImport.connect(at: day(-5), for: user)
        _ = try await set.workoutImport.acceptPage([DiscoveredWorkout(workoutID: "latest-\(user)", endedAt: day(-1))], page: 1,
            pageCount: 1, advancing: true, observedAt: day(0), for: user)
        try await set.reconciliation.record([WorkoutRevision(workoutID: "custom-\(user)", kind: .deleted, hevyUpdatedAt: day(-1),
                                                             scoredAt: day(-10))], observedAt: day(0), for: user)
        try await set.reconciliation.advanceCursor(to: day(0), lastPassAt: day(0), for: user)
        let routine = HevyRoutine(id: "routine-\(user)", title: "Plan of \(user)", folderID: nil, updatedAt: nil, exercises: [])
        let forecasts = SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 })
        try await forecasts.storeLibrary(XPForecastCachedLibrary(connection: hevyKeyFingerprint(user), fetchedAt: day(0),
                                                                 routines: [routine], folders: []), for: user)
        try await forecasts.insertPlan(XPForecastPlanRecord(id: uuid(12), routineID: "routine-\(user)", folderTitle: nil,
            snapshot: routine, plannedAt: day(1), timeZone: "Europe/London", overrides: [], createdAt: day(0),
            updatedAt: day(0)), for: user)
        _ = try await SQLiteXPForecastNudgeStore(database: database, pushEnabled: true).record(
            XPForecastNudge(kind: .trainingDay, sendAt: day(0), day: "2027-01-16", planID: uuid(12), title: "Plan of \(user)",
                            body: "Tomorrow.", leadSkill: nil, levelUps: []), at: day(0), expiresAt: day(1), for: user)

        // Notices read, a bonus weekend begun, and the account scored again.
        for item in try await set.workoutOutcomes.unseen(limit: 3, for: user).items {
            _ = try await set.workoutOutcomes.markSeen(eventID: item.id, at: day(0), for: user)
        }
        let weekend = try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE starts_at > ?",
                                arguments: [at.timeIntervalSince1970])
        }
        try await set.bonusWeekends.recordStart(at: Date(timeIntervalSince1970: try #require(weekend) + 60), for: user)
        _ = try await set.workoutScores.markDeleted(workoutID: "custom-\(user)", causeKey: "fixture:\(user)", at: day(0))
        _ = try await set.projection.rescore(toScoringVersion: ScoringVersion.current.id, operationID: "fixture", now: day(0), for: user)
        _ = try await set.projection.reattributeLifting(operationID: "fixture", now: day(0), dryRun: false, for: user)
    }

    /// Records one half-hour run from Health, with every roll won.
    static func recordRun(_ uuid: String, startedAt: Date, for user: UserID, in database: IronroadDatabase) async throws {
        let run = HealthActivitySubmission(
            submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: .running,
            startedAt: startedAt, endedAt: startedAt.addingTimeInterval(1_800), activeSeconds: 1_800, distanceMetres: 5_000,
            averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        let received = startedAt.addingTimeInterval(86_400)
        _ = try await SQLiteHealthActivityStore(database: database, bodyMassResolver: { _, _, _ in 80 },
            randomEventsEnabled: true, randomEventRules: certain, deliveryCreationEnabled: true, dropRoll: { 0 }, pilotDropRoll: { 0 })
            .record(run, record: HealthActivities.validate(run, now: received), receivedAt: received, for: user)
    }

    /// Scores one workout as ingest does, with every roll won.
    static func score(_ id: String, at end: Date, sets: Int, for user: UserID, in database: IronroadDatabase,
                      templates: any ExerciseTemplateProviding) async throws {
        let format = ISO8601DateFormatter()
        let lifted = (0..<sets).map { _ in HevySet(type: .normal, weightKg: 100, reps: 10) }
        var exercises = [("bench", "Bench Press"), ("row", "Bent Row")].map { id, title in
            HevyExercise(title: title, exerciseTemplateID: id, sets: lifted)
        }
        exercises.append(HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                                      sets: [HevySet(type: .normal, distanceMeters: 1_000, durationSeconds: 300)]))
        for id in ["custom-\(user)", "custom-both"] + (user == .owner ? [] : ["unmarked-friend"]) {
            exercises.append(HevyExercise(title: "Typed: \(id)", exerciseTemplateID: id, sets: [lifted[0]]))
        }
        let workout = HevyWorkout(id: id, title: "Workout \(id)", startTime: format.string(from: end.addingTimeInterval(-3_600)),
                                  endTime: format.string(from: end), exercises: exercises)
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: templates,
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                workoutXPFinalizationPolicy: .energyEvidence, now: { end }, user: user, deliveryCreationEnabled: true,
                liftingVisitorsEnabled: true, randomEventsEnabled: true, randomEventRules: certain, pilotDropRoll: { 0 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), dropRoll: { 0 }, gearRoll: { _ in 0 }
        ).process(workoutID: id)
    }

    /// A one-task diary, so a tier can be finished, claimed and struck off.
    private static func playDiaries(_ user: UserID, in database: IronroadDatabase, outingID: String) async throws {
        let catalogue = try DiaryCatalogue(document: ContentDocument(
            diaries: [DiaryRow(id: "short", position: 1, name: "Short", motto: "One task.", icon: "barbell")],
            movements: [MovementRow(id: "bench", types: "weight_reps", allOf: "bench")],
            tasks: [
                DiaryTaskRow(id: "short.easy.bench", diaryID: "short", tier: "easy", position: 1,
                             text: "Log a working set of the bench press.", checkKind: "log_lift", movement: "bench"),
                DiaryTaskRow(id: "short.medium.walk", diaryID: "short", tier: "medium", position: 1,
                             text: "Cover 1 km in one walk.", checkKind: "activity_distance", activities: "walking", metres: 1_000)
            ],
            rewards: [DiaryRewardRow(diaryID: "short", tier: "easy", itemID: "lamp_lesser"),
                      DiaryRewardRow(diaryID: "short", tier: "medium", itemID: "lamp_lesser")]))
        let store = SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database),
            source: DiaryCatalogueSource(version: 1, catalogue: catalogue), enabled: true, pushEnabled: true,
            deliveryCreationEnabled: true)
        _ = try await store.diaries(at: day(0), for: user)
        _ = try await store.claimReward(diary: "short", tier: .easy, at: day(0), for: user)
        _ = try await store.recordOutings(DiaryOutingSubmission(outings: [
            DiaryOutingPayload(id: outingID, kind: .walking, startedAt: day(-1), endedAt: day(-1).addingTimeInterval(1_200),
                               durationSeconds: 1_200, distanceMetres: 1_500, ascentMetres: nil)
        ]), at: day(0), for: user)
        _ = try await store.strike(taskID: "short.medium.walk", at: day(0), for: user)
    }

    // MARK: Every account table

    /// Parents go first and children copy their key columns, so foreign keys
    /// hold. Checks and triggers are off while it writes, because the values
    /// mean nothing.
    static func fillEmptyTables(_ database: IronroadDatabase, for players: [UserID] = users) throws {
        try database.writer.write { db in
            try db.execute(sql: "PRAGMA ignore_check_constraints = ON")
            let triggers = try Row.fetchAll(db, sql: "SELECT name, sql FROM sqlite_master WHERE type = 'trigger'")
            for trigger in triggers { try db.execute(sql: "DROP TRIGGER \((trigger["name"] as String).quotedDatabaseIdentifier)") }
            let accountTables = Set(AccountTableManifest.accountTables)
            for table in try AccountTableManifest.deletionOrder(in: db).reversed() {
                let rowID = try db.primaryKey(table).rowIDColumn
                for (index, user) in users.enumerated() where try players.contains(user) && rowCount(table, for: user, in: db) == 0 {
                    var values: [String: DatabaseValue] = [:]
                    // SQLite numbers the rows itself, past any that are there.
                    for column in try db.columns(in: table) where column.name != rowID {
                        values[column.name] = switch column.type.uppercased() {
                        case "INTEGER": (index + 1).databaseValue
                        case "DOUBLE", "REAL": (Double(index + 1) + 0.25).databaseValue
                        case "BLOB": Data("\(column.name) of \(user)".utf8).databaseValue
                        default: "\(column.name) of \(user)".databaseValue
                        }
                    }
                    for key in try db.foreignKeys(on: table) {
                        let owned = accountTables.contains(key.destinationTable) ? " WHERE user_id = '\(user)'" : ""
                        let parent = try Row.fetchOne(db, sql: "SELECT * FROM \(key.destinationTable.quotedDatabaseIdentifier)\(owned)")
                        for (origin, destination) in key.mapping { values[origin] = parent?[destination] ?? .null }
                    }
                    values["user_id"] = user.rawValue.databaseValue
                    let columns = values.keys.sorted()
                    try db.execute(sql: """
                        INSERT INTO \(table.quotedDatabaseIdentifier) (\(columns.map(\.quotedDatabaseIdentifier).joined(separator: ", ")))
                        VALUES (\(columns.map { _ in "?" }.joined(separator: ", ")))
                        """, arguments: StatementArguments(columns.map { values[$0]! }))
                }
            }
            for trigger in triggers { try db.execute(sql: trigger["sql"]) }
            try db.execute(sql: "PRAGMA ignore_check_constraints = OFF")
        }
    }

    /// The two are friends, and each has asked somebody else. The accounts are
    /// made-up rows too, and closed, so `SQLiteFriendStore` would refuse them.
    private static func befriend(in database: IronroadDatabase) throws {
        try database.writer.write { db in
            try db.execute(sql: "DELETE FROM friendship; DELETE FROM friend_invitation")
            for (user, other, name, code) in [(UserID.owner, friend, "Rowan as owner has it", nil),
                                              (friend, .owner, "Alex as friend has it", "BCDFGHJK")] as [(UserID, UserID, String, String?)] {
                try db.execute(sql: "INSERT INTO friendship (user_id, friend_id, link_id, name, made_at, accepted_code) VALUES (?, ?, ?, ?, ?, ?)",
                    arguments: [user.rawValue, other.rawValue, "5e0c1f52-7a3b-4d86-9f21-b04c7d9e6a18", name, day(-3).timeIntervalSince1970, code])
                try db.execute(sql: "INSERT INTO friend_invitation (code, user_id, request_id, name, made_at, expires_at) VALUES (?, ?, ?, ?, ?, ?)",
                    arguments: [user == .owner ? "MNPQRSTV" : "WXYZ2345", user.rawValue, "9b7d43a0-2c65-4f18-8e3d-61f0a5b2c97e", "Kit, asked by \(user)",
                                day(-2).timeIntervalSince1970, day(12).timeIntervalSince1970])
            }
        }
    }

    // MARK: Reading back

    static func rowCount(_ table: String, for user: UserID, in db: Database) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table.quotedDatabaseIdentifier) WHERE user_id = ?",
                         arguments: [user.rawValue]) ?? 0
    }

    /// One row, spelt so that 1, 1.0, '1' and a blob of "1" all differ. GRDB's
    /// own equality calls the first two the same.
    static func spelling(_ row: Row) -> String { row.map { spelling($0, $1.storage) }.joined(separator: " | ") }

    static func spelling(_ column: String, _ value: DatabaseValue.Storage) -> String {
        switch value {
        case .null: "\(column)=null"
        case .int64(let number): "\(column)=int \(number)"
        case .double(let number): "\(column)=real \(number.bitPattern)"
        case .string(let text): "\(column)=text \(text.debugDescription)"
        case .blob(let data): "\(column)=blob \(data.base64EncodedString())"
        }
    }

    /// In the order they were written, which some stores sort by.
    static func rows(_ table: String, where condition: String = "1", in db: Database) throws -> [String] {
        try Row.fetchAll(db, sql: "SELECT * FROM \(table.quotedDatabaseIdentifier) WHERE \(condition) ORDER BY rowid").map(spelling)
    }

    /// Every row of every table, whoever it belongs to.
    static func contents(_ database: IronroadDatabase) throws -> [String: [String]] {
        try database.writer.read { db in
            let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
            return try Dictionary(uniqueKeysWithValues: tables.map { ($0, try rows($0, in: db)) })
        }
    }

    /// The account's rows in every account table.
    static func rows(of user: UserID, in database: IronroadDatabase) throws -> [String: [String]] {
        try database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: AccountTableManifest.accountTables.map {
                ($0, try rows($0, where: "user_id = '\(user.rawValue)'", in: db))
            })
        }
    }

    /// The tables whose rows differ, so a failure names them instead of
    /// printing both databases.
    static func differences(_ before: [String: [String]], _ after: [String: [String]]) -> [String] {
        Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }.sorted()
    }

    /// The whole schema as text. The triggers are in the order they were
    /// made, because that decides the order they fire in.
    static func schema(_ database: IronroadDatabase) throws -> [String] {
        try database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, CASE type WHEN 'trigger' THEN rowid ELSE name END
                """).map(spelling)
        }
    }

    static func exerciseIDs(_ database: IronroadDatabase) throws -> Set<String> {
        try database.writer.read { db in Set(try String.fetchAll(db, sql: "SELECT id FROM exercise_template")) }
    }
}

/// A JSON reader that keeps 1 and 1.0 apart, which Foundation's does not, so
/// a test can prove that an export loses nothing.
enum ExactJSON {
    case null, bool(Bool), integer(Int64), real(Double), text(String), array([ExactJSON]), object([(key: String, value: ExactJSON)])

    struct Malformed: Error { let at: Int }

    init(_ data: Data) throws {
        var reader = Reader(bytes: [UInt8](data))
        self = try reader.value()
        reader.skipSpace()
        guard reader.at == reader.bytes.count else { throw Malformed(at: reader.at) }
    }

    subscript(_ key: String) -> ExactJSON? {
        guard case .object(let pairs) = self else { return nil }
        return pairs.first { $0.key == key }?.value
    }
    var string: String? { if case .text(let text) = self { text } else { nil } }
    var int: Int? { if case .integer(let number) = self { Int(number) } else { nil } }
    var items: [ExactJSON] { if case .array(let items) = self { items } else { [] } }
    var pairs: [(key: String, value: ExactJSON)] { if case .object(let pairs) = self { pairs } else { [] } }
    /// Every object key in the document, however deep.
    var keys: [String] { pairs.flatMap { [$0.key] + $0.value.keys } + items.flatMap(\.keys) }

    private struct Reader {
        let bytes: [UInt8]
        var at = 0

        mutating func skipSpace() { while at < bytes.count, [0x20, 0x0a, 0x0d, 0x09].contains(bytes[at]) { at += 1 } }
        private mutating func take(_ character: Character) -> Bool {
            skipSpace()
            guard at < bytes.count, bytes[at] == character.asciiValue else { return false }
            at += 1
            return true
        }
        private mutating func word(_ word: String) -> Bool {
            guard bytes[at...].starts(with: word.utf8) else { return false }
            at += word.utf8.count
            return true
        }

        mutating func value() throws -> ExactJSON {
            skipSpace()
            if take("{") {
                var pairs: [(key: String, value: ExactJSON)] = []
                if take("}") { return .object(pairs) }
                repeat {
                    guard case .text(let key) = try value(), take(":") else { throw Malformed(at: at) }
                    pairs.append((key, try value()))
                } while take(",")
                guard take("}") else { throw Malformed(at: at) }
                return .object(pairs)
            }
            if take("[") {
                var items: [ExactJSON] = []
                if take("]") { return .array(items) }
                repeat { items.append(try value()) } while take(",")
                guard take("]") else { throw Malformed(at: at) }
                return .array(items)
            }
            let start = at
            if take("\"") {
                while at < bytes.count, bytes[at] != 0x22 { at += bytes[at] == 0x5c ? 2 : 1 }
                at += 1
                guard at <= bytes.count else { throw Malformed(at: start) }
                return .text(try JSONDecoder().decode(String.self, from: Data(bytes[start..<at])))
            }
            if word("null") { return .null }
            if word("true") { return .bool(true) }
            if word("false") { return .bool(false) }
            while at < bytes.count, "+-.eE0123456789".utf8.contains(bytes[at]) { at += 1 }
            let number = String(decoding: bytes[start..<at], as: UTF8.self)
            if let whole = Int64(number) { return .integer(whole) }
            guard number.contains(where: { ".eE".contains($0) }), let real = Double(number) else { throw Malformed(at: start) }
            return .real(real)
        }
    }
}
