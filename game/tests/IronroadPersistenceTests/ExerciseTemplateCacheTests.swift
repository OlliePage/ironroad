import IronroadServer
import Foundation
import GRDB
import HevyKit
import Logging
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
    /// The app waits five seconds for Hevy. On a busy Mac they can pass before a refresh that answers at once has had its turn.
    private static let nobodyLosesPatience: @Sendable (Duration) async throws -> Void = { _ in try await Task.sleep(for: .seconds(3_600)) }

    private func staleCache(
        hevyIsDown: HevySwitch, calls: CacheCallCounter, refreshFailure: any Error = HevyError.badRequest(status: 503, body: "down")
    ) async throws -> SQLiteExerciseTemplateCache {
        let clock = TemplateCacheClock(now: Date(timeIntervalSince1970: 1_000))
        let cache = SQLiteExerciseTemplateCache(
            database: try IronroadDatabase.inMemory(),
            timeToLive: 300,
            now: { clock.value },
            sleep: Self.nobodyLosesPatience,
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

    // MARK: Hevy accepts the call and never answers

    /// Runs `body` past the TTL of a list loaded as "Version 1", with Hevy
    /// silent until `hevy` is opened and nobody's patience over until
    /// `patience` is. Both are opened at the end, or when the time limit
    /// cancels the test, so a broken cache fails the test and never hangs it.
    private func withQuietHevy(
        failure: (any Error)? = nil, logger: Logger = Logger(label: "test.quiet-hevy"),
        _ body: (SQLiteExerciseTemplateCache, _ hevy: Gate, _ patience: Gate) async throws -> Void
    ) async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await SQLiteExerciseTemplateCache(
            database: database, now: { Date(timeIntervalSince1970: 1_000) },
            refresh: { [self.template("t1", title: "Version 1")] }
        ).templates(forIDs: ["t1"])

        let hevy = Gate()
        let patience = Gate()
        let calls = CacheCallCounter()
        let cache = SQLiteExerciseTemplateCache(
            database: database,
            timeToLive: 300,
            now: { Date(timeIntervalSince1970: 1_301) },
            logger: logger,
            sleep: {
                #expect($0 == .seconds(5))
                try await patience.wait()
            },
            refresh: {
                let call = await calls.incrementAndValue()
                try await hevy.wait()
                if call == 1, let failure { throw failure }
                return [self.template("t1", title: "Version 2"), self.template("t2")]
            }
        )
        try await withTaskCancellationHandler {
            try await body(cache, hevy, patience)
        } onCancel: {
            Task { await hevy.open(); await patience.open() }
        }
        await hevy.open()
        await patience.open()
    }

    @Test("A silent Hevy is waited for once, then the saved list is used and the new one still lands", .timeLimit(.minutes(2)))
    func silentHevyIsWaitedForOnce() async throws {
        try await withQuietHevy { cache, hevy, patience in
            let first = Task { try await cache.templates(forIDs: ["t1"])["t1"]?.title }
            await patience.arrivals(1)
            await patience.open()
            let title = try await first.value
            #expect(title == "Version 1")

            // The routine picker asks twice in one request: the second ask
            // joins the same refresh and its wait, which is already over.
            #expect(try await cache.templates(forIDs: ["t1"])["t1"]?.title == "Version 1")
            #expect(await patience.count == 1)
            #expect(await hevy.count == 1)

            // Nobody is waiting now; the answer is saved all the same.
            await hevy.open()
            while try await cache.templates(forIDs: ["t1"])["t1"]?.title != "Version 2" { await Task.yield() }
            #expect(await hevy.count == 1)
        }
    }

    @Test("An answer in time is the one used", .timeLimit(.minutes(10)))
    func anAnswerInTimeIsUsed() async throws {
        for _ in 0..<50 {
            try await withQuietHevy { cache, hevy, patience in
                let asking = Task { try await cache.templates(forIDs: ["t1"])["t1"]?.title }
                await patience.arrivals(1)
                await hevy.open()
                let title = try await asking.value
                #expect(title == "Version 2")
            }
        }
    }

    @Test("An exercise never saved is waited for, however long Hevy takes", .timeLimit(.minutes(2)))
    func aMissingIDWaitsForHevy() async throws {
        try await withQuietHevy { cache, hevy, patience in
            let stale = Task { try await cache.templates(forIDs: ["t1"])["t1"]?.title }
            let missing = Task { try await cache.templates(forIDs: ["t1", "t2"]).mapValues(\.title) }
            await patience.arrivals(1)
            await patience.open()
            let saved = try await stale.value
            #expect(saved == "Version 1")
            await hevy.open()
            let all = try await missing.value
            #expect(all == ["t1": "Version 2", "t2": "Bench Press"])
            #expect(await hevy.count == 1)
        }
    }

    @Test("An exercise never saved still fails when a silent Hevy gives out", .timeLimit(.minutes(2)))
    func aMissingIDFailsWithHevy() async throws {
        try await withQuietHevy(failure: HevyError.transport(underlying: "timed out")) { cache, hevy, patience in
            let missing = Task { try await cache.templates(forIDs: ["t1", "t2"]) }
            await patience.arrivals(1)
            await patience.open()
            await hevy.open()
            await #expect(throws: HevyError.self) { _ = try await missing.value }
        }
    }

    @Test("A refresh nobody waits for clears itself however it fails", .timeLimit(.minutes(2)),
          arguments: [HevyError.transport(underlying: "timed out"), CancellationError()] as [any Error])
    func anAbandonedRefreshClearsItself(failure: any Error) async throws {
        try await withQuietHevy(failure: failure) { cache, hevy, patience in
            let asking = Task { try await cache.templates(forIDs: ["t1"])["t1"]?.title }
            await patience.arrivals(1)
            await patience.open()
            let title = try await asking.value
            #expect(title == "Version 1")
            await hevy.open()

            // Asking again must sooner or later start a second refresh.
            while !Task.isCancelled, (try? await cache.templates(forIDs: ["t1"])["t1"]?.title) != "Version 2" { await Task.yield() }
            #expect(await hevy.count == 2)
        }
    }

    @Test("A cancelled caller leaves at once and the others still get the answer", .timeLimit(.minutes(2)),
          arguments: [["t1"], ["t1", "t2"]])
    func cancellingOneCallerLeavesTheRest(ids: [String]) async throws {
        try await withQuietHevy { cache, hevy, patience in
            // The one that started the refresh is the one that leaves.
            let leaving = Task { try await cache.templates(forIDs: ids) }
            await hevy.arrivals(1)
            let staying = Task { try await cache.templates(forIDs: ["t1", "t2"])["t1"]?.title }
            leaving.cancel()
            await #expect(throws: CancellationError.self) { _ = try await leaving.value }

            await hevy.open()
            let title = try await staying.value
            #expect(title == "Version 2")
            #expect(await hevy.count == 1)
        }
    }

    @Test("Using the saved list is logged without naming an exercise", .timeLimit(.minutes(2)))
    func theLogNamesNoExercise() async throws {
        let lines = LogLines()
        try await withQuietHevy(logger: Logger(label: "test.quiet-hevy") { _ in LineLogHandler(lines: lines) }) { cache, _, patience in
            let asking = Task { try await cache.templates(forIDs: ["t1"]) }
            await patience.arrivals(1)
            await patience.open()
            _ = try await asking.value
        }
        #expect(lines.all.count == 1)
        let line = try #require(lines.all.first)
        #expect(line.contains("using the saved one"))
        #expect(!line.contains("t1") && !line.contains("Version"))
    }

    @Test("A caller whose read is overtaken by a whole refresh does not start another", .timeLimit(.minutes(2)))
    func anOvertakenReadStartsNoSecondRefresh() async throws {
        // A file, because only there can a read be held while a refresh saves.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("overtaken-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let database = try IronroadDatabase(path: folder.appendingPathComponent("templates.sqlite").path)
        _ = try await SQLiteExerciseTemplateCache(
            database: database, now: { Date(timeIntervalSince1970: 1_000) },
            refresh: { [self.template("t1", title: "Version 1")] }
        ).templates(forIDs: ["t1"])

        let hevy = Gate()
        let cache = SQLiteExerciseTemplateCache(
            database: database, timeToLive: 300, now: { Date(timeIntervalSince1970: 1_301) },
            sleep: Self.nobodyLosesPatience,
            refresh: {
                try await hevy.wait()
                return [self.template("t1", title: "Version 2")]
            }
        )
        let starting = Task { try await cache.templates(forIDs: ["t1"])["t1"]?.title }
        await hevy.arrivals(1)

        // The pool's one idle reader is the one the next caller gets. It has
        // the old rows in hand when it is stopped.
        let held = Gate()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        try await database.writer.read { db in
            db.trace(options: .profile) { event in
                guard "\(event)".contains("FROM exercise_template") else { return }
                Task { try await held.wait() }
                release.wait()
                release.signal()
            }
        }
        let overtaken = Task { try await cache.templates(forIDs: ["t1"])["t1"]?.title }
        await held.arrivals(1)
        await hevy.open()
        let first = try await starting.value
        #expect(first == "Version 2")

        release.signal()
        let second = try await overtaken.value
        #expect(second == "Version 2")
        #expect(await hevy.count == 1)
        await held.open()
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

/// Holds everybody who waits until it is opened; it then stays open. A
/// cancelled waiter throws, as `Task.sleep` does.
private actor Gate {
    private(set) var count = 0
    private var isOpen = false
    private var waiting: [AsyncStream<Void>.Continuation] = []

    func wait() async throws {
        count += 1
        if !isOpen {
            let (stream, continuation) = AsyncStream<Void>.makeStream()
            waiting.append(continuation)
            for await _ in stream { break }
        }
        try Task.checkCancellation()
    }

    func open() {
        isOpen = true
        for continuation in waiting { continuation.yield() }
        waiting = []
    }

    func arrivals(_ wanted: Int) async {
        while count < wanted, !Task.isCancelled { await Task.yield() }
    }
}

private final class LogLines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    func add(_ line: String) { lock.withLock { lines.append(line) } }
}

private struct LineLogHandler: LogHandler {
    let lines: LogLines
    var metadata: Logger.Metadata = [:]
    var logLevel: Logger.Level = .trace

    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }

    func log(event: LogEvent) {
        lines.add("\(event.message) \(event.metadata ?? [:])")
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
