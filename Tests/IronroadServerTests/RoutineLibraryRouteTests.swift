import Foundation
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Logging
import Testing

@testable import IronroadServer

/// Moving any routine, deleting one of Hevy's, and answering Hevy's newer
/// version, on a whole server over a real database.
@Suite("Routine library routes")
struct RoutineLibraryRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)

    private static func hevys(_ id: String, _ title: String, sets: Int = 3, updated: String? = "one") -> HevyRoutine {
        HevyRoutine(id: id, title: title, folderID: 1, updatedAt: updated, exercises: [
            HevyRoutineExercise(title: "Press", exerciseTemplateID: "press", restSeconds: 90,
                                sets: Array(repeating: HevyRoutineSet(type: .normal, weightKg: 80, reps: 8), count: sets))])
    }

    private struct Server: Sendable {
        let client: any TestClientProtocol
        let stores: SQLiteStoreSet

        func ask(_ method: HTTPRequest.Method, _ uri: String, _ body: String? = nil) async throws -> (status: HTTPResponse.Status, body: Data) {
            try await client.execute(uri: "/train/routines/" + uri, method: method,
                headers: [.authorization: method == .get ? RoutineLibraryRouteTests.readKey : RoutineLibraryRouteTests.writeKey],
                body: body.map { ByteBuffer(string: $0) }) { ($0.status, Data(buffer: $0.body)) }
        }
        func move(_ id: String, _ request: RoutineMoveRequest) async throws -> (status: HTTPResponse.Status, body: Data) {
            try await ask(.put, id + "/folder", String(decoding: APIJSONCoding.encode(request), as: UTF8.self))
        }
        func take(_ routines: [HevyRoutine]) async throws {
            _ = try await stores.ownRoutines.take(
                HevyRoutineLibrary(routines: routines, folders: [.init(id: 1, index: 0, title: "Split")], fetchedAt: RoutineLibraryRouteTests.now), for: .owner)
        }
        /// The player's own version of one of Hevy's, as the phone sends it.
        func change(_ id: String) async throws -> String {
            var mine = try #require(APIJSONCoding.decode(TrainStartPayload.self, from: await ask(.get, id).body).document)
                .ownVersion(at: RoutineLibraryRouteTests.now)
            mine.title = "Mine"
            let body = try APIJSONCoding.encode(RoutineSaveRequest(baseRevision: 0, routine: mine))
            #expect(try await ask(.put, mine.id, String(decoding: body, as: UTF8.self)).status == .ok)
            return mine.id
        }
        func titles() async throws -> [String] {
            try await client.execute(uri: "/train", method: .get, headers: [.authorization: RoutineLibraryRouteTests.readKey]) {
                try APIJSONCoding.decode(TrainHomePayload.self, from: Data(buffer: $0.body)).routines.map(\.title)
            }
        }
        func expect(_ status: HTTPResponse.Status, _ code: String, _ answer: (status: HTTPResponse.Status, body: Data),
                    sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(answer.status == status && String(decoding: answer.body, as: UTF8.self).contains("\"code\":\"\(code)\""),
                    "\(answer.status) \(String(decoding: answer.body, as: UTF8.self))", sourceLocation: sourceLocation)
        }
    }

    private func withServer(parts: Set<TrainPart> = [.lift], _ body: @escaping @Sendable (Server) async throws -> Void) async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: Self.readKey, at: Self.now)
        let press = HevyExerciseTemplate(id: "press", title: "Press", type: "weight_reps", primaryMuscleGroup: .chest,
                                         secondaryMuscleGroups: [], isCustom: false)
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { Self.now }, projectionBodyMassResolver: { _, _, _ in 80 },
            refreshExerciseTemplates: { [press] })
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
                archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)"),
                activityScoringEnabled: true),
            fetchWorkout: { _ in throw CancellationError() }, currentUser: SingleOwnerUserResolver(), now: { Self.now },
            xpForecast: forecast, trainParts: parts, logger: Logger(label: "test.routine-library"))
        try await Application(router: composition.router).test(.router) { client in
            let server = Server(client: client, stores: set)
            try await server.take([Self.hevys("push", "Push"), Self.hevys("legs", "Legs")])
            try await body(server)
        }
    }

    @Test("A routine goes into a new folder, one that is there, or none, and the answer says where it is")
    func moving() async throws {
        try await withServer { (server: Server) async throws in
            func moved(_ id: String, _ place: RoutineMoveRequest.Place) async throws -> RoutineFolder? {
                let answer = try await server.move(id, .init(place: place))
                #expect(answer.status == .ok)
                return try APIJSONCoding.decode(RoutineMovedPayload.self, from: answer.body).folder
            }
            #expect(try await moved("push", .new("Winter block")) == RoutineFolder(folderID: -1, title: "Winter block", count: 1))
            #expect(try await moved("legs", .folder(-1)) == RoutineFolder(folderID: -1, title: "Winter block", count: 2))
            #expect(try await moved("push", .none) == nil)
        }
    }

    @Test("A move that makes no sense is refused, and moves nothing")
    func badMoves() async throws {
        try await withServer { (server: Server) async throws in
            let before = try await server.stores.ownRoutines.library(for: .owner)
            try await server.expect(.notFound, "routine_not_found", server.move("nobody", .init(place: .none)))
            try await server.expect(.notFound, "folder_not_found", server.move("push", .init(place: .folder(99))))
            try await server.expect(.badRequest, "routine_invalid", server.move("push", .init(place: .new("  "))))
            for body in ["{}", #"{"schemaVersion":1,"place":"shelf"}"#, #"{"schemaVersion":1,"place":"folder"}"#,
                         #"{"schemaVersion":2,"place":"none"}"#, #"{"schemaVersion":1,"place":"none","extra":1}"#] {
                try await server.expect(.badRequest, "routine_invalid", server.ask(.put, "push/folder", body))
            }
            try await server.expect(.contentTooLarge, "payload_too_large", server.ask(
                .put, "push/folder", String(repeating: " ", count: RoutineMoveRequest.maximumBodyBytes + 1)))
            #expect(try await server.stores.ownRoutines.library(for: .owner) == before)
        }
    }

    @Test("One of Hevy's is deleted and brought back like any other")
    func deletingHevys() async throws {
        try await withServer { (server: Server) async throws in
            for _ in 0..<2 { #expect(try await server.ask(.delete, "push").status == .noContent) }
            #expect(try await server.titles() == ["Legs"])
            let back = try await server.ask(.post, "push/restore")
            #expect(back.status == .ok)
            #expect(try APIJSONCoding.decode(RoutinePayload.self, from: back.body).routine.title == "Push")
            #expect(try await server.titles() == ["Push", "Legs"])
        }
    }

    /// The app from before the library says "The one from Hevy is back." when it deletes a version.
    @Test("An app that does not ask for Hevy's to go deletes only the player's version")
    func deletingFromAnOlderApp() async throws {
        try await withServer { (server: Server) async throws in
            let own = try await server.change("push")
            #expect(try await server.ask(.delete, own).status == .noContent)
            #expect(try await server.titles() == ["Push", "Legs"])
            #expect(try await server.ask(.post, own + "/restore").status == .ok)
            #expect(try await server.titles() == ["Mine", "Legs"])
            #expect(try await server.ask(.delete, own + "?hevys=true").status == .noContent)
            #expect(try await server.titles() == ["Legs"])
        }
    }

    @Test("Hevy's newer version is read, kept waiting, and taken once")
    func hevysVersion() async throws {
        try await withServer { (server: Server) async throws in
            let own = try await server.change("push")
            for id in ["push", own, "legs", "nobody"] { try await server.expect(.notFound, "routine_not_found", server.ask(.get, id + "/hevy")) }
            try await server.take([Self.hevys("push", "Push B", sets: 4, updated: "two"), Self.hevys("legs", "Legs")])
            let version = try APIJSONCoding.decode(HevyVersionPayload.self, from: await server.ask(.get, own + "/hevy").body)
            #expect(version.revision == "two" && version.start.title == "Push B" && version.start.exercises.map(\.targets.count) == [4])
            #expect(version.start.document?.exercises[0].sets.count == 4 && version.start.document?.isOwn == false)
            #expect(try await server.titles() == ["Mine", "Legs"])

            try await server.expect(.conflict, "routine_changed", server.ask(.put, own + "/hevy", #"{"schemaVersion":1,"takes":true,"revision":"one"}"#))
            #expect(try await server.ask(.put, own + "/hevy", #"{"schemaVersion":1,"takes":true,"revision":"two"}"#).status == .noContent)
            #expect(try await server.titles() == ["Push B", "Legs"])
            #expect(try await server.ask(.post, own + "/restore").status == .ok)
            #expect(try await server.titles() == ["Mine", "Legs"])
        }
    }

    @Test("Keeping the player's own puts Hevy's away, a version with no time of change included")
    func keepingMine() async throws {
        try await withServer { (server: Server) async throws in
            let own = try await server.change("push")
            try await server.take([Self.hevys("push", "Push B", updated: nil), Self.hevys("legs", "Legs")])
            #expect(try APIJSONCoding.decode(HevyVersionPayload.self, from: await server.ask(.get, "push/hevy").body).revision == "")
            #expect(try await server.ask(.put, own + "/hevy", #"{"schemaVersion":1,"takes":false,"revision":""}"#).status == .noContent)
            #expect(try await server.titles() == ["Mine", "Legs"])
            try await server.expect(.notFound, "routine_not_found", server.ask(.get, own + "/hevy"))
            try await server.expect(.badRequest, "routine_invalid", server.ask(.put, own + "/hevy", "{}"))
        }
    }

    @Test("Switched off, all of it says to try again later")
    func switchedOff() async throws {
        try await withServer(parts: [.run]) { (server: Server) async throws in
            for answer in [try await server.move("push", .init(place: .none)), try await server.ask(.get, "push/hevy"),
                           try await server.ask(.put, "push/hevy", #"{"schemaVersion":1,"takes":true,"revision":"two"}"#)] {
                server.expect(.serviceUnavailable, "service_unavailable", answer)
            }
        }
    }
}
