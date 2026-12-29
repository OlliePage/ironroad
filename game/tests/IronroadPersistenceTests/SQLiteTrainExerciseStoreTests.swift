import Foundation
import GRDB
import HevyKit
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("The library with what was last done")
struct SQLiteTrainExerciseStoreTests {
    private static let friend = try! UserID("friend")
    private static func day(_ n: Double) -> Date { Date(timeIntervalSince1970: 1_798_000_000 + n * 86_400) }

    /// Writes rows as scoring and the import leave them, without either.
    private static func database() async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "key", at: day(0))
        try await database.writer.write { db in
            for (id, title, type, custom) in [("bench", "Bench Press (Barbell) ", "weight_reps", false), ("plank", "Plank", "duration", false),
                                              ("mine", "My press", "weight_reps", true), ("gone", "Gone", "weight_reps", false)] {
                try db.execute(sql: """
                    INSERT INTO exercise_template (id, title, type, primary_muscle_group, secondary_muscle_groups, is_custom, fetched_at)
                    VALUES (?, ?, ?, 'chest', '["triceps"]', ?, 0)
                    """, arguments: [id, title, type, custom])
            }
        }
        return database
    }

    private static func counted(_ database: IronroadDatabase, _ id: String, _ template: String, on date: Date, page: Int, sets: [HistoricalSet]) async throws {
        _ = try await SQLiteLiftHistoryImportStore(database: database).acceptPage(
            [HistoricalWorkout(workoutID: id, endedAt: date, exercises: [HistoricalExercise(index: 0, title: template, templateID: template, sets: sets)])],
            page: page, pageCount: 3, cutoff: day(100), at: day(0), for: .owner)
    }

    private static func list(_ database: IronroadDatabase, historyEnabled: Bool = true, for user: UserID = .owner) async throws -> [String: TrainExerciseListing] {
        let known = try await SQLiteTrainExerciseStore(database: database).exercises(historyEnabled: historyEnabled, for: user)
        return Dictionary(uniqueKeysWithValues: known.compactMap(TrainExerciseListing.init).map { ($0.id, $0) })
    }

    @Test("A lift only in the counted history has its last sets, a hold there only its day, and neither with the history off")
    func history() async throws {
        let database = try await Self.database()
        try await Self.counted(database, "old", "bench", on: Self.day(1), page: 1, sets: [.init(index: 0, setType: "normal", weightKilograms: 100, repetitions: 3)])
        try await Self.counted(database, "newer", "bench", on: Self.day(2), page: 2, sets: [
            .init(index: 0, setType: "warmup", weightKilograms: 90, repetitions: 5), .init(index: 1, setType: "normal", weightKilograms: 80, repetitions: 8)])
        try await Self.counted(database, "hold", "plank", on: Self.day(3), page: 3, sets: [.init(index: 0, setType: "normal", weightKilograms: nil, repetitions: nil)])
        let list = try await Self.list(database), bench = try #require(list["bench"])
        #expect(bench.title == "Bench Press (Barbell)" && bench.shortName == "Bench Press" && bench.mark == "BB")
        #expect(bench.last?.at == Self.day(2) && bench.last?.sets.count == 2 && bench.lastBest?.weightKilograms == 80)
        #expect(bench.last?.sets.map(\.weightKilograms) == [90, 80], "In the order they were done")
        #expect(list["plank"]?.last?.at == Self.day(3) && list["plank"]?.lastBest?.durationSeconds == nil && list["plank"]?.entryKind == .timed)
        #expect(list["gone"]?.last == nil && list.count == 4)
        #expect(try await Self.list(database, historyEnabled: false)["bench"]?.last == nil)
    }

    @Test("Another player does not see what the owner made up")
    func madeUp() async throws {
        let database = try await Self.database()
        #expect(try await Self.list(database, for: Self.friend).keys.sorted() == ["bench", "gone", "plank"])
    }

    @Test("One made in Ironroad is the player's own, with what was last done of it, until it is removed")
    func own() async throws {
        let database = try await Self.database(), store = SQLiteOwnExerciseStore(database: database)
        let mine = OwnExercise(name: "Bench Press (Barbell)", main: .core, others: [.back], counted: .weightAndRepetitions)
        _ = try await store.save(mine, at: Self.day(4), for: .owner)
        try await Self.counted(database, "old", mine.id, on: Self.day(5), page: 1, sets: [.init(index: 0, setType: "normal", weightKilograms: 60, repetitions: 8)])
        let listing = try #require(try await Self.list(database)[mine.id])
        #expect(listing.title == mine.name && listing.shortName == nil && listing.madeAt == Self.day(4) && listing.own == mine)
        #expect(listing.last?.at == Self.day(5) && listing.lastBest?.weightKilograms == 60)
        #expect(try await Self.list(database, for: Self.friend)[mine.id] == nil)
        _ = try await store.remove(id: mine.id, at: Self.day(6), for: .owner)
        #expect(try await Self.list(database)[mine.id] == nil)
    }

    @Test("The whole library is small enough to send in one piece")
    func size() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tools/qa/fixtures/exercise-templates.json")
        let templates = try JSONDecoder().decode([HevyExerciseTemplate].self, from: Data(contentsOf: fixture))
        let sets = Array(repeating: LoggedSet(kind: "normal", weightKilograms: 82.5, repetitions: 10, durationSeconds: 45, distanceMetres: 1_200), count: 4)
        // Half of them done, which is more than anybody has.
        let list = templates.enumerated().compactMap { index, template in
            TrainExerciseListing(TrainKnownExercise(template: template, last: index.isMultiple(of: 2) ? .init(doneAt: Self.day(1), sets: sets) : nil))
        }
        #expect(list.count > 460 && list.allSatisfy { $0.title == $0.title.trimmingCharacters(in: .whitespaces) })
        #expect(try APIJSONCoding.encode(TrainExerciseListPayload(schemaVersion: 1, exercises: list)).count < 200_000)
    }
}
