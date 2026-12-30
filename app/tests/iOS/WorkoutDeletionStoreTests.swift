import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Deleting one workout from the Log", .serialized)
@MainActor
struct WorkoutDeletionStoreTests {
    private actor Server: WorkoutDeletionAPI {
        private(set) var asked: [String] = []
        private(set) var deleted: [String] = []
        private var arrived = 0
        private var refusal: (any Error)?
        private var losesTheAnswer = false
        private var held: CheckedContinuation<Void, Never>?
        private var holds = false

        func refuse(_ error: (any Error)?) { refusal = error }
        func arrive() { arrived += 1 }
        /// It does what it is told, and the answer never comes.
        func loseTheAnswer() { losesTheAnswer = true }
        func hold() { holds = true }
        func isHolding() -> Bool { held != nil }
        func letGo() { holds = false; held?.resume(); held = nil }

        private var stamp: String { "stamp-\(arrived)" }
        private func check(_ name: String, _ stamp: String? = nil) throws {
            if let refusal { throw refusal }
            if deleted.contains(name) { throw PlayerDataRefusal.nothingThere }
            if let stamp, stamp != self.stamp { throw PlayerDataRefusal.changedSinceAsked }
        }
        private func delete(_ name: String, _ stamp: String) throws {
            try check(name, stamp)
            deleted.append(name)
            if losesTheAnswer { losesTheAnswer = false; throw SkillsAPIError.transport }
        }
        private func workout(_ id: String) -> WorkoutDeletionPayload {
            WorkoutDeletionPayload(workoutID: id, title: "Push A", endedAt: Date(timeIntervalSince1970: 1_798_459_200), xpBefore: 900,
                                   xpAfter: 600 - Double(arrived), stamp: stamp)
        }
        private var hidden: HiddenWorkoutsPayload {
            HiddenWorkoutsPayload(count: 3, firstAt: Date(timeIntervalSince1970: 1), lastAt: Date(timeIntervalSince1970: 2), stamp: stamp)
        }

        func deletionPreview(ofWorkout id: String) async throws -> WorkoutDeletionPayload {
            asked.append(id)
            try check(id)
            let answer = workout(id)
            if holds { await withCheckedContinuation { held = $0 } }
            return answer
        }
        func delete(workout id: String, stamp: String) async throws -> WorkoutDeletionPayload { try delete(id, stamp); return workout(id) }
        func hiddenWorkouts() async throws -> HiddenWorkoutsPayload { asked.append("hidden"); try check("hidden"); return hidden }
        func deleteHiddenWorkouts(stamp: String) async throws -> HiddenWorkoutsPayload { try delete("hidden", stamp); return hidden }
    }

    private let settings = ConnectionSettings.preview()
    private func store(_ server: Server) -> WorkoutDeletionStore { WorkoutDeletionStore(settings: settings, clientProvider: { server }) }

    private func asked(_ store: WorkoutDeletionStore) throws -> WorkoutDeletionPayload {
        guard case .question(.one(let answer)) = store.stage else { throw PlayerDataRefusal.nothingThere }
        return answer
    }

    @Test("A ride's heart rate, which is on this iPhone alone, goes with it, and only once it is gone from the server")
    func heartGoesToo() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("deletion-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let hearts = HeartTraceFiles(folder: folder), scope = settings.accountScope, start = Date(timeIntervalSince1970: 1_798_000_000)
        for name in ["w1", "w2"] {
            let ride = RunBody(runID: UUID(), activity: .cycling, isIndoor: true, plannedMetres: nil, startedAt: start, distanceSource: .typed)
            for second in 0...300 { hearts.add(.init(raceSeconds: Double(second), beats: 150), to: ride.runID, scope: scope) }
            hearts.keep(ride, until: start + 300, scope: scope)
            hearts.name(ride.runID, name, scope: scope)
        }
        let server = Server(), store = WorkoutDeletionStore(settings: settings, clientProvider: { server }, hearts: hearts)
        await store.ask(.one(id: "w1"))
        #expect(hearts.rides(scope: scope).count == 2)
        await store.delete()
        #expect(store.stage == .done && hearts.rides(scope: scope).map(\.activityID) == ["w2"])
    }

    @Test("Nothing goes until the player has read what would and has said yes")
    func asksFirst() async throws {
        let server = Server(), store = store(server)
        await store.delete()
        #expect(store.stage == .closed && !store.isAskingAboutOne, "there is no question to say yes to")
        await store.ask(.one(id: "w1"))
        #expect(try asked(store).xpAfter == 600)
        #expect(store.isAskingAboutOne)
        store.keep()
        await store.delete()
        #expect(store.stage == .closed && !store.isAskingAboutOne)
        #expect(await server.deleted.isEmpty)

        await store.ask(.one(id: "w1"))
        await store.delete()
        #expect(store.stage == .done && store.subject == .one(id: "w1"))
        #expect(await server.deleted == ["w1"])
    }

    @Test("If something has changed since, nothing goes and the new figures are shown")
    func asksAgain() async throws {
        let server = Server(), store = store(server)
        await store.ask(.one(id: "w1"))
        await server.arrive()
        await store.delete()
        #expect(try asked(store).xpAfter == 599)
        #expect(store.problem == DataDeletionCopy.refused(.changedSinceAsked))
        #expect(await server.deleted.isEmpty)
        await store.delete()
        #expect(store.stage == .done)
    }

    @Test("When the answer is lost the player is told so, and asking again finds it gone")
    func answerLost() async {
        let server = Server(), store = store(server)
        await store.ask(.one(id: "w1"))
        await server.loseTheAnswer()
        await store.delete()
        #expect(store.stage == .closed && store.isAskingAboutOne && store.problem == DataDeletionCopy.noAnswer)
        await store.ask(.one(id: "w1"))
        #expect(store.stage == .done)
        #expect(await server.deleted == ["w1"], "once")
    }

    @Test("A refusal is said as it is, and the question can be put away")
    func refused() async {
        let server = Server(), store = store(server)
        await server.refuse(PlayerDataRefusal.fightIsOpen)
        await store.ask(.one(id: "w1"))
        #expect(store.stage == .closed && store.problem == DataDeletionCopy.refused(.fightIsOpen))
        store.keep()
        #expect(store.subject == nil && store.problem == nil)
        await server.refuse(SkillsAPIError.transport)
        await store.ask(.one(id: "w1"))
        #expect(store.problem == DataDeletionCopy.noSignal)
    }

    @Test("Put away while the figures are being worked out, the question does not come back")
    func putAwayEarly() async {
        let server = Server(), store = store(server)
        await server.hold()
        let asking = Task { await store.ask(.one(id: "w1")) }
        while await !server.isHolding() { await Task.yield() }
        store.keep()
        await server.letGo()
        await asking.value
        #expect(store.stage == .closed && store.subject == nil)
    }

    @Test("Those the Log hid are counted and nothing more, until the player asks and says yes")
    func hidden() async {
        let server = Server(), store = store(server)
        await store.countHidden()
        #expect(store.hidden?.count == 3 && store.stage == .closed && !store.isAskingAboutOne)
        await store.ask(.hidden)
        store.keep()
        #expect(await server.deleted.isEmpty)
        #expect(store.hidden?.count == 3)
        await store.ask(.hidden)
        #expect(!store.isAskingAboutOne, "the Log's question stays shut")
        await store.delete()
        #expect(store.stage == .done)
        #expect(await server.deleted == ["hidden"])

        let next = self.store(server)
        await next.countHidden()
        #expect(next.hidden == nil, "there are none, so Settings says nothing")
    }

    @Test("An answer for the player before is dropped when somebody else signs in")
    func anotherPlayer() async throws {
        let suite = "WorkoutDeletionStoreTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
            bundledCredentials: { _ in nil }, phoneProfileLoader: { .missing }, phoneProfileWriter: { _ in 0 })
        let server = Server(), store = WorkoutDeletionStore(settings: settings, clientProvider: { server })
        await store.countHidden()
        await server.hold()
        let asking = Task { await store.ask(.one(id: "w1")) }
        while await !server.isHolding() { await Task.yield() }
        #expect(settings.save(serverURLString: "https://deletion-test.invalid", readKey: "somebody-else"))
        await server.letGo()
        await asking.value
        #expect(store.stage == .closed && store.subject == nil && store.hidden == nil)
        await store.delete()
        #expect(await server.deleted.isEmpty)
    }

    @Test("Both are asked for under the player's data, and deleting sends the stamp with the key that may write")
    func addresses() async throws {
        let answer = WorkoutDeletionPayload(workoutID: "activity-health-a1", title: "Run", endedAt: Date(timeIntervalSince1970: 1_798_459_200),
                                            xpBefore: 2, xpAfter: 1, stamp: "s 1")
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write",
            transport: { request in
                let isAsking = request.httpMethod == "GET"
                #expect(request.url?.path == "/my-data/workouts/activity-health-a1")
                #expect(request.value(forHTTPHeaderField: "Authorization") == (isAsking ? "read" : "write"))
                #expect(request.url?.query == (isAsking ? nil : "stamp=s%201"))
                return (try APIJSONCoding.encode(answer), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            })
        #expect(try await client.deletionPreview(ofWorkout: "activity-health-a1") == answer)
        #expect(try await client.delete(workout: "activity-health-a1", stamp: "s 1") == answer)

        let fighting = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write",
            transport: { request in
                #expect(request.url?.path == "/my-data/hidden-workouts")
                return (Data(#"{"error":{"code":"fight_is_open","message":"Finish your fight first."}}"#.utf8),
                        HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!)
            })
        await #expect(throws: PlayerDataRefusal.fightIsOpen) { try await fighting.hiddenWorkouts() }
    }
}
