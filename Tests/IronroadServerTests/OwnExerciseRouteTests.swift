import Foundation
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Logging
import Testing

@testable import IronroadServer

/// Making, correcting and removing an exercise, and what the list, the figures
/// and START then say, on a whole server over a real database.
@Suite("Own exercise routes")
struct OwnExerciseRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static let id = "own-3f2504e0-4f89-41d3-9a0c-0305e82c33aa"
    private static let routineID = "ir-3f2504e0-4f89-41d3-9a0c-0305e82c33aa"

    private static func exercise(_ name: String = "Dragon flag", counted: OwnExercise.Counted = .weightAndRepetitions) -> OwnExercise {
        OwnExercise(id: id, name: name, main: .core, others: [.back, .biceps], counted: counted)
    }

    private struct Refusal: Decodable {
        struct Failure: Decodable { let code: String, reason: String? }
        let error: Failure
    }

    private struct Server: Sendable {
        let client: any TestClientProtocol
        let stores: SQLiteStoreSet

        func ask(_ method: HTTPRequest.Method, _ uri: String, _ body: Data? = nil) async throws -> (status: HTTPResponse.Status, body: Data) {
            try await client.execute(uri: uri, method: method,
                headers: [.authorization: method == .get ? OwnExerciseRouteTests.readKey : OwnExerciseRouteTests.writeKey],
                body: body.map { ByteBuffer(bytes: $0) }) { ($0.status, Data(buffer: $0.body)) }
        }
        func put(_ exercise: OwnExercise, to id: String = OwnExerciseRouteTests.id) async throws -> (status: HTTPResponse.Status, body: Data) {
            try await ask(.put, "/train/exercises/\(id)", APIJSONCoding.encode(OwnExercisePayload(exercise: exercise)))
        }
        func remove() async throws -> HTTPResponse.Status { try await ask(.delete, "/train/exercises/\(OwnExerciseRouteTests.id)").status }
        func list() async throws -> [TrainExerciseListing] {
            try await APIJSONCoding.decode(TrainExerciseListPayload.self, from: ask(.get, "/train/exercises").body).exercises
        }
        func expect(_ status: HTTPResponse.Status, _ code: String, reason: String? = nil, _ answer: (status: HTTPResponse.Status, body: Data),
                    sourceLocation: SourceLocation = #_sourceLocation) throws {
            let said = try APIJSONCoding.decode(Refusal.self, from: answer.body).error
            #expect(answer.status == status && said.code == code && said.reason == reason, "\(answer.status) \(said)", sourceLocation: sourceLocation)
        }
    }

    private func withServer(parts: Set<TrainPart> = [.lift], _ body: @escaping @Sendable (Server) async throws -> Void) async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: Self.readKey, at: Self.now)
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { Self.now }, projectionBodyMassResolver: { _, _, _ in 80 },
            refreshExerciseTemplates: { [] })
        let forecast = XPForecastService(
            store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }), templates: set.exerciseTemplates,
            fetchLibrary: { HevyRoutineLibrary(routines: [], folders: [], fetchedAt: $0) }, connection: "test",
            configuredBodyMassKilograms: 80, now: { Self.now }, playerTemplates: set.stores.playerTemplates,
            ownRoutines: set.ownRoutines, workouts: set.loggedWorkouts)
        let composition = try await ServerComposition.build(
            stores: set.stores,
            settings: ServerSettings(
                webhookSecret: "hook", webhookPath: "/webhooks/hevy", readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey,
                bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("exercises-\(UUID().uuidString)"),
                activityScoringEnabled: true),
            fetchWorkout: { _ in throw CancellationError() }, currentUser: SingleOwnerUserResolver(), now: { Self.now },
            xpForecast: forecast, trainParts: parts, logger: Logger(label: "test.own-exercises"))
        try await Application(router: composition.router).test(.router) { client in
            try await body(Server(client: client, stores: set))
        }
    }

    @Test("One is made, is in the list, can be corrected, removed and brought back")
    func saved() async throws {
        try await withServer { server in
            let made = try await server.put(Self.exercise("  Dragon flag "))
            #expect(made.status == .ok)
            #expect(try APIJSONCoding.decode(OwnExercisePayload.self, from: made.body).exercise == Self.exercise())
            #expect(try await server.list().compactMap(\.own) == [Self.exercise()])
            #expect(try await server.put(Self.exercise("Dragon")).status == .ok)
            #expect(try await server.list().map(\.title) == ["Dragon"])
            for _ in 0..<2 { #expect(try await server.remove() == .noContent) }
            #expect(try await server.list().isEmpty)
            #expect(try await server.put(Self.exercise("Dragon")).status == .ok)
            #expect(try await server.list().count == 1)
        }
    }

    @Test("What cannot be kept says why")
    func refused() async throws {
        try await withServer { server in
            _ = try await server.put(Self.exercise())
            try await server.expect(.conflict, "counted_is_fixed", server.put(Self.exercise(counted: .time)))
            try await server.expect(.badRequest, "exercise_invalid", reason: "name", server.put(Self.exercise(" ")))
            try await server.expect(.badRequest, "exercise_invalid", reason: "id", server.put(Self.exercise(), to: "own-other"))
            let body = String(decoding: try APIJSONCoding.encode(OwnExercisePayload(exercise: Self.exercise())), as: UTF8.self)
            for wrong in [body.replacingOccurrences(of: "\"core\"", with: "\"wings\""), body.replacingOccurrences(of: "\"schemaVersion\":1", with: "\"schemaVersion\":2"),
                          body.replacingOccurrences(of: "{\"exercise\"", with: "{\"extra\":1,\"exercise\""), "{}"] {
                #expect(wrong != body)
                try await server.expect(.badRequest, "exercise_invalid", server.ask(.put, "/train/exercises/\(Self.id)", Data(wrong.utf8)))
            }
            try await server.expect(.contentTooLarge, "payload_too_large", server.put(Self.exercise(String(repeating: "a", count: 4_100))))
            try await server.expect(.notFound, "exercise_not_found", server.ask(.delete, "/train/exercises/own-other"))
            for index in 1..<OwnExercise.maximumKept {
                _ = try await server.stores.ownExercises.save(OwnExercise(name: "\(index)", main: .core, counted: .time), at: Self.now, for: .owner)
            }
            let more = OwnExercise(name: "One more", main: .core, counted: .time)
            try await server.expect(.conflict, "too_many_exercises", server.put(more, to: more.id))
            #expect(try await server.list().count == OwnExercise.maximumKept)
        }
    }

    @Test("A routine and a workout under way know it by its name today, removed or not")
    func named() async throws {
        try await withServer { server in
            _ = try await server.put(Self.exercise())
            let sets = [RoutineDocument.PlannedSet(set: LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 8))]
            let routine = RoutineDocument(id: Self.routineID, title: "Core", createdAt: Self.now, exercises: [
                .init(templateID: Self.id, title: "Dragon flag", restSeconds: 90, sets: sets)])
            #expect(try await server.ask(.put, "/train/routines/\(Self.routineID)",
                                         APIJSONCoding.encode(RoutineSaveRequest(baseRevision: 0, routine: routine))).status == .ok)
            _ = try await server.put(Self.exercise("Bench Press (Barbell)"))
            #expect(try await server.remove() == .noContent)

            let start = try await APIJSONCoding.decode(TrainStartPayload.self, from: server.ask(.get, "/train/routines/\(Self.routineID)").body)
            #expect(start.exercises.map(\.title) == ["Bench Press (Barbell)"] && start.document?.exercises.map(\.title) == ["Bench Press (Barbell)"])
            #expect(start.exercises[0].targets.map(\.weightKilograms) == [60])
            let asked = try await APIJSONCoding.decode(TrainFiguresPayload.self, from: server.ask(.get, "/train/figures?ids=\(Self.id)").body)
            for figures in [start.figures.exercises, asked.exercises] {
                let figure = try #require(figures.first)
                #expect(figure.title == "Bench Press (Barbell)" && figure.shortName == nil && figure.mark == nil && !figure.needsWeight)
                #expect(Dictionary(uniqueKeysWithValues: figure.shares.map { ($0.skill, $0.share) }) == ["core": 1, "back": 0.33, "biceps": 0.33])
            }
        }
    }

    @Test("Until the server lets workouts be logged here, there is nothing to make one for")
    func off() async throws {
        try await withServer(parts: []) { server in
            try await server.expect(.serviceUnavailable, "service_unavailable", server.put(Self.exercise()))
            try await server.expect(.serviceUnavailable, "service_unavailable", server.ask(.delete, "/train/exercises/\(Self.id)"))
            #expect(try await server.stores.ownExercises.listed(for: .owner).isEmpty)
        }
    }
}
