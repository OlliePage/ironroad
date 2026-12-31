import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Logging
import Testing

@testable import IronroadServer

/// The four routes of Train, on a whole server over a real database. What a
/// second player is told is `TwoPlayersTests`'s business.
@Suite("Train routes")
struct TrainRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    /// 21:30 on an evening. The lift is 18:00 to 19:00.
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static func at(_ minutes: Double) -> Date { now.addingTimeInterval((minutes - 210) * 60) }
    private static let workoutID = "ironroad-3f2504e0-4f89-41d3-9a0c-0305e82c33aa"

    private static let templates = [
        HevyExerciseTemplate(id: "train-press", title: "Press", type: "weight_reps", primaryMuscleGroup: .chest,
                             secondaryMuscleGroups: [.triceps], isCustom: false),
        HevyExerciseTemplate(id: "train-dip", title: "Dip", type: "bodyweight_weighted", primaryMuscleGroup: .triceps,
                             secondaryMuscleGroups: [], isCustom: false),
    ]

    /// Two exercises of three sets.
    private static func lift(
        id: String = "3f2504e0-4f89-41d3-9a0c-0305e82c33aa", title: String = "Push", from start: Double = 0, minutes: Double = 60,
        keepBoth: Bool = false, planID: String? = nil, press: [Double] = [80, 82.5, 85], leftOut: [LeftOutLift]? = nil
    ) -> LoggedWorkoutSubmission {
        LoggedWorkoutSubmission(
            schemaVersion: 1, id: id, routineID: "push", title: title, startedAt: at(start), endedAt: at(start + minutes),
            keepBoth: keepBoth, exercises: [
                .init(templateID: "train-press", title: "Press", supersetID: 0, sets: press.map {
                    LoggedSet(kind: "normal", weightKilograms: $0, repetitions: 8)
                }),
                .init(templateID: "train-dip", title: "Dip", supersetID: 0, sets: [10, 12.5, 15].map {
                    LoggedSet(kind: "normal", weightKilograms: $0, repetitions: 10)
                }),
            ], planID: planID, leftOut: leftOut)
    }

    /// An error's body, as a phone reads it.
    private struct Refusal: Decodable {
        struct Failure: Decodable { let code: String, reason: String? }
        let error: Failure
    }

    private struct Server: Sendable {
        let client: any TestClientProtocol
        let stores: SQLiteStoreSet
        let wagerStore: SQLiteRookWagerStore?

        func ask(_ method: HTTPRequest.Method, _ uri: String, _ body: Data? = nil) async throws
            -> (status: HTTPResponse.Status, body: Data) {
            try await client.execute(uri: uri, method: method,
                headers: [.authorization: method == .get ? TrainRouteTests.readKey : TrainRouteTests.writeKey],
                body: body.map { ByteBuffer(bytes: $0) }) { ($0.status, Data(buffer: $0.body)) }
        }

        func send(_ submission: LoggedWorkoutSubmission) async throws -> (status: HTTPResponse.Status, body: Data) {
            try await ask(.post, "/train/workouts", APIJSONCoding.encode(submission))
        }

        /// The key an iPhone gets for its Watch, and what a workout sent with it is answered.
        func sendFromAWatch(_ submission: LoggedWorkoutSubmission) async throws -> (status: HTTPResponse.Status, body: Data) {
            struct Made: Decodable { let watchKey: String }
            let key = try JSONDecoder().decode(Made.self, from: await ask(.post, "/watch/key").body).watchKey
            return try await client.execute(uri: "/train/workouts", method: .post, headers: [.authorization: key],
                body: ByteBuffer(bytes: APIJSONCoding.encode(submission))) { ($0.status, Data(buffer: $0.body)) }
        }

        func refused(_ status: HTTPResponse.Status, _ code: String, _ answer: (status: HTTPResponse.Status, body: Data),
                     sourceLocation: SourceLocation = #_sourceLocation) throws {
            let said = try APIJSONCoding.decode(Refusal.self, from: answer.body).error.code
            #expect(answer.status == status && said == code, "\(answer.status) \(said)", sourceLocation: sourceLocation)
        }

        func kept(_ workoutID: String = TrainRouteTests.workoutID) async throws -> Bool {
            try await stores.loggedWorkouts.stored(workoutID: workoutID, for: .owner) != nil
        }

        func log() async throws -> [WorkoutSummaryPayload] {
            try JSONDecoder().decode(WorkoutListPayload.self, from: await ask(.get, "/workouts").body).workouts
        }
    }

    private func withServer(
        parts: Set<TrainPart> = [.lift], forecasts: Bool = true, hevy: HevyWorkout? = nil, diaries: Bool = false,
        wagering: Bool = false, gear: Bool = false,
        _ body: @escaping @Sendable (Server) async throws -> Void
    ) async throws {
        let database = try IronroadDatabase.inMemory()
        // As a server does before it listens: every kept workout is an account's.
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: Self.readKey, at: Self.now)
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { Self.now }, projectionBodyMassResolver: { _, _, _ in 80 }, diariesEnabled: diaries,
            refreshExerciseTemplates: { Self.templates })
        let forecast = XPForecastService(
            store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }), templates: set.exerciseTemplates,
            fetchLibrary: { HevyRoutineLibrary(routines: [HevyRoutine(id: "push", title: "Push", exercises: [
                HevyRoutineExercise(title: "Press", exerciseTemplateID: "train-press", sets: Array(repeating: HevyRoutineSet(type: .normal, weightKg: 80, reps: 8), count: wagering ? 3 : 1))
            ])], folders: [], fetchedAt: $0) },
            connection: "test", configuredBodyMassKilograms: 80, now: { Self.now }, playerTemplates: set.stores.playerTemplates)
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: "UTC", energy: nil, for: .owner)
        let wagerStore = wagering ? set.rookWagers : nil
        if wagering {
            try await database.writer.write { db in try db.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
        }
        if gear {
            try await database.writer.write { db in
                try db.execute(sql: "INSERT INTO bag_item (user_id,item_id,quantity,updated_at) VALUES ('owner','leather_jerkin',1,1)")
            }
        }
        if gear || wagering {
            // Paid comparisons require Rook's own previous working sets and
            // an owned piece. Neither is supplied by the introduction.
            _ = try await set.rival.save(.init(state: .active), at: Self.now, for: .owner)
            try await database.writer.write { db in
                let session = #"""
                    {"id":"prior","title":"Push","work":["Press"],"skillXP":{},"found":[],
                     "beforeLevels":{},"afterLevels":{},"energyBefore":100,"energyAfter":90,
                     "lifts":{"train-press":[{"kilograms":80,"reps":8},{"kilograms":80,"reps":8},{"kilograms":80,"reps":8}]}}
                    """#
                try db.execute(sql: """
                    UPDATE rival_profile SET career_json = json_set(career_json,
                        '$.history', json_array(json_set(?, '$.date', ?)),
                        '$.wardrobe.kit', json_array(json_object('id', 'leather_hood')))
                    WHERE user_id = 'owner'
                    """, arguments: [session, Self.now.timeIntervalSinceReferenceDate - 86_400])
            }
        }
        let composition = try await ServerComposition.build(
            stores: set.stores,
            settings: ServerSettings(
                webhookSecret: "hook", webhookPath: "/webhooks/hevy", readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey,
                bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("train-routes-\(UUID().uuidString)"),
                activityScoringEnabled: true),
            fetchWorkout: { _ in try #require(hevy) }, currentUser: SingleOwnerUserResolver(), now: { Self.now },
            xpForecast: forecasts ? forecast : nil, xpForecastEnabled: forecasts, trainParts: parts, rookWagers: wagerStore,
            logger: Logger(label: "test.train-routes"))
        let (ingest, runner) = (composition.ingest, composition.runner)
        try await Application(router: composition.router).test(.router) { client in
            let server = Server(client: client, stores: set, wagerStore: wagerStore)
            if let id = hevy?.id {
                _ = await ingest.receive(authorizationHeader: "hook", body: Data(#"{"workoutId":"\#(id)"}"#.utf8))
                await runner.drain()
            }
            try await body(server)
            await runner.drain()
        }
    }

    @Test("The production store takes a paid match on an active workout meeting")
    func rookWagerRoutes() async throws {
        let request = RookOfferRequest(workoutID: UUID().uuidString.lowercased(), routineID: "push")
        let body = try APIJSONCoding.encode(request)
        try await withServer { server in
            let disabled = try await server.ask(.post, "/train/rook/offer", body)
            #expect(disabled.status == .notFound)
        }
        try await withServer(wagering: true) { server in
            let store = try #require(server.wagerStore)
            for day in [2, 1] {
                let earlier = Self.lift(id: UUID().uuidString.lowercased(), from: -1440 * Double(day), press: [80, 80, 80])
                #expect(try await server.send(earlier).status == .ok)
            }
            let training = Self.lift(press: Array(repeating: 80, count: 25))
            #expect(try await server.send(training).status == .ok)
            let previous = try await server.ask(.get, "/train/routines/push")
            let routine = try APIJSONCoding.decode(TrainStartPayload.self, from: previous.body)
            let inflated = Data(#"{"workoutID":"ignored","routineID":"push","rookStake":10}"#.utf8)
            try server.refused(.badRequest, "invalid_request", await server.ask(.post, "/train/rook/offer", inflated))
            try server.refused(.conflict, "rook_unavailable", await server.ask(.post, "/train/rook/offer", body))
            let profile = try await server.stores.rival.profile(at: Self.now, for: .owner)
            let workout = try #require(UUID(uuidString: request.workoutID))
            _ = try await server.stores.rival.meet(.init(workoutID: workout, revision: profile.settings.revision,
                                                          weekStart: profile.weekStart, routineID: "push"),
                                                   start: routine, at: Self.now, for: .owner)
            for _ in 0..<70 { try await store.practice(id: UUID(), start: routine, for: .owner) }
            let offer = try await server.ask(.post, "/train/rook/offer", body)
            try #require(offer.status == .ok)
            let quote = try APIJSONCoding.decode(RookWager.self, from: offer.body)
            let decision = try APIJSONCoding.encode(RookDecisionRequest(id: quote.id, accept: true))
            let accepted = try await server.ask(.post, "/train/rook/decision", decision)
            let match = try APIJSONCoding.decode(RookWager.self, from: accepted.body)
            #expect(match.validTerms != nil && match.validTerms == quote.validTerms)
            #expect(match.sets.count == 3 && match.sets.allSatisfy { $0.lift == nil })
            let recovered = try await server.ask(.get, "/train/rook/\(request.workoutID)")
            #expect(try APIJSONCoding.decode(RookWager.self, from: recovered.body) == match)
            let sent = LoggedWorkoutSubmission(
                schemaVersion: 1, id: request.workoutID, routineID: "push", title: "Push",
                startedAt: Self.at(209), endedAt: Self.now, keepBoth: false,
                exercises: [.init(templateID: "train-press", title: "Press", supersetID: nil,
                                  sets: Array(repeating: .init(kind: "normal", weightKilograms: 80, repetitions: 8), count: 3))],
                rookSlots: [0, 1, 2])
            #expect(try await server.send(sent).status == .ok)
            let result = try await server.ask(.get, "/train/rook/\(request.workoutID)")
            let final = try APIJSONCoding.decode(RookWager.self, from: result.body)
            let verdict = try #require(final.rookResult())
            #expect(verdict.you == quote.validTerms?.baseline)
            #expect(verdict.transfer == quote.validTerms?.transfer(you: verdict.you, rook: verdict.rook))
        }
    }

    @Test("An equipment match uses its original turns even with Kinetic routes switched off")
    func gearOnlyMatch() async throws {
        try await withServer(gear: true) { server in
            #expect(try await server.send(Self.lift()).status == .ok)
            let previous = try await server.ask(.get, "/train/routines/push")
            let routine = try APIJSONCoding.decode(TrainStartPayload.self, from: previous.body)
            let store = server.stores.rival
            let profile = try await store.profile(at: Self.now, for: .owner)
            let id = UUID()
            let visit = RivalMeetingRequest(workoutID: id, revision: profile.settings.revision, weekStart: profile.weekStart,
                                            routineID: routine.routineID)
            _ = try await store.meet(visit, start: routine, at: Self.now, for: .owner)
            let terms = RivalWagerRequest(revision: profile.settings.revision, season: 1, yourItem: "leather_jerkin",
                                          rivalItem: "leather_hood", workoutID: id)
            let locked = try await store.wager(terms, at: Self.now, for: .owner)
            let lift = try #require(locked.match?.turns.first?.lift)
            let sent = LoggedWorkoutSubmission(
                schemaVersion: 1, id: id.uuidString.lowercased(), routineID: "push", title: "Push",
                startedAt: Self.at(209), endedAt: Self.now, keepBoth: false,
                exercises: [.init(templateID: "train-press", title: "Press", supersetID: nil, sets: [
                    .init(kind: "normal", weightKilograms: 20, repetitions: 1),
                    .init(kind: "normal", weightKilograms: lift.kilograms, repetitions: lift.reps)
                ])], rookSlots: [-1, 0])
            #expect(try await server.send(sent).status == .ok)
            let after = try await store.profile(at: Self.now, for: .owner)
            #expect(after.wager?.last?.status == "draw")
            #expect((after.wager?.last?.playerXP ?? 0) > 0)
        }
    }

    // MARK: Sending a workout

    @Test("A lift is kept, scored and in the Log, and the same bytes again bring nothing new")
    func logged() async throws {
        try await withServer { server in
            let first = try await server.send(Self.lift())
            #expect(first.status == .ok)
            let receipt = try APIJSONCoding.decode(LoggedWorkoutReceipt.self, from: first.body)
            #expect(receipt.workoutID == Self.workoutID && receipt.state == .scored && !receipt.duplicate)
            let resultID = try #require(receipt.resultID)
            let result = try await server.stores.workoutOutcomes.outcome(eventID: resultID, for: .owner)
            let total = try #require(result?.totalXP)
            #expect(total > 0)

            let again = try await server.send(Self.lift())
            #expect(again.status == .ok)
            #expect(try APIJSONCoding.decode(LoggedWorkoutReceipt.self, from: again.body)
                == LoggedWorkoutReceipt(schemaVersion: 1, workoutID: Self.workoutID, state: .scored, duplicate: true, resultID: resultID))
            #expect(try await server.log().map(\.totalXP) == [total])

            // The weights as they were typed, not the load a body makes of them.
            let shown = try JSONDecoder().decode(WorkoutDetailPayload.self, from: await server.ask(.get, "/workouts/\(Self.workoutID)").body)
            #expect(shown.exercises.map { $0.sets.map(\.weightKilograms) } == [[80, 82.5, 85], [10, 12.5, 15]])
            #expect(shown.resultID == resultID)

            try server.refused(.conflict, "logged_workout_conflict", await server.send(Self.lift(title: "Pusg")))
        }
    }

    /// `watch` hides the Watch's screens. A lift already done must still get in.
    @Test("A Watch's own key sends a lift with only lifting switched on, and the iPhone's copy of it brings nothing new")
    func fromAWatch() async throws {
        try await withServer(parts: [.lift]) { server in
            let answer = try await server.sendFromAWatch(Self.lift())
            #expect(answer.status == .ok)
            let receipt = try APIJSONCoding.decode(LoggedWorkoutReceipt.self, from: answer.body)
            #expect(receipt.workoutID == Self.workoutID && receipt.state == .scored && !receipt.duplicate)
            let again = try APIJSONCoding.decode(LoggedWorkoutReceipt.self, from: await server.send(Self.lift()).body)
            #expect(again.duplicate && again.resultID == receipt.resultID)
            let old = Self.lift(id: "9c858901-8a57-4791-81fe-4c455b099bc9", from: -31 * 24 * 60)
            try server.refused(.badRequest, "logged_workout_invalid", await server.sendFromAWatch(old))
            #expect(try await server.log().count == 1)
        }
        try await withServer(parts: [.run]) { server in
            let answer = try await server.sendFromAWatch(Self.lift())
            #expect(answer.status == .serviceUnavailable)
            #expect(try await !server.kept())
        }
    }

    @Test("Older workouts are asked for only while running is switched on", arguments: [Set<TrainPart>([.lift]), [.lift, .run]])
    func asksForOlderWorkouts(parts: Set<TrainPart>) async throws {
        try await withServer(parts: parts, diaries: true) { server in
            let answer = try await server.ask(.get, "/diaries")
            #expect(answer.status == .ok)
            let book = try APIJSONCoding.decode(DiariesPayload.self, from: answer.body)
            #expect(book.wantsOlderOutings == (parts.contains(.run) ? true : nil))
        }
    }

    @Test("Deleted means deleted, however often the phone sends it")
    func deleted() async throws {
        try await withServer { server in
            _ = try await server.send(Self.lift())
            #expect(try await server.ask(.delete, "/workouts/\(Self.workoutID)").status.code < 300)
            #expect(try await server.log().isEmpty)
            #expect(try await server.send(Self.lift()).status == .ok)
            #expect(try await server.log().isEmpty)
        }
    }

    @Test("One whose answer was lost is still known when the phone sends it again after a month")
    func sentAgainMuchLater() async throws {
        try await withServer { server in
            let old = Self.lift(from: -31 * 24 * 60)
            _ = try await server.stores.loggedWorkouts.record(old, body: APIJSONCoding.encode(old), receivedAt: old.endedAt, for: .owner)
            let again = try await server.send(old)
            #expect(again.status == .ok)
            #expect(try APIJSONCoding.decode(LoggedWorkoutReceipt.self, from: again.body).duplicate)
            // One nobody has seen is still too old.
            try server.refused(.badRequest, "logged_workout_invalid",
                               await server.send(Self.lift(id: "11111111-4f89-41d3-9a0c-0305e82c33aa", from: -31 * 24 * 60)))
        }
    }

    @Test("A lift Hevy has already sent is named and not kept, until the player wants both")
    func alreadyFromHevy() async throws {
        let stamp = ISO8601DateFormatter()
        // An hour long, and 45 minutes of it are shared.
        let theirs = HevyWorkout(
            id: "from-hevy", title: "Evening", startTime: stamp.string(from: Self.at(15)), endTime: stamp.string(from: Self.at(75)),
            exercises: [HevyExercise(title: "Press", exerciseTemplateID: "train-press", sets: [HevySet(type: .normal, weightKg: 80, reps: 8)])])
        try await withServer(hevy: theirs) { server in
            #expect(try await server.log().map(\.id) == ["from-hevy"])
            try await Self.asksWhichToKeep(server, there: "from-hevy", title: "Evening", startedAt: Self.at(15))
        }
    }

    @Test("So is one finished on another device, and an earlier one is not")
    func alreadyFromAnotherDevice() async throws {
        let other = "11111111-4f89-41d3-9a0c-0305e82c33aa"
        try await withServer { server in
            #expect(try await server.send(Self.lift(id: "22222222-4f89-41d3-9a0c-0305e82c33aa", from: -90)).status == .ok)
            #expect(try await server.send(Self.lift(id: other, title: "Watch", from: 15)).status == .ok)
            try await Self.asksWhichToKeep(server, there: "ironroad-\(other)", title: "Watch", startedAt: Self.at(15))
            // Nor is the first one refused now that there is another beside it.
            let again = try await server.send(Self.lift(id: other, title: "Watch", from: 15))
            #expect(again.status == .ok)
        }
    }

    private static func asksWhichToKeep(_ server: Server, there: String, title: String, startedAt: Date) async throws {
        let before = try await server.log().count
        let answer = try await server.send(lift())
        try server.refused(.conflict, "already_in_log", answer)
        let named = try APIJSONCoding.decode(AlreadyInLogPayload.self, from: answer.body)
        #expect(named.workoutID == there && named.title == title && named.startedAt == startedAt)
        // The app shows the time its row in the Log shows.
        let row = try #require(try await server.log().first { $0.id == there })
        #expect(named.endedAt == row.endedAt)
        #expect(try await !server.kept())
        #expect(try await server.log().count == before)
        #expect(try await server.send(lift(keepBoth: true)).status == .ok)
        #expect(try await server.log().count == before + 1)
        // Now that it is there, the same bytes are its own and not a second one.
        let again = try await server.send(lift(keepBoth: true))
        #expect(try APIJSONCoding.decode(LoggedWorkoutReceipt.self, from: again.body).duplicate)
    }

    @Test("A body that is too large, or is not a workout, is refused by name and not kept")
    func bodies() async throws {
        try await withServer { server in
            // Spaces after the workout: the same workout, and a longer body.
            let workout = try APIJSONCoding.encode(Self.lift())
            func padded(to length: Int) -> Data { workout + Data(repeating: 0x20, count: length - workout.count) }
            try server.refused(.contentTooLarge, "payload_too_large", await server.ask(.post, "/train/workouts", padded(to: 65_537)))
            for body in ["", "{}", "[]", "nonsense"] {
                try server.refused(.badRequest, "logged_workout_invalid", await server.ask(.post, "/train/workouts", Data(body.utf8)))
            }
            // One the sets share is allowed. A second one inside a set is not.
            let twice = String(decoding: workout, as: UTF8.self).replacingOccurrences(of: #""kind":"normal""#, with: #""kind":"warmup","kind":"normal""#)
            let unknown = String(decoding: workout, as: UTF8.self).replacingOccurrences(of: #""keepBoth""#, with: #""more":1,"keepBoth""#)
            for body in [twice, unknown] {
                #expect(body.utf8.count > workout.count)
                try server.refused(.badRequest, "logged_workout_invalid", await server.ask(.post, "/train/workouts", Data(body.utf8)))
            }
            let late = try await server.send(Self.lift(from: 200))
            try server.refused(.badRequest, "logged_workout_invalid", late)
            #expect(try APIJSONCoding.decode(Refusal.self, from: late.body).error.reason == "endedAt")
            #expect(try await !server.kept())
            #expect(try await server.ask(.post, "/train/workouts", padded(to: 65_536)).status == .ok)
        }
    }

    // MARK: Reading

    @Test("What the tab, START and the figures say")
    func reads() async throws {
        try await withServer { server in
            let home = try await server.ask(.get, "/train?timeZone=Europe/London")
            let tab = try APIJSONCoding.decode(TrainHomePayload.self, from: home.body)
            #expect(home.status == .ok && tab.parts == TrainParts([.lift]) && tab.routines.map(\.routineID) == ["push"])
            #expect(try await server.ask(.get, "/train?timeZone=Nowhere").status == .badRequest)
            let start = try await server.ask(.get, "/train/routines/push?energy=freshLegs")
            #expect(try APIJSONCoding.decode(TrainStartPayload.self, from: start.body).exercises.map(\.templateID) == ["train-press"])
            try server.refused(.notFound, "routine_not_found", await server.ask(.get, "/train/routines/pull"))
            func figures(_ query: String) async throws -> TrainFiguresPayload {
                let answer = try await server.ask(.get, "/train/figures\(query)")
                #expect(answer.status == .ok)
                return try APIJSONCoding.decode(TrainFiguresPayload.self, from: answer.body)
            }
            #expect(try await figures("").exercises.isEmpty)
            let end = Self.now.addingTimeInterval(-1_200)
            let asked = try await figures("?ids=train-press,train-dip&startedAt=2026-12-22T19:00:00Z&at=\(ISO8601DateFormatter().string(from: end))")
            #expect(asked.exercises.map(\.templateID) == ["train-press", "train-dip"] && asked.player.instant == end)
            for query in ["at=yesterday", "startedAt=1", "energy=lots", "ids=" + (0...40).map { "e\($0)" }.joined(separator: ",")] {
                try server.refused(.badRequest, "invalid_request", await server.ask(.get, "/train/figures?\(query)"))
            }
        }
    }

    @Test("A plan is named, started and sent back with its workout, and a past workout is started again")
    func planned() async throws {
        try await withServer { server in
            let made = try await server.ask(.post, "/forecast/plans", APIJSONCoding.encode(XPForecastPlanCreateRequest(
                routineID: "push", plannedAt: Self.now.addingTimeInterval(600), timeZone: "UTC")))
            let plan = try APIJSONCoding.decode(XPForecastPlanPayload.self, from: made.body).id
            let home = try APIJSONCoding.decode(TrainHomePayload.self, from: await server.ask(.get, "/train?timeZone=UTC").body)
            #expect(home.planned?.map(\.planID) == [plan] && home.planned?.first?.routineID == "push")
            let start = try APIJSONCoding.decode(TrainStartPayload.self, from: await server.ask(.get, "/train/plans/\(plan)?energy=freshLegs").body)
            #expect(start.planID == plan && start.exercises.map(\.templateID) == ["train-press"])
            try server.refused(.notFound, "plan_not_found", await server.ask(.get, "/train/plans/nobody"))
            try server.refused(.notFound, "past_session_not_found", await server.ask(.get, "/train/past/workout:nobody"))
            for uri in ["/train/plans/\(plan)?energy=lots", "/train/past/workout:nobody?energy=lots"] {
                try server.refused(.badRequest, "invalid_request", await server.ask(.get, uri))
            }

            try server.refused(.badRequest, "logged_workout_invalid", await server.send(Self.lift(planID: String(repeating: "p", count: 65))))
            #expect(try await server.send(Self.lift(planID: plan)).status == .ok)
            #expect(try await server.stores.loggedWorkouts.stored(workoutID: Self.workoutID, for: .owner)?.submission.planID == plan)
            for colon in [":", "%3A"] {
                let again = try await server.ask(.get, "/train/past/workout\(colon)\(Self.workoutID)")
                let start = try APIJSONCoding.decode(TrainStartPayload.self, from: again.body)
                #expect(start.exercises.map(\.templateID) == ["train-press", "train-dip"] && start.routineID == "push" && start.planID == nil)
            }
        }
    }

    @Test("An exercise planned for today is told with its target, and is not started as a lift is")
    func plannedExercise() async throws {
        try await withServer { server in
            let library = try await server.ask(.get, "/forecast/routines?timeZone=UTC")
            #expect(try APIJSONCoding.decode(XPForecastRoutineLibraryPayload.self, from: library.body).takesExercises == true)
            let exercise = PlannedExercisePayload(kind: .init(activity: .running, isIndoor: true), target: .seconds(900))
            let made = try await server.ask(.post, "/forecast/plans", APIJSONCoding.encode(XPForecastPlanCreateRequest(
                exercise: exercise, plannedAt: Self.now.addingTimeInterval(600), timeZone: "UTC")))
            let plan = try APIJSONCoding.decode(XPForecastPlanPayload.self, from: made.body).id
            let home = try APIJSONCoding.decode(TrainHomePayload.self, from: await server.ask(.get, "/train?timeZone=UTC").body)
            let told = try #require(home.planned?.first)
            #expect(told.planID == plan && told.exercise == exercise && told.title == "Treadmill run, 15 min")
            #expect(told.routineID == nil && (told.xp ?? 0) > 0)
            // An older app opens on a routine, and is told of an activity.
            #expect(home.suggested?.routineID == "push" && told.pastSessionID?.hasPrefix("activity:") == true)
            try server.refused(.badRequest, "invalid_request", await server.ask(.get, "/train/plans/\(plan)"))
        }
    }

    @Test("One lift planned for today is started from its plan, with last time's sets, and is no routine's")
    func plannedLift() async throws {
        try await withServer { server in
            let library = try await server.ask(.get, "/forecast/routines?timeZone=UTC")
            #expect(try APIJSONCoding.decode(XPForecastRoutineLibraryPayload.self, from: library.body).takesLifts == true)
            let made = try await server.ask(.post, "/forecast/plans", APIJSONCoding.encode(XPForecastPlanCreateRequest(
                templateID: "train-press", plannedAt: Self.now.addingTimeInterval(600), timeZone: "UTC")))
            let plan = try APIJSONCoding.decode(XPForecastPlanPayload.self, from: made.body).id
            let home = try APIJSONCoding.decode(TrainHomePayload.self, from: await server.ask(.get, "/train?timeZone=UTC").body)
            let told = try #require(home.planned?.first)
            #expect(told.planID == plan && told.exercise == nil && told.routineID == nil && told.pastSessionID?.hasPrefix("workout:") == true)
            let start = try APIJSONCoding.decode(TrainStartPayload.self, from: await server.ask(.get, "/train/plans/\(plan)").body)
            #expect(start.planID == plan && start.routineID.isEmpty && start.exercises.map(\.templateID) == ["train-press"])
            #expect(start.exercises.first?.targets.map(\.repetitions) == [10, 10, 10])
        }
    }

    @Test("The list of exercises has the player's own first, with what they last did")
    func exercises() async throws {
        try await withServer { server in
            // As a card or a workout does, which brings the library in.
            _ = try await server.ask(.get, "/train/figures?ids=train-press,train-dip")
            #expect(try await server.send(Self.lift()).status == .ok)
            let answer = try await server.ask(.get, "/train/exercises")
            let list = try APIJSONCoding.decode(TrainExerciseListPayload.self, from: answer.body).exercises
            #expect(answer.status == .ok && list.map(\.id) == ["train-dip", "train-press"])
            #expect(list.map(\.entryKind) == [.weightedBodyweight, .weighted] && list[1].mainSkills == [.chest] && list[1].otherSkills == [.triceps])
            #expect(list.map(\.lastBest?.weightKilograms) == [15, 85] && list[1].last?.at == Self.at(60))
        }
    }

    // MARK: A run's distance

    @Test("The Log says for good what a lift did worse than the one before it, and what it left out")
    func besideLastTime() async throws {
        try await withServer { server in
            func page(_ id: String) async throws -> WorkoutDetailPayload {
                try JSONDecoder().decode(WorkoutDetailPayload.self, from: await server.ask(.get, "/workouts/\(id)").body)
            }
            let second = "3f2504e0-4f89-41d3-9a0c-0305e82c33ab", curl = LeftOutLift(templateID: "train-curl", title: "Curl", done: 0, planned: 3)
            #expect(try await server.send(Self.lift()).status == .ok)
            #expect(try await page(Self.workoutID).comparison == nil)
            #expect(try await server.send(Self.lift(id: second, from: 90, press: [80, 80], leftOut: [curl])).status == .ok)

            let log = try await server.log(), comparison = try #require(try await page("ironroad-\(second)").comparison)
            let gain = try #require(comparison.gain)
            #expect(Double(gain) == (log[0].totalXPIncludingMuscleMemory.rounded() - log[1].totalXPIncludingMuscleMemory.rounded()))
            #expect(comparison.lastEndedAt == Self.at(60) && comparison.setsBeaten == 0 && comparison.setsShort == 1)
            #expect(comparison.worse?.map(\.number) == [2] && comparison.worse?.first?.last.weightKilograms == 82.5)
            #expect(comparison.leftOut == [curl] && comparison.setsDone == 5 && comparison.setsPlanned == 8)
            #expect(log.map(\.comparison) == [comparison.counts, nil])

            // The one before it is deleted, so there is nothing to have done worse than.
            #expect(try await server.ask(.delete, "/workouts/\(Self.workoutID)").status.code < 300)
            let alone = try #require(try await page("ironroad-\(second)").comparison)
            #expect(alone.gain == nil && alone.worse == nil && alone.leftOut == [curl])
        }
    }

    private static let runID = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    private static func track(_ runID: String = runID, from start: Double = 0, metres: Double = 5_000) -> ActivityTrackSubmission {
        ActivityTrackSubmission(
            recordID: "health-\(runID)", runID: runID, activity: .running, startedAt: at(start), endedAt: at(start + 30),
            activeSeconds: 1_800, distanceMetres: metres, isIndoor: false, distanceSource: .gps,
            metres: (1...180).map { Double($0) * metres / 180 })
    }

    @Test("A run is sent, then its track once, and it can be read back to race")
    func runTrack() async throws {
        try await withServer(parts: [.run]) { server in
            let run = HealthActivitySubmission(
                submissionID: "health-\(Self.runID)", workoutUUID: Self.runID, sourceRevision: 1, activity: .running,
                startedAt: Self.at(0), endedAt: Self.at(30), activeSeconds: 1_800, distanceMetres: 5_000, averageWatts: nil,
                method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
            let track = try APIJSONCoding.encode(Self.track())
            try server.refused(.notFound, "record_not_found", await server.ask(.post, "/activities/track", track))
            #expect(try await server.ask(.post, "/activities/health", APIJSONCoding.encode(run)).status == .ok)
            #expect(try await server.log().map(\.badge) == ["health"])
            #expect(try await server.ask(.post, "/activities/track", track).status == .created)
            #expect(try await server.ask(.post, "/activities/track", track).status == .ok)
            try server.refused(.conflict, "track_conflict",
                               await server.ask(.post, "/activities/track", APIJSONCoding.encode(Self.track(metres: 4_990))))
            #expect(try await server.log().map(\.badge) == ["ironroad"])

            let page = try APIJSONCoding.decode(
                RunHistoryPayload.self, from: await server.ask(.get, "/activities/history?kind=running&limit=5").body)
            #expect(page.next == nil && page.items.map(\.recordID) == ["health-\(Self.runID)"] && page.items.map(\.hasTrack) == [true])
            let kept = try APIJSONCoding.decode(
                ActivityTrackPayload.self, from: await server.ask(.get, "/activities/track/health-\(Self.runID)").body)
            #expect(kept.metres == Self.track().metres)
            try server.refused(.notFound, "track_not_found", await server.ask(.get, "/activities/track/health-none"))
            for query in ["", "?kind=flying", "?kind=running&limit=0", "?kind=running&limit=201", "?kind=running&before=nothing",
                          "?kind=running&page=2", "?kind=running&kind=walking"] {
                try server.refused(.badRequest, "invalid_request", await server.ask(.get, "/activities/history\(query)"))
            }
        }
    }

    @Test("A run stopped before its target says so in the Log and on its page, and a track without one is taken as before")
    func stoppedShort() async throws {
        try await withServer(parts: [.run]) { server in
            #expect(try await server.ask(.post, "/activities/health", Self.run(1, from: 0, seconds: 1_800)).status == .ok)
            let id = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3b1"
            let answer = try await server.client.execute(
                uri: "/activities/track", method: .post,
                headers: [.authorization: Self.writeKey, .init(ActivityTrackSubmission.targetHeader)!: "8000.0 m"],
                body: ByteBuffer(bytes: APIJSONCoding.encode(Self.track(id)))) { $0.status }
            #expect(answer == .created)
            let short = StoppedShort(.running, target: .metres(8_000), metres: 5_000, activeSeconds: 1_800)
            let entry = try #require(try await server.log().first)
            #expect(entry.comparison == WorkoutComparison(stopped: short))
            let page = try JSONDecoder().decode(WorkoutDetailPayload.self, from: await server.ask(.get, "/workouts/\(entry.id)").body)
            #expect(page.comparison?.stopped == short)
        }
    }

    /// The score has to be the same on every device, and a run has to be saved whoever knows nothing of it.
    @Test("Who won comes back with the list of runs, sent with the track or later, and an app that knows nothing of it is served as before")
    func whoWon() async throws {
        try await withServer(parts: [.run]) { server in
            func id(_ number: Int) -> String { "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3b\(number)" }
            func send(_ number: Int, from start: Double, saying winner: String?) async throws -> HTTPResponse.Status {
                var headers: HTTPFields = [.authorization: Self.writeKey]
                if let winner { headers[.init(ActivityTrackSubmission.raceHeader)!] = winner }
                let body = ByteBuffer(bytes: try APIJSONCoding.encode(Self.track(id(number), from: start)))
                return try await server.client.execute(uri: "/activities/track", method: .post, headers: headers, body: body) { $0.status }
            }
            func listed() async throws -> Data { try await server.ask(.get, "/activities/history?kind=running").body }
            func winners() async throws -> [RaceWinner?] { try APIJSONCoding.decode(RunHistoryPayload.self, from: await listed()).items.map(\.wonBy) }

            // The second is from an older app, and the third says what no server knows.
            for (number, start, winner) in [(1, 0.0, "ghost" as String?), (2, 40, nil), (3, 80, "the crowd")] {
                #expect(try await server.ask(.post, "/activities/health", Self.run(number, from: start, seconds: 1_800)).status == .ok)
                #expect(try await send(number, from: start, saying: winner) == .created)
            }
            #expect(try await winners() == [nil, nil, .ghost])
            #expect(try await send(1, from: 0, saying: "you") == .ok)
            #expect(try await winners() == [nil, nil, .ghost], "a run sent twice is one race")

            struct Older: Decodable { let items: [Item]; struct Item: Decodable { let id: String; let raceSeconds: Double; let hasTrack: Bool } }
            #expect(try await APIJSONCoding.decode(Older.self, from: listed()).items.map(\.hasTrack) == [true, true, true])

            let kept = RaceWinnersSubmission(races: [.init(recordID: "health-\(id(1))", wonBy: .you), .init(recordID: "health-\(id(2))", wonBy: .you),
                                                     .init(recordID: "health-\(id(3))", wonBy: .nobody), .init(recordID: "health-none", wonBy: .ghost)])
            for _ in 0..<2 { #expect(try await server.ask(.post, "/activities/races", APIJSONCoding.encode(kept)).status == .ok) }
            #expect(try await winners() == [.nobody, .you, .ghost])
            for bad in [#"{"races":[]}"#, #"{"races":[{"recordID":"a","wonBy":"me"}]}"#, #"{"races":[{"recordID":"","wonBy":"you"}]}"#, "{}", ""] {
                try server.refused(.badRequest, "invalid_request", await server.ask(.post, "/activities/races", Data(bad.utf8)))
            }
        }
    }

    @Test("A row on a machine is sent, then its track, and it is read back as a row and never as a run")
    func rowTrack() async throws {
        try await withServer(parts: [.run]) { server in
            let row = HealthActivitySubmission(
                submissionID: "health-\(Self.runID)", workoutUUID: Self.runID, sourceRevision: 1, activity: .rowing,
                startedAt: Self.at(0), endedAt: Self.at(20), activeSeconds: 1_200, distanceMetres: 5_000, averageWatts: nil,
                method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
            let track = ActivityTrackSubmission(
                recordID: row.submissionID, runID: Self.runID, activity: .rowing, startedAt: row.startedAt, endedAt: row.endedAt,
                activeSeconds: 1_200, distanceMetres: 5_000, isIndoor: true, distanceSource: .machine,
                metres: (1...120).map { Double($0) * 5_000 / 120 })
            #expect(try await server.ask(.post, "/activities/health", APIJSONCoding.encode(row)).status == .ok)
            #expect(try await server.ask(.post, "/activities/track", APIJSONCoding.encode(track)).status == .created)
            func history(_ kind: String) async throws -> [RunHistoryItem] {
                try APIJSONCoding.decode(RunHistoryPayload.self, from: await server.ask(.get, "/activities/history?kind=\(kind)").body).items
            }
            let rows = try await history("rowing")
            #expect(rows.map(\.recordID) == [row.submissionID] && rows.map(\.hasTrack) == [true] && rows.map(\.source) == ["ironroad"])
            #expect(try await history("running").isEmpty)
            try server.refused(.badRequest, "invalid_request", await server.ask(.get, "/activities/history?kind=skiing"))
        }
    }

    @Test("An indoor ride is paid without a distance, its track is taken all the same, and an app from before rides still reads the list")
    func rideTrack() async throws {
        try await withServer(parts: [.run]) { server in
            let ride = HealthActivitySubmission(
                submissionID: "health-\(Self.runID)", workoutUUID: Self.runID, sourceRevision: 1, activity: .cycling,
                startedAt: Self.at(0), endedAt: Self.at(30), activeSeconds: 1_800, distanceMetres: nil, averageWatts: 201,
                method: .performancePower, heartRateBaseXP: nil, formulaVersion: 6)
            let track = ActivityTrackSubmission(
                recordID: ride.submissionID, runID: Self.runID, activity: .cycling, startedAt: ride.startedAt, endedAt: ride.endedAt,
                activeSeconds: 1_800, distanceMetres: 13_900, isIndoor: true, distanceSource: .machine,
                metres: (1...180).map { Double($0) * 13_900 / 180 })
            #expect(try await server.ask(.post, "/activities/health", APIJSONCoding.encode(ride)).status == .ok)
            #expect(try await server.ask(.post, "/activities/track", APIJSONCoding.encode(track)).status == .created)
            let body = try await server.ask(.get, "/activities/history?kind=cycling").body
            let item = try #require(try APIJSONCoding.decode(RunHistoryPayload.self, from: body).items.first)
            #expect(item.isIndoor == true && item.distanceMetres == 13_900 && item.hasTrack)

            struct Older: Decodable { let items: [Item]; struct Item: Decodable { let id: String; let distanceMetres: Double; let hasTrack: Bool } }
            #expect(try APIJSONCoding.decode(Older.self, from: body).items.map(\.distanceMetres) == [13_900])
        }
    }

    /// A run of 5 km that began so many minutes after 18:00.
    private static func run(_ number: Int, from start: Double, seconds: Double) throws -> Data {
        let id = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3b\(number)"
        return try APIJSONCoding.encode(HealthActivitySubmission(
            submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .running,
            startedAt: at(start), endedAt: at(start).addingTimeInterval(seconds), activeSeconds: seconds, distanceMetres: 5_000, averageWatts: nil,
            method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6))
    }

    @Test("A run is told what it has won, the same each time it is sent, and the Log and its page show it")
    func medals() async throws {
        try await withServer(parts: [.run]) { server in
            func send(_ run: Data) async throws -> HealthActivityReceiptPayload {
                try APIJSONCoding.decode(HealthActivityReceiptPayload.self, from: await server.ask(.post, "/activities/health", run).body)
            }
            func page(_ id: String) async throws -> WorkoutDetailPayload {
                try JSONDecoder().decode(WorkoutDetailPayload.self, from: await server.ask(.get, "/workouts/\(id)").body)
            }
            let slow = try await send(Self.run(1, from: 0, seconds: 1_800))
            #expect(slow.medal == nil)
            let quick = try Self.run(2, from: 60, seconds: 1_700)
            let first = try await send(quick), again = try await send(quick)
            #expect(first.medal?.medal == .gold && first.medal?.story == .first && !first.duplicate)
            #expect(again.duplicate && again.medal == first.medal)

            #expect(try await server.log().map { $0.medal.map(MedalWords.title) } == ["Gold, 5 km", nil])
            #expect(try await page(first.activityID).medals?.map(MedalWords.title) == ["Gold, 5 km"])
            #expect(try await page(slow.activityID).medals == nil)
        }
    }

    @Test("With running switched off nobody is shown a medal")
    func medalsSwitchedOff() async throws {
        try await withServer(parts: [.lift]) { server in
            for run in try [Self.run(1, from: 0, seconds: 1_800), Self.run(2, from: 60, seconds: 1_700)] {
                let answer = try await server.ask(.post, "/activities/health", run)
                #expect(try APIJSONCoding.decode(HealthActivityReceiptPayload.self, from: answer.body).medal == nil)
            }
            #expect(try await server.log().map(\.medal) == [nil, nil])
        }
    }

    /// Decision 16: how far and when, and nothing about where or the heart.
    @Test("A track with a place or a heart rate in it, or too long, is refused whole")
    func trackBodies() async throws {
        try await withServer(parts: [.run]) { server in
            let track = try APIJSONCoding.encode(Self.track())
            for key in ["latitude", "route", "heartRate", "altitude"] {
                var object = try #require(try JSONSerialization.jsonObject(with: track) as? [String: Any])
                object[key] = [51.5]
                try server.refused(.badRequest, "invalid_request",
                                   await server.ask(.post, "/activities/track", JSONSerialization.data(withJSONObject: object)))
            }
            // At the limit it is read, and the run is then not found.
            for (length, status, code) in [(65_536, HTTPResponse.Status.notFound, "record_not_found"),
                                           (65_537, .contentTooLarge, "payload_too_large")] {
                try server.refused(status, code, await server.ask(
                    .post, "/activities/track", track + Data(repeating: 0x20, count: length - track.count)))
            }
            let late = try await server.ask(.post, "/activities/track", Data(String(decoding: track, as: UTF8.self)
                .replacingOccurrences(of: "\"stepSeconds\":10", with: "\"stepSeconds\":5").utf8))
            #expect(try APIJSONCoding.decode(Refusal.self, from: late.body).error.reason == "invalid_step")
        }
    }

    @Test("With running switched off, a track is neither taken nor shown")
    func tracksSwitchedOff() async throws {
        try await withServer(parts: [.lift]) { server in
            for answer in [
                try await server.ask(.post, "/activities/track", APIJSONCoding.encode(Self.track())),
                try await server.ask(.get, "/activities/history?kind=running"),
                try await server.ask(.get, "/activities/track/health-\(Self.runID)")
            ] {
                try server.refused(.serviceUnavailable, "service_unavailable", answer)
            }
        }
    }

    // MARK: The switch

    @Test("Switched off, the tab says so, the rest say try later, and nothing is kept")
    func switchedOff() async throws {
        for forecasts in [true, false] {
            try await withServer(parts: forecasts ? [] : [.lift], forecasts: forecasts) { server in
                let home = try await server.ask(.get, "/train?timeZone=Nowhere")
                #expect(home.status == .ok)
                #expect(try APIJSONCoding.decode(TrainHomePayload.self, from: home.body) == TrainHomePayload(schemaVersion: 1, parts: TrainParts([])))
                for uri in ["/train/routines/push", "/train/plans/p", "/train/past/workout:a", "/train/figures", "/train/exercises"] {
                    try server.refused(.serviceUnavailable, "service_unavailable", await server.ask(.get, uri))
                }
                try server.refused(.serviceUnavailable, "service_unavailable", await server.send(Self.lift()))
                try server.refused(.serviceUnavailable, "service_unavailable", await server.ask(.post, "/train/workouts", Data("{}".utf8)))
                #expect(try await !server.kept())
            }
        }
    }

    @Test("A run needs the figures and no lifting", arguments: [TrainPart.run, .watchRun, .machines])
    func runAlone(part: TrainPart) async throws {
        try await withServer(parts: [part]) { server in
            let answers = try await [
                server.ask(.get, "/train/figures"), server.ask(.get, "/train/figures?ids=train-press"),
                server.ask(.get, "/train/routines/push"), server.send(Self.lift())
            ]
            #expect(answers.map(\.status) == [.ok, .serviceUnavailable, .serviceUnavailable, .serviceUnavailable])
            let home = try APIJSONCoding.decode(TrainHomePayload.self, from: await server.ask(.get, "/train").body)
            #expect(home == TrainHomePayload(schemaVersion: 1, parts: TrainParts([part])))
        }
    }

    @Test("So does a stretch, which has a part of its own")
    func stretchAlone() async throws {
        try await withServer(parts: [.stretch]) { server in
            #expect(try await server.ask(.get, "/train/figures").status == .ok)
            let home = try APIJSONCoding.decode(TrainHomePayload.self, from: await server.ask(.get, "/train").body)
            #expect(home == TrainHomePayload(schemaVersion: 1, parts: TrainParts([.stretch])))
        }
    }
}
