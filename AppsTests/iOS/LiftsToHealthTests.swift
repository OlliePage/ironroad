import Foundation
import HealthKit
import IronroadCore
import Testing

@testable import Ironroad

/// A lift is in Apple Health once, whatever happens on the way: a lost answer,
/// a locked iPhone, an app that closed between the saving and the noting of it.
@Suite("Lifts in Apple Health")
@MainActor
struct LiftsToHealthTests {
    nonisolated private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    private final class Health: LiftHealthKeeping {
        var isAllowed: Bool? = true
        var answersYes = true
        var isLocked = false
        /// Closes as Health has saved it, before anybody hears of it.
        var losesTheAnswer = false
        /// It says nothing about this one for as long as it is named here.
        var silentAbout: String?
        private(set) var asked = 0
        private(set) var lifts: [LiftForHealth] = []

        func ask() async {
            asked += 1
            isAllowed = answersYes
        }

        func holds(_ id: String) async throws -> Bool {
            await Task.yield()
            while silentAbout == id { try? await Task.sleep(for: .milliseconds(5)) }
            if isLocked { throw HKError(.errorDatabaseInaccessible) }
            return lifts.contains { $0.id == id }
        }

        func save(_ lift: LiftForHealth) async throws {
            await Task.yield()
            lifts.append(lift)
            if losesTheAnswer { throw HKError(.errorHealthDataUnavailable) }
        }
    }

    private final class Server: @unchecked Sendable {
        enum Answer { case scored, lost, noSignal, there }
        private let lock = NSLock()
        private var _answer = Answer.scored, _sent = 0
        var answer: Answer { get { lock.withLock { _answer } } set { lock.withLock { _answer = newValue } } }
        var sent: Int { lock.withLock { _sent } }

        func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
            func reply(_ status: Int, _ body: Data) -> (Data, URLResponse) {
                (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            guard request.url?.path == "/train/workouts" else {
                guard request.url?.path.hasPrefix("/train/routines") == true else { throw URLError(.notConnectedToInternet) }
                return try reply(200, APIJSONCoding.encode(LiftsToHealthTests.start))
            }
            if answer == .noSignal { throw URLError(.notConnectedToInternet) }
            lock.withLock { _sent += 1 }
            let workout = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: request.httpBody ?? Data())
            switch answer {
            case .lost: throw URLError(.networkConnectionLost)
            case .there where !workout.keepBoth:
                return try reply(409, APIJSONCoding.encode(AlreadyInLogPayload(
                    error: .init(code: "already_in_log", message: "There."), workoutID: "hevy", title: "Push", startedAt: six, endedAt: six + 60)))
            default:
                return try reply(200, APIJSONCoding.encode(LoggedWorkoutReceipt(
                    schemaVersion: 1, workoutID: LoggedWorkouts.workoutID(for: workout.id), state: .scored, duplicate: false, resultID: nil)))
            }
        }
    }

    nonisolated private static let start = TrainStartPayload(
        schemaVersion: 1, routineID: "push-a", title: "Push A",
        exercises: [.init(templateID: "press", title: "press", notes: nil, supersetID: nil, restSeconds: 90,
                          targets: [LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8)])],
        figures: .init(player: TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: 9, instant: six, bodyMassKilograms: 80, energyMultiplier: 1, trainingMultiplier: nil,
            comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []), exercises: [
                TrainExerciseFigures(templateID: "press", title: "press", entryKind: .weighted, activity: nil,
                                     shares: [.init(skill: "chest", share: 1)])]), lastXP: nil)

    @MainActor private final class Device {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("health-\(UUID().uuidString)", isDirectory: true)
        let defaults = UserDefaults(suiteName: "health-\(UUID().uuidString)")!
        let server = Server(), health = Health()
        var scope = "one", now = six
        var files: LiveWorkoutFiles { LiveWorkoutFiles(directory: folder) }
        var waiting: [LiftForHealth] { files.liftsForHealth(scope: "one") }

        /// The app, opened.
        func store() -> LiveWorkoutStore {
            let server = server
            return LiveWorkoutStore(.init(
                client: {
                    SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: self.scope, appWriteKey: "key-\(self.scope)",
                                    transport: { try await server.respond($0) })
                }, scope: { self.scope }, energy: { nil }, now: { self.now }, isReady: true, canLog: true, defaults: defaults, files: files,
                health: health))
        }

        /// One lift, saved. It gives what the server would be sent.
        func lift(in store: LiveWorkoutStore) async throws -> LoggedWorkoutSubmission {
            try await store.start(routineID: "push-a")
            store.log(.repetitions(8))
            now += 3_000
            await store.beginFinish()
            let workout = try #require(store.finish?.workout)
            let submission = try #require(workout.submission(finishedAt: now, keepBoth: false))
            _ = await store.save()
            await settle()
            return submission
        }

        /// Health is written to beside everything else.
        func settle() async { for _ in 0..<200 { await Task.yield() } }
    }

    @Test("A saved lift is in Health with its own times, however often the app opens again")
    func once() async throws {
        let device = Device(), store = device.store()
        let lift = try await device.lift(in: store)
        #expect(device.health.lifts == [.init(id: lift.id, startedAt: lift.startedAt, endedAt: lift.endedAt)])
        #expect(device.waiting.isEmpty)
        await store.sendUnsent()
        await device.store().sendUnsent()
        await device.settle()
        #expect(device.health.lifts.count == 1)
    }

    @Test("Health hears of it when the server has it, and not before")
    func afterTheServer() async throws {
        let device = Device(), store = device.store()
        device.server.answer = .noSignal
        _ = try await device.lift(in: store)
        #expect(device.health.lifts.isEmpty && device.waiting.isEmpty)
        device.server.answer = .scored
        await device.store().sendUnsent()
        await device.settle()
        #expect(device.health.lifts.count == 1)
    }

    @Test("A lost answer sends the lift twice and saves it once")
    func lostAnswer() async throws {
        let device = Device(), store = device.store()
        device.server.answer = .lost
        _ = try await device.lift(in: store)
        #expect(device.health.lifts.isEmpty)
        device.server.answer = .scored
        await store.sendUnsent()
        await device.settle()
        #expect(device.server.sent == 2 && device.health.lifts.count == 1)
    }

    @Test("Closed after Health saved it and before that was noted, it is not saved again")
    func closedBetween() async throws {
        let device = Device()
        device.health.losesTheAnswer = true
        _ = try await device.lift(in: device.store())
        #expect(device.health.lifts.count == 1 && device.waiting.count == 1)
        device.health.losesTheAnswer = false
        await device.store().sendUnsent()
        await device.settle()
        #expect(device.health.lifts.count == 1 && device.waiting.isEmpty)
    }

    @Test("Asked from two places at once it is still one")
    func atOnce() async throws {
        let device = Device()
        device.health.isLocked = true
        _ = try await device.lift(in: device.store())
        device.health.isLocked = false
        let lifts = LiftsToHealth(health: device.health, files: device.files)
        async let first: Void = lifts.save(scope: "one")
        async let second: Void = lifts.save(scope: "one")
        _ = await (first, second)
        #expect(device.health.lifts.count == 1)
    }

    @Test("A lift Health never answers about holds up no other, and is there once when the answer comes")
    func neverAnswers() async throws {
        let device = Device(), lifts = LiftsToHealth(health: device.health, files: device.files, wait: .milliseconds(20))
        for id in ["a", "b"] { try device.files.write(LiftForHealth(id: id, startedAt: Self.six, endedAt: Self.six + 60), scope: "one") }
        device.health.silentAbout = "a"
        await lifts.save(scope: "one")
        #expect(device.health.lifts.map(\.id) == ["b"] && device.waiting.map(\.id) == ["a"])
        // Asked for again while the first asking is still out.
        await lifts.save(scope: "one")
        device.health.silentAbout = nil
        for _ in 0..<400 where device.health.lifts.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        await lifts.save(scope: "one")
        #expect(device.health.lifts.map(\.id) == ["b", "a"] && device.waiting.isEmpty)
    }

    @Test("A locked iPhone keeps it for later, and the lift is paid all the same")
    func locked() async throws {
        let device = Device(), store = device.store()
        device.health.isLocked = true
        _ = try await device.lift(in: store)
        #expect(store.unsent.isEmpty && device.health.lifts.isEmpty && device.waiting.count == 1)
        if case .scored? = store.saved {} else { Issue.record("It was not paid: \(String(describing: store.saved))") }
        device.health.isLocked = false
        await store.sendUnsent()
        await device.settle()
        #expect(device.health.lifts.count == 1 && device.waiting.isEmpty)
    }

    @Test("Refused, the lift is saved here and Health is left alone")
    func refused() async throws {
        let device = Device(), store = device.store()
        (device.health.isAllowed, device.health.answersYes) = (nil, false)
        _ = try await device.lift(in: store)
        #expect(device.health.asked == 1 && device.health.lifts.isEmpty && device.waiting.isEmpty && store.unsent.isEmpty)
        store.leaveFinish()
        _ = try await device.lift(in: store)
        #expect(device.health.asked == 1)
    }

    @Test("A lift the player says is the same as another is not put in Health; one they keep as well is")
    func keepOne() async throws {
        let device = Device(), store = device.store()
        device.server.answer = .there
        let lift = try await device.lift(in: store)
        #expect(device.health.lifts.isEmpty && device.waiting.isEmpty)
        _ = await store.answer(lift.id, saveBoth: false)
        store.leaveFinish()
        let second = try await device.lift(in: store)
        _ = await store.answer(second.id, saveBoth: true)
        await device.settle()
        #expect(device.health.lifts.map(\.id) == [second.id])
    }

    @Test("Another player's lift waits for them")
    func anotherPlayer() async throws {
        let device = Device(), store = device.store()
        device.health.isLocked = true
        _ = try await device.lift(in: store)
        device.health.isLocked = false
        device.scope = "two"
        store.accountChanged()
        await store.sendUnsent()
        await device.settle()
        #expect(device.health.lifts.isEmpty && device.waiting.count == 1)
    }

    @Test("Read back from Health it is neither cardio nor a diary's outing, so it is paid once")
    func notPaidAgain() {
        let lift = HKWorkout(activityType: LiftHealthWriter.activity, start: Self.six, end: Self.six + 3_000)
        #expect(HealthWorkoutMapping.workout(from: lift) == nil)
        #expect(HealthKitDiaryOutingClient.kind(for: LiftHealthWriter.activity) == nil)
    }
}
