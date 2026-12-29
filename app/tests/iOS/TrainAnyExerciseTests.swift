import Foundation
@testable import Ironroad
import IronroadCore
import Testing

/// Another exercise joins at once, with a signal or without, and what its sets
/// pay follows. The workout's own rules are `LiveWorkoutChangeTests`'.
@Suite("Any exercise, with and without a signal")
@MainActor
struct TrainAnyExerciseTests {
    /// A server that can be out of reach, and one phone's disk.
    private final class World: @unchecked Sendable {
        var isReachable = true
        var asked: [String] = []
        let name = "any-exercise-\(UUID().uuidString)"
        let listing = TrainExerciseListing(
            id: "7EB3F7C3", title: "Chest Press (Machine)", entryKind: .weighted, mainSkills: [.chest],
            last: .init(at: TrainFixture.instant.addingTimeInterval(-86_400), sets: Array(repeating: LoggedSet(kind: "normal", weightKilograms: 40, repetitions: 10), count: 3)))

        func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
            guard isReachable, let url = request.url else { throw URLError(.notConnectedToInternet) }
            asked.append(url.path)
            let body: Data? = switch url.path {
            case "/train/exercises": try APIJSONCoding.encode(TrainExerciseListPayload(schemaVersion: 1, exercises: [listing]))
            case "/train/figures":
                try APIJSONCoding.encode(TrainFiguresPayload(player: TrainBoards.pushA.figures.player, exercises: [
                    TrainExerciseFigures(templateID: listing.id, title: listing.title, entryKind: .weighted, needsWeight: true,
                                         shares: [.init(skill: "chest", share: 1)],
                                         rollingBest: .init(exerciseID: listing.id, peak: 90, referenceValue: 90, lastObservation: TrainFixture.instant.addingTimeInterval(-86_400)),
                                         restSeconds: 90),
                ]))
            default: nil
            }
            return (body ?? Data(), HTTPURLResponse(url: url, statusCode: body == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!)
        }

        @MainActor func store() -> LiveWorkoutStore {
            let client = SkillsAPIClient(baseURL: URL(string: "https://any-exercise.invalid")!, readKey: "k", appWriteKey: "k") { [self] in try answer($0) }
            return LiveWorkoutStore(.init(
                client: { client }, scope: { "one" }, energy: { nil }, now: { TrainFixture.instant }, isReady: true, canLog: true,
                defaults: UserDefaults(suiteName: name)!,
                files: LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent(name))))
        }
    }

    @Test("With no signal it joins, its sets wait, and the figures bring their XP without touching a set")
    func figuresArriveLate() async throws {
        let world = World(), store = world.store()
        store.begin(LiveWorkout(TrainBoards.pushA, id: UUID(), at: TrainFixture.instant))
        world.isReachable = false
        store.swap(block: try #require(store.workout?.blocks[0].id), for: world.listing)
        let block = try #require(store.workout?.blocks[0])
        #expect(block.templateID == world.listing.id && block.rows.allSatisfy { $0.set.weightKilograms == 40 })
        store.log(.repetitions(10))
        #expect(store.reading?.rows[block.rows[0].id] == .waiting)
        #expect(await !store.priceNew())
        let next = try #require(store.workout?.current)
        store.change { $0.setWeight(42.5, next) }
        let rows = store.workout?.blocks[0].rows

        // Closed and opened again, it still asks.
        world.isReachable = true
        let again = world.store()
        #expect(again.workout?.unpriced == [world.listing.id])
        #expect(await again.priceNew())
        #expect(again.workout?.unpriced == nil && again.workout?.blocks[0].rows == rows)
        guard case .xp(let xp)? = again.reading?.rows[block.rows[0].id] else {
            Issue.record("The logged set has no XP")
            return
        }
        #expect(xp > 0 && again.workout?.shownXP == again.reading?.total)
        let requests = world.asked.count
        #expect(await again.priceNew() && world.asked.count == requests)
    }

    @Test("The list opens from the phone's own copy, and an empty workout from the figures last read")
    func withoutSignal() async throws {
        let world = World(), store = world.store()
        await store.exerciseList.refresh()
        #expect(store.exerciseList.exercises == [world.listing])
        await store.exerciseList.refresh()
        #expect(world.asked == ["/train/exercises"])

        world.isReachable = false
        let again = world.store()
        await again.exerciseList.refresh(isStale: true)
        #expect(again.exerciseList.exercises == [world.listing])
        await #expect(throws: (any Error).self) { try await again.startEmpty() }
        #expect(again.workout == nil)
        LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent(world.name)).keep(start: TrainBoards.pushA, scope: "one")
        try await again.startEmpty()
        again.add([world.listing])
        #expect(again.workout?.routineID == nil && again.workout?.blocks.map(\.templateID) == [world.listing.id])
    }

    @Test("One exercise is the whole workout, under its own name, with a signal or without one")
    func oneLiftIsTheWholeWorkout() async throws {
        let world = World(), store = world.store()
        await store.exerciseList.refresh()
        let listing = try #require(store.exerciseList.exercises.first)
        try await store.start(only: listing)
        let workout = try #require(store.workout)
        #expect(workout.title == listing.title && workout.routineID == nil && workout.blocks.map(\.templateID) == [listing.id])
        #expect(workout.unpriced == nil && workout.blocks[0].rows.allSatisfy { $0.set.weightKilograms == 40 })

        let another = World()
        LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent(another.name)).keep(start: TrainBoards.pushA, scope: "one")
        another.isReachable = false
        let alone = another.store()
        try await alone.start(only: another.listing)
        #expect(alone.workout?.title == another.listing.title && alone.workout?.unpriced == [another.listing.id])
    }

    @Test("Every board of the list opens on it")
    func boards() throws {
        for board in [TrainFixture.Board.swap, .swapLong] {
            let scene = try #require(TrainBoards.scene(for: board))
            guard case .swap(let block)? = scene.panel else { Issue.record("\(board) has no swap"); continue }
            let list = ExerciseListPresentation(choice: .swap(block), workout: scene.workout, exercises: TrainBoards.exerciseList)
            #expect(list.alike.count >= 4 && list.skills.count == 3 && list.canRemove)
        }
    }
}
