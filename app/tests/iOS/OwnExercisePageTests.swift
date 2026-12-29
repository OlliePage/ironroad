import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// An exercise of the player's own, between this phone and the server. What the
/// page makes of each tap is `OwnExerciseFormTests`'.
@Suite("Own exercises on the phone")
@MainActor
struct OwnExercisePageTests {
    nonisolated private static let now = Date(timeIntervalSince1970: 1_798_394_400)
    nonisolated private static let bench = TrainExerciseListing(id: "79D0BB3A", title: "Bench Press", entryKind: .weighted, mainSkills: [.chest])
    nonisolated private static let own = OwnExercise(name: "Zercher Carry", main: .core, others: [.back], counted: .weightAndRepetitions)

    @MainActor private final class Device {
        enum Server { case keeps, noSignal, says(Int, String) }

        var server = Server.keeps, listed = [bench]
        private(set) var asked: [String] = []
        private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("own-\(UUID().uuidString)", isDirectory: true)
        private let defaults = UserDefaults(suiteName: "own-\(UUID().uuidString)")!

        func store() -> TrainExerciseListStore {
            let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write", transport: { request in
                try await MainActor.run { try self.respond(to: request) }
            })
            return TrainExerciseListStore(.init(client: { client }, scope: { "one" }, energy: { nil }, now: { OwnExercisePageTests.now }, isReady: true,
                                                canLog: true, defaults: defaults, files: LiveWorkoutFiles(directory: folder)))
        }

        private func respond(to request: URLRequest) throws -> (Data, URLResponse) {
            let url = request.url!, method = request.httpMethod ?? "GET"
            asked.append("\(method) \(url.lastPathComponent)")
            func answer(_ status: Int, _ body: Data = Data()) -> (Data, URLResponse) {
                (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            switch server {
            case .noSignal: throw URLError(.notConnectedToInternet)
            case .says(let status, let code): return answer(status, Data(#"{"error":{"code":"\#(code)","message":"No."}}"#.utf8))
            case .keeps: break
            }
            switch method {
            case "GET": return answer(200, try APIJSONCoding.encode(TrainExerciseListPayload(schemaVersion: 1, exercises: listed)))
            case "PUT": return answer(200, request.httpBody ?? Data())
            default: return answer(204)
            }
        }
    }

    @Test("One the server has is in the list at once, and there after the app is closed")
    func saved() async throws {
        let device = Device(), store = device.store()
        await store.refresh()
        guard case .kept(let listing) = await store.save(Self.own) else { Issue.record("not kept"); return }
        #expect(listing.own == Self.own && listing.madeAt == Self.now)
        #expect(store.exercises == [listing, Self.bench])
        #expect(device.asked.last == "PUT \(Self.own.id)")
        device.server = .noSignal
        let again = device.store()
        again.load()
        #expect(again.exercises == [listing, Self.bench])
    }

    @Test("What the server will not have, and no signal, add nothing and say why", arguments: [
        (nil, "", .noSignal), (409, "too_many_exercises", .tooMany), (409, "counted_is_fixed", .refused), (400, "exercise_invalid", .refused),
        (503, "service_unavailable", .serverBusy), (404, "", .serverBusy),
    ] as [(Int?, String, OwnExerciseProblem)])
    func notSaved(status: Int?, code: String, problem: OwnExerciseProblem) async {
        let device = Device(), store = device.store()
        await store.refresh()
        device.server = status.map { .says($0, code) } ?? .noSignal
        #expect(await store.save(Self.own) == .problem(problem))
        #expect(store.exercises == [Self.bench])
    }

    @Test("Corrected, it keeps when it was made and what was last done of it")
    func corrected() async {
        let last = TrainExerciseListing.Last(at: Self.now.addingTimeInterval(-86_400)), made = Self.now.addingTimeInterval(-900_000)
        let device = Device(), store = device.store()
        device.listed = [Self.bench, TrainExerciseListing(Self.own, madeAt: made, last: last)]
        await store.refresh()
        var other = Self.own
        other.name = "Zercher Walk"
        other.main = .back
        other.others = []
        #expect(await store.save(other) == .kept(TrainExerciseListing(other, madeAt: made, last: last)))
        #expect(store.exercises.count == 2)
    }

    @Test("Removed, it is out of the list with an Undo that brings it back whole")
    func removed() async throws {
        let device = Device(), store = device.store()
        let listing = TrainExerciseListing(Self.own, madeAt: Self.now, last: .init(at: Self.now))
        device.listed = [listing, Self.bench]
        await store.refresh()

        device.server = .noSignal
        #expect(await store.remove(id: Self.own.id) == .noSignal)
        #expect(store.exercises.count == 2 && store.removed == nil)
        device.server = .keeps
        #expect(await store.remove(id: Self.own.id) == nil)
        #expect(store.exercises == [Self.bench] && store.removed?.listing == listing)

        // With no signal the Undo is still there to be pressed again.
        device.server = .noSignal
        await store.undoRemove()
        #expect(store.exercises == [Self.bench] && store.removed != nil)
        device.server = .keeps
        await store.undoRemove()
        #expect(store.exercises == [listing, Self.bench] && store.removed == nil)
        // One the server no longer had is as good as removed.
        device.server = .says(404, "exercise_not_found")
        #expect(await store.remove(id: Self.own.id) == nil)
    }

    @Test("Another name is on the routine that is open")
    func renamedInARoutine() async throws {
        let store = LiveWorkoutStore(.init(client: { nil }, scope: { "one" }, energy: { nil }, now: { Self.now }, isReady: true, canLog: true,
                                           defaults: UserDefaults(suiteName: "own-\(UUID().uuidString)")!,
                                           files: LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent("own-\(UUID().uuidString)"))))
        store.routines.startNew(TrainBoards.pushA.figures.player)
        store.routines.add([TrainExerciseListing(Self.own, madeAt: Self.now), Self.bench])
        store.routines.call(exercise: Self.own.id, "Zercher Walk")
        #expect(store.routines.page?.document.exercises.map(\.title) == ["Zercher Walk", "Bench Press"])
    }
}
