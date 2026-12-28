import Foundation
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Logging
import Testing

@testable import IronroadServer

/// Making, changing, deleting and bringing back a routine, on a whole server
/// over a real database. What the routine is then used for is
/// `OwnRoutineLibraryTests`'s business.
@Suite("Own routine routes")
struct OwnRoutineRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static let id = "ir-3f2504e0-4f89-41d3-9a0c-0305e82c33aa"

    /// Two exercises of three sets, whose keys repeat in the body.
    private static func routine(_ title: String = "Push A", id: String = id) -> RoutineDocument {
        RoutineDocument(id: id, title: title, createdAt: now, exercises: ["train-press", "train-dip"].map { exercise in
            .init(templateID: exercise, title: exercise, restSeconds: 90,
                  sets: (0..<3).map { _ in .init(set: LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8)) })
        })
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
                headers: [.authorization: method == .get ? OwnRoutineRouteTests.readKey : OwnRoutineRouteTests.writeKey],
                body: body.map { ByteBuffer(bytes: $0) }) { ($0.status, Data(buffer: $0.body)) }
        }
        func put(_ routine: RoutineDocument, base: Int = 0, to id: String = OwnRoutineRouteTests.id) async throws
            -> (status: HTTPResponse.Status, body: Data) {
            try await ask(.put, "/train/routines/\(id)", APIJSONCoding.encode(RoutineSaveRequest(baseRevision: base, routine: routine)))
        }
        func home() async throws -> TrainHomePayload { try await APIJSONCoding.decode(TrainHomePayload.self, from: ask(.get, "/train").body) }
        func expect(_ status: HTTPResponse.Status, _ code: String, _ answer: (status: HTTPResponse.Status, body: Data),
                    sourceLocation: SourceLocation = #_sourceLocation) throws {
            let said = try APIJSONCoding.decode(Refusal.self, from: answer.body).error.code
            #expect(answer.status == status && said == code, "\(answer.status) \(said)", sourceLocation: sourceLocation)
        }
    }

    private func withServer(parts: Set<TrainPart> = [.lift],
                            _ body: @escaping @Sendable (Server) async throws -> Void) async throws {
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
                archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("routines-\(UUID().uuidString)"),
                activityScoringEnabled: true),
            fetchWorkout: { _ in throw CancellationError() }, currentUser: SingleOwnerUserResolver(), now: { Self.now },
            xpForecast: forecast, trainParts: parts, logger: Logger(label: "test.own-routines"))
        try await Application(router: composition.router).test(.router) { client in
            try await body(Server(client: client, stores: set))
        }
    }

    @Test("A routine is made, changed from the copy that was read, and started")
    func saved() async throws {
        try await withServer { server in
            let first = try await server.put(Self.routine())
            #expect(first.status == .ok)
            #expect(try APIJSONCoding.decode(RoutinePayload.self, from: first.body).routine.revision == 1)
            #expect(try await server.put(Self.routine("Push B"), base: 1).status == .ok)
            let late = try await server.put(Self.routine("Push C"), base: 1)
            try server.expect(.conflict, "routine_changed", late)
            let newest = try APIJSONCoding.decode(RoutineChangedPayload.self, from: late.body).routine
            #expect(newest.title == "Push B" && newest.revision == 2)
            #expect(try await server.home().routines.map(\.title) == ["Push B"])
            let start = try await APIJSONCoding.decode(TrainStartPayload.self, from: server.ask(.get, "/train/routines/\(Self.id)").body)
            #expect(start.document?.title == "Push B" && start.exercises.map(\.targets.count) == [3, 3])
        }
    }

    @Test("One deleted can be brought back, and a ready-made one too")
    func deleted() async throws {
        try await withServer { server in
            _ = try await server.put(Self.routine())
            for _ in 0..<2 { #expect(try await server.ask(.delete, "/train/routines/\(Self.id)").status == .noContent) }
            try await server.expect(.notFound, "routine_not_found", server.put(Self.routine(), base: 1))
            #expect(try await server.home().routines.map(\.title) == ["Push", "Pull", "Legs"])
            #expect(try await server.ask(.delete, "/train/routines/starter-push").status == .noContent)
            #expect(try await server.home().routines.map(\.title) == ["Pull", "Legs"])
            #expect(try await server.ask(.post, "/train/routines/starter-push/restore").status == .ok)
            #expect(try await server.home().routines.count == 3)
            let back = try await server.ask(.post, "/train/routines/\(Self.id)/restore")
            #expect(back.status == .ok)
            #expect(try APIJSONCoding.decode(RoutinePayload.self, from: back.body).routine.revision == 1)
            #expect(try await server.home().routines.map(\.title) == ["Push A"])
            let nobody = "/train/routines/\(RoutineDocument.newID())"
            try await server.expect(.notFound, "routine_not_found", server.ask(.delete, nobody))
            try await server.expect(.notFound, "routine_not_found", server.ask(.post, nobody + "/restore"))
        }
    }

    @Test("Nothing but a valid routine of the player's own is taken")
    func refused() async throws {
        try await withServer { server in
            try await server.expect(.badRequest, "routine_invalid", server.ask(.put, "/train/routines/\(Self.id)", Data("{}".utf8)))
            try await server.expect(.badRequest, "routine_invalid", server.put(Self.routine(String(repeating: "a", count: 61))))
            try await server.expect(.badRequest, "routine_invalid", server.put(Self.routine(), to: RoutineDocument.newID()))
            for id in ["starter-push", "b459cba5-0c4b-4f1e-9f0c-1a2b3c4d5e6f"] {
                try await server.expect(.badRequest, "routine_invalid", server.put(Self.routine(id: id), to: id))
            }
            let long = String(repeating: "a", count: 129)
            try await server.expect(.badRequest, "routine_invalid", server.ask(.delete, "/train/routines/\(long)"))
            try await server.expect(.badRequest, "routine_invalid", server.ask(.post, "/train/routines/\(long)/restore"))
            let huge = Data(repeating: UInt8(ascii: " "), count: RoutineDocument.maximumBodyBytes + 1)
            try await server.expect(.contentTooLarge, "payload_too_large", server.ask(.put, "/train/routines/\(Self.id)", huge))
            #expect(try await server.stores.ownRoutines.live(for: .owner).isEmpty)
        }
    }

    @Test("Five hundred sets, the most there can be, fit in one body")
    func theLargest() async throws {
        let exercises = (0..<17).map { index in
            RoutineDocument.Exercise(templateID: "79D0BB3A", title: "Single Arm Lateral Raise (Cable)", restSeconds: 600,
                                     sets: (0..<(index == 16 ? 20 : 30)).map { _ in
                .init(set: LoggedSet(kind: "warmup", weightKilograms: 102.5, repetitions: 12), weightTypedAt: Self.now)
            })
        }
        try await withServer { server in
            let whole = RoutineDocument(id: Self.id, title: "Everything", createdAt: Self.now, exercises: exercises)
            let answer = try await server.put(whole)
            #expect(answer.status == .ok)
        }
    }

    @Test("Switched off, all three say to try again later, and keep nothing")
    func switchedOff() async throws {
        try await withServer(parts: [.run]) { server in
            for answer in [try await server.put(Self.routine()), try await server.ask(.delete, "/train/routines/\(Self.id)"),
                           try await server.ask(.post, "/train/routines/\(Self.id)/restore")] {
                try server.expect(.serviceUnavailable, "service_unavailable", answer)
            }
            #expect(try await server.stores.ownRoutines.live(for: .owner).isEmpty)
        }
    }
}
