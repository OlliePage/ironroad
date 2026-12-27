import IronroadServer
import Foundation
import GRDB
import HevyKit
import Testing

@testable import IronroadPersistence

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
            database: try IronroadDatabase.inMemory(),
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
            database: try IronroadDatabase.inMemory(),
            refresh: { [self.template("t1"), self.template("t2")] }
        )

        _ = try await cache.templates(forIDs: ["t1", "t2"])
        let result = try await cache.templates(forIDs: ["t2"])
        #expect(result.keys.sorted() == ["t2"])
    }

    @Test("An ID absent from Hevy remains absent")
    func unknownIDIsAbsent() async throws {
        let cache = SQLiteExerciseTemplateCache(
            database: try IronroadDatabase.inMemory(),
            refresh: { [self.template("t1")] }
        )
        #expect(try await cache.templates(forIDs: ["missing"]).isEmpty)
    }

    @Test("Concurrent misses share one API refresh")
    func concurrentMissesShareRefresh() async throws {
        let calls = CacheCallCounter()
        let cache = SQLiteExerciseTemplateCache(
            database: try IronroadDatabase.inMemory(),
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
            database: try IronroadDatabase.inMemory(),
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
            database: try IronroadDatabase.inMemory(),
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

    /// A cache loaded once at 1,000 with "Version n", then read past its TTL
    /// with whatever `hevyIsDown` says at the time.
    private func staleCache(
        hevyIsDown: HevySwitch, calls: CacheCallCounter, refreshFailure: any Error = HevyError.badRequest(status: 503, body: "down")
    ) async throws -> SQLiteExerciseTemplateCache {
        let clock = TemplateCacheClock(now: Date(timeIntervalSince1970: 1_000))
        let cache = SQLiteExerciseTemplateCache(
            database: try IronroadDatabase.inMemory(),
            timeToLive: 300,
            now: { clock.value },
            refresh: {
                let call = await calls.incrementAndValue()
                for _ in 0..<20 { await Task.yield() }
                if await hevyIsDown.value { throw refreshFailure }
                // Numbered by the successful load, so a failed try is not a version.
                return [self.template("t1", title: "Version \(call == 1 ? 1 : 2)")]
            }
        )
        _ = try await cache.templates(forIDs: ["t1"])
        clock.value = Date(timeIntervalSince1970: 1_301)
        return cache
    }

    @Test("A stale list is used when Hevy is down")
    func staleListIsUsedWhenHevyIsDown() async throws {
        let down = HevySwitch()
        let calls = CacheCallCounter()
        let cache = try await staleCache(hevyIsDown: down, calls: calls)
        await down.set(true)

        #expect(try await cache.templates(forIDs: ["t1"])["t1"]?.title == "Version 1")
        #expect(await calls.value == 2)
    }

    @Test("An ID that was never saved still fails while Hevy is down")
    func aMissingIDStillFails() async throws {
        let down = HevySwitch()
        let cache = try await staleCache(hevyIsDown: down, calls: CacheCallCounter())
        await down.set(true)

        await #expect(throws: HevyError.self) {
            _ = try await cache.templates(forIDs: ["t1", "t2"])
        }
    }

    @Test("The next call after an outage tries Hevy again")
    func hevyComesBack() async throws {
        let down = HevySwitch()
        let calls = CacheCallCounter()
        let cache = try await staleCache(hevyIsDown: down, calls: calls)
        await down.set(true)
        _ = try await cache.templates(forIDs: ["t1"])
        await down.set(false)

        #expect(try await cache.templates(forIDs: ["t1"])["t1"]?.title == "Version 2")
        #expect(await calls.value == 3)
    }

    @Test("Every caller waiting on a failing refresh gets the saved list")
    func everyWaiterFallsBack() async throws {
        let down = HevySwitch()
        let calls = CacheCallCounter()
        let cache = try await staleCache(hevyIsDown: down, calls: calls)
        await down.set(true)

        try await withThrowingTaskGroup(of: String?.self) { group in
            for _ in 0..<20 {
                group.addTask { try await cache.templates(forIDs: ["t1"])["t1"]?.title }
            }
            for try await title in group {
                #expect(title == "Version 1")
            }
        }
        #expect(await calls.value <= 21)
    }

    @Test("A cancelled refresh is not treated as Hevy being down")
    func cancellingIsNotHevyBeingDown() async throws {
        let down = HevySwitch()
        let cache = try await staleCache(hevyIsDown: down, calls: CacheCallCounter(), refreshFailure: CancellationError())
        await down.set(true)

        await #expect(throws: CancellationError.self) {
            _ = try await cache.templates(forIDs: ["t1"])
        }
    }

    @Test("Malformed cached attribution fails loudly")
    func malformedAttributionFails() async throws {
        let database = try IronroadDatabase.inMemory()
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

private actor HevySwitch {
    private(set) var value = false
    func set(_ down: Bool) { value = down }
}

private final class TemplateCacheClock: @unchecked Sendable {
    var value: Date
    init(now: Date) { value = now }
}
