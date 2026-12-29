import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// The result of one workout, asked for by itself.
@MainActor
@Suite("The result of one workout on the Watch", .serialized)
struct WatchWorkoutResultTests {
    private let url = URL(string: "https://a.invalid/api")!
    private let wire = ResultWire()

    private func read(_ workoutID: String) async throws -> ProgressionInboxItem? {
        try await WatchWorkoutResult.read(url, "a-read", workoutID) { try await wire.send($0) }
    }

    @Test("The workout names its result, and that one is read, with the read key")
    func namedByItsWorkout() async throws {
        let outcome = try watchLevelOutcome(), workoutID = try #require(outcome.workoutID)
        await wire.hold(outcome, named: true)
        #expect(try await read(workoutID) == .outcome(outcome))
        #expect(await wire.sent == ["GET /api/workouts/\(workoutID) a-read", "GET /api/outcomes/\(outcome.id) a-read"])
    }

    @Test("A workout without one, and a server that does not name it, have nothing more to ask")
    func notNamed() async throws {
        let outcome = try watchLevelOutcome()
        await wire.hold(outcome, named: false)
        #expect(try await read(#require(outcome.workoutID)) == nil)
        #expect(await wire.sent.count == 1)
    }

    @Test("What is already here is not asked for, and what is asked for must be the workout's own")
    func theStoreAsksForWhatItLacks() async throws {
        let watch = ActionFixture(), outcome = try watchLevelOutcome(), workoutID = try #require(outcome.workoutID)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let asked = ResultWire()
        let store = WatchResultStore(settings: watch.settings, rootURL: root,
            request: { _, _ in throw SkillsAPIError.transport },
            requestOne: { _, _, workoutID in await asked.note(workoutID); return .outcome(outcome) })
        #expect(await store.find("another") == nil)
        #expect(store.items.isEmpty)
        #expect(await store.find(workoutID) == .outcome(outcome))
        #expect(store.items == [.outcome(outcome)])
        #expect(await store.find(workoutID) == .outcome(outcome))
        #expect(await asked.sent == ["another", workoutID])
    }
}

private actor ResultWire {
    private(set) var sent: [String] = []
    private var outcome: WorkoutOutcomePayload?
    private var isNamed = false

    func hold(_ outcome: WorkoutOutcomePayload, named: Bool) { (self.outcome, isNamed) = (outcome, named) }
    func note(_ what: String) { sent.append(what) }

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        let path = request.url!.path
        sent.append("\(request.httpMethod ?? "GET") \(path) \(request.value(forHTTPHeaderField: "Authorization") ?? "")")
        guard let outcome, let workoutID = outcome.workoutID else { throw URLError(.badServerResponse) }
        var workout = WorkoutDetailPayload(id: workoutID, title: outcome.workoutTitle, startedAt: nil, endedAt: outcome.occurredAt,
                                           attributions: [], exercises: [], detailsAvailable: false, detailMessage: nil)
        workout.resultID = isNamed ? outcome.id : nil
        // Each as the server writes it: their dates differ.
        let body = path.contains("/outcomes/") ? try APIJSONCoding.encode(outcome) : try JSONEncoder().encode(workout)
        return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
