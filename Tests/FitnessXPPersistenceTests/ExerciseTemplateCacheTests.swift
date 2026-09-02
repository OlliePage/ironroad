import FitnessXPServer
import Foundation
import GRDB
import HevyKit
import Testing

@testable import FitnessXPPersistence

@Suite("Exercise template cache")
struct ExerciseTemplateCacheTests {
    private func template(
        _ id: String,
        title: String = "Bench Press",
        isCustom: Bool? = false
    ) -> HevyExerciseTemplate {
        HevyExerciseTemplate(
            id: id,
            title: title,
            type: "weight_reps",
            primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [.triceps, .shoulders],
            isCustom: isCustom
        )
    }

    @Test("A miss refreshes and caches the full template")
    func missRefreshes() async throws {
        let calls = CacheCallCounter()
        let cache = SQLiteExerciseTemplateCache(
            database: try FitnessXPDatabase.inMemory(),
            refresh: {
                await calls.increment()
                return [self.template("t1", isCustom: true)]
            }
        )

        let first = try await cache.templates(forIDs: ["t1"])
        #expect(first["t1"]?.title == "Bench Press")
        #expect(first["t1"]?.primaryMuscleGroup == .chest)
        #expect(first["t1"]?.secondaryMuscleGroups == [.triceps, .shoulders])
        #expect(first["t1"]?.isCustom == true)
        #expect(await calls.value == 1)

        _ = try await cache.templates(forIDs: ["t1"])
        #expect(await calls.value == 1)
    }

    @Test("A partial hit refreshes once and returns only requested IDs")
    func partialHit() async throws {
        let cache = SQLiteExerciseTemplateCache(
            database: try FitnessXPDatabase.inMemory(),
            refresh: { [self.template("t1"), self.template("t2")] }
        )

        _ = try await cache.templates(forIDs: ["t1", "t2"])
        let result = try await cache.templates(forIDs: ["t2"])
        #expect(result.keys.sorted() == ["t2"])
    }

    @Test("An ID absent from Hevy remains absent")
    func unknownIDIsAbsent() async throws {
        let cache = SQLiteExerciseTemplateCache(
            database: try FitnessXPDatabase.inMemory(),
            refresh: { [self.template("t1")] }
        )
        #expect(try await cache.templates(forIDs: ["missing"]).isEmpty)
    }

    @Test("Concurrent misses share one API refresh")
    func concurrentMissesShareRefresh() async throws {
        let calls = CacheCallCounter()
        let cache = SQLiteExerciseTemplateCache(
            database: try FitnessXPDatabase.inMemory(),
            refresh: {
                await calls.increment()
                for _ in 0..<20 { await Task.yield() }
                return [self.template("t1")]
            }
        )

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    let result = try await cache.templates(forIDs: ["t1"])
                    #expect(result["t1"] != nil)
                }
            }
            try await group.waitForAll()
        }
        #expect(await calls.value == 1)
    }

    @Test("An existing template refreshes when its TTL expires")
    func existingTemplateExpires() async throws {
        let clock = TemplateCacheClock(now: Date(timeIntervalSince1970: 1_000))
        let calls = CacheCallCounter()
        let cache = SQLiteExerciseTemplateCache(
            database: try FitnessXPDatabase.inMemory(),
            timeToLive: 300,
            now: { clock.value },
            refresh: {
                let call = await calls.incrementAndValue()
                return [self.template("t1", title: "Version \(call)")]
            }
        )

        #expect(try await cache.templates(forIDs: ["t1"])["t1"]?.title == "Version 1")

        clock.value = Date(timeIntervalSince1970: 1_299)
        #expect(try await cache.templates(forIDs: ["t1"])["t1"]?.title == "Version 1")
        #expect(await calls.value == 1)

        clock.value = Date(timeIntervalSince1970: 1_300)
        #expect(try await cache.templates(forIDs: ["t1"])["t1"]?.title == "Version 2")
        #expect(await calls.value == 2)
    }

    @Test("Concurrent stale hits share one API refresh")
    func concurrentStaleHitsShareRefresh() async throws {
        let clock = TemplateCacheClock(now: Date(timeIntervalSince1970: 1_000))
        let calls = CacheCallCounter()
        let cache = SQLiteExerciseTemplateCache(
            database: try FitnessXPDatabase.inMemory(),
            timeToLive: 300,
            now: { clock.value },
            refresh: {
                await calls.increment()
                for _ in 0..<20 { await Task.yield() }
                return [self.template("t1")]
            }
        )

        _ = try await cache.templates(forIDs: ["t1"])
        clock.value = Date(timeIntervalSince1970: 1_301)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    let result = try await cache.templates(forIDs: ["t1"])
                    #expect(result["t1"] != nil)
                }
            }
            try await group.waitForAll()
        }
        #expect(await calls.value == 2)
    }

    @Test("Malformed cached attribution fails loudly")
    func malformedAttributionFails() async throws {
        let database = try FitnessXPDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO exercise_template
                        (id, title, type, primary_muscle_group,
                         secondary_muscle_groups, is_custom, fetched_at)
                    VALUES ('t1', 'Bench Press', 'weight_reps', 'chest',
                            'not-json', 0, 0)
                    """
            )
        }
        let cache = SQLiteExerciseTemplateCache(
            database: database,
            refresh: { Issue.record("Malformed cache should fail before refresh"); return [] }
        )

        await #expect(throws: ExerciseTemplateCacheError.self) {
            _ = try await cache.templates(forIDs: ["t1"])
        }
    }
}

private actor CacheCallCounter {
    private(set) var value = 0
    func increment() { value += 1 }
    func incrementAndValue() -> Int {
        value += 1
        return value
    }
}

private final class TemplateCacheClock: @unchecked Sendable {
    var value: Date
    init(now: Date) { value = now }
}
