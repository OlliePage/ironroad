import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

struct SQLiteOwnExerciseStoreTests {
    private static let at = Date(timeIntervalSince1970: 1_798_000_000)
    private static let friend = try! UserID("friend")

    private struct World {
        let database: IronroadDatabase
        let store: SQLiteOwnExerciseStore

        init() async throws {
            database = try .inMemory()
            try await SQLiteAccountStore(database: database).prepareOwner(readKey: "the owner's read key", at: at)
            try await database.writer.write { db in
                try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('friend', ?, 1)", arguments: [String(repeating: "f", count: 64)])
            }
            store = SQLiteOwnExerciseStore(database: database)
        }

        @discardableResult
        func save(_ exercise: OwnExercise, after seconds: Double = 0, for user: UserID = .owner) async throws -> OwnExerciseSaving {
            try await store.save(exercise, at: at.addingTimeInterval(seconds), for: user)
        }
    }

    private static func exercise(_ name: String = "Zercher squat", counted: OwnExercise.Counted = .weightAndRepetitions) -> OwnExercise {
        OwnExercise(name: name, main: .quads, others: [.core, .back], counted: counted)
    }

    @Test("It is kept as it was made, and the last correction wins")
    func corrected() async throws {
        let world = try await World()
        var exercise = Self.exercise()
        #expect(try await world.save(exercise) == .saved(exercise))
        exercise.name = "Zercher"
        exercise.main = .back
        exercise.others = []
        #expect(try await world.save(exercise, after: 60) == .saved(exercise))
        #expect(try await world.store.listed(for: .owner) == [KeptOwnExercise(exercise: exercise, madeAt: Self.at)])
        #expect(try await world.store.templates(ids: [exercise.id, "own-none"], for: .owner) == [exercise.id: exercise.template])
    }

    @Test("What it counts is fixed once it is made")
    func countedIsFixed() async throws {
        let world = try await World(), exercise = Self.exercise()
        try await world.save(exercise)
        let timed = OwnExercise(id: exercise.id, name: "Other", main: .chest, counted: .time)
        #expect(try await world.save(timed) == .countedIsFixed)
        #expect(try await world.store.listed(for: .owner).map(\.exercise) == [exercise])
    }

    @Test("A removed one is out of the list, still answers for the workouts that name it, and comes back when saved again")
    func removed() async throws {
        let world = try await World(), exercise = Self.exercise()
        try await world.save(exercise)
        for _ in 0..<2 { #expect(try await world.store.remove(id: exercise.id, at: Self.at, for: .owner)) }
        #expect(try await world.store.listed(for: .owner).isEmpty)
        #expect(try await world.store.templates(ids: [exercise.id], for: .owner).count == 1)
        #expect(try await world.save(exercise, after: 5) == .saved(exercise))
        #expect(try await world.store.listed(for: .owner).map(\.madeAt) == [Self.at])
        #expect(try await !world.store.remove(id: "own-none", at: Self.at, for: .owner))
    }

    @Test("Two hundred are kept, and one more only when another goes")
    func tooMany() async throws {
        let world = try await World(), all = (0..<OwnExercise.maximumKept).map { Self.exercise("\($0)") }
        for exercise in all { try await world.save(exercise) }
        #expect(try await world.save(Self.exercise("one more")) == .tooMany)
        #expect(try await world.save(all[0]) == .saved(all[0]))
        _ = try await world.store.remove(id: all[0].id, at: Self.at, for: .owner)
        #expect(try await world.save(all[1]) == .saved(all[1]))
        #expect(try await world.save(Self.exercise("one more")) != .tooMany)
        #expect(try await world.save(all[0]) == .tooMany)
    }

    @Test("One player's are nobody else's")
    func apart() async throws {
        let world = try await World(), exercise = Self.exercise()
        try await world.save(exercise)
        #expect(try await world.store.listed(for: Self.friend).isEmpty)
        #expect(try await world.store.templates(ids: [exercise.id], for: Self.friend).isEmpty)
        #expect(try await !world.store.remove(id: exercise.id, at: Self.at, for: Self.friend))
        let theirs = OwnExercise(id: exercise.id, name: "Theirs", main: .chest, counted: .time)
        #expect(try await world.save(theirs, for: Self.friend) == .saved(theirs))
        #expect(try await world.store.listed(for: .owner).map(\.exercise) == [exercise])
    }

    @Test("An export has it, and an erase leaves nothing of it")
    func exportedAndErased() async throws {
        let world = try await World()
        try await world.save(Self.exercise("Zercher squat"))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("own-export-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(try SQLiteAccountExport(database: world.database).write(for: .owner, to: file.path, at: Self.at).rowsByTable["own_exercise"] == 1)
        #expect(try String(contentsOf: file, encoding: .utf8).contains("Zercher squat"))
        _ = try SQLiteAccountErasure(database: world.database).erase(.owner, includingOwner: true)
        #expect(try await world.store.templates(ids: world.store.listed(for: .owner).map(\.exercise.id), for: .owner).isEmpty)
        #expect(try await world.database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM own_exercise") } == 0)
    }
}
