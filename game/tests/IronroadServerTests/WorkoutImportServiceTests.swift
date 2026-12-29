import Foundation
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Logging
import Testing

@testable import IronroadServer

private let importConnection = Date(timeIntervalSince1970: 1_800_000_000)
private let importSecret = "Bearer import-fixture-secret-32-characters"
private let importReadKey = "import-fixture-read-key-32-characters"

private func sourceWorkout(_ id: String, endedAt: Date) -> HevyWorkout {
    let formatter = ISO8601DateFormatter()
    return HevyWorkout(id: id,
        startTime: formatter.string(from: endedAt.addingTimeInterval(-3_600)),
        endTime: formatter.string(from: endedAt))
}

private actor ImportPageSource {
    var pages: [[HevyWorkout]]
    var canonicalOverrides: [String: HevyWorkout] = [:]
    var missingCanonicalIDs: Set<String> = []
    var failure: HevyError?
    private(set) var pageCalls: [Int] = []
    private(set) var canonicalCalls: [String] = []

    init(_ pages: [[HevyWorkout]]) { self.pages = pages }

    func fetch(page: Int, size: Int) throws -> HevyPage<HevyWorkout> {
        pageCalls.append(page)
        if let failure { throw failure }
        return HevyPage(page: page, pageCount: pages.count,
            items: pages.indices.contains(page - 1) ? pages[page - 1] : [])
    }

    func workout(_ id: String) throws -> HevyWorkout {
        canonicalCalls.append(id)
        if missingCanonicalIDs.contains(id) { throw HevyError.workoutNotFound(id: id) }
        if let override = canonicalOverrides[id] { return override }
        guard let workout = pages.joined().first(where: { $0.id == id }) else {
            throw HevyError.workoutNotFound(id: id)
        }
        return workout
    }

    func replace(_ pages: [[HevyWorkout]]) { self.pages = pages }
    func fail(_ error: HevyError) { failure = error }
    func override(_ id: String, with workout: HevyWorkout) { canonicalOverrides[id] = workout }
    func removeCanonical(_ id: String) { missingCanonicalIDs.insert(id) }
}

private actor ImportRecordingProcessor: WorkoutProcessor {
    private(set) var ids: [String] = []
    func process(workoutID: String) { ids.append(workoutID) }
}

private actor ImportHoldingRunner: BackgroundRunner {
    private var operations: [@Sendable () async -> Void] = []
    func run(_ operation: @escaping @Sendable () async -> Void) { operations.append(operation) }
    func finishAll() async {
        while !operations.isEmpty {
            let current = operations.removeFirst()
            await current()
        }
    }
}

/// A response that deliberately ignores cancellation until the test releases
/// it, as some network transports can do after cancellation has been requested.
private actor HeldImportSource {
    private var held: CheckedContinuation<HevyPage<HevyWorkout>, Never>?
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private(set) var requests = 0

    func page(_ page: Int, size: Int) async -> HevyPage<HevyWorkout> {
        requests += 1
        guard requests == 1 else { return HevyPage(page: page, pageCount: 0, items: []) }
        return await withCheckedContinuation { continuation in
            held = continuation
            let waiters = startWaiters
            startWaiters.removeAll()
            for waiter in waiters { waiter.resume() }
        }
    }

    func waitUntilRequested() async {
        guard requests == 0 else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func release() {
        let current = held
        held = nil
        current?.resume(returning: HevyPage(page: 1, pageCount: 0, items: []))
    }
}

private actor ImportCadenceProbe {
    struct Finished: Error {}
    private(set) var fetches = 0
    private(set) var delays: [Duration] = []

    func page(_ page: Int, size: Int) throws -> HevyPage<HevyWorkout> {
        fetches += 1
        if fetches == 1 { throw HevyError.transport(underlying: "temporary failure") }
        return HevyPage(page: page, pageCount: 0, items: [])
    }

    func sleep(_ duration: Duration) throws {
        delays.append(duration)
        if delays.count == 2 { throw Finished() }
    }
}

/// Keeps every wait it is asked for, and takes none of them.
private actor ImportDelays {
    struct Finished: Error {}
    private(set) var seen: [Duration] = []
    private let last: Int

    init(stoppingAfter last: Int) { self.last = last }

    func sleep(_ duration: Duration) throws {
        seen.append(duration)
        if seen.count == last { throw Finished() }
    }
}

private struct ImportHarness: Sendable {
    let database: IronroadDatabase
    let store: SQLiteWorkoutImportStore
    let ledger: SQLiteIngestLedger
    let processor = ImportRecordingProcessor()
    let ingest: WebhookIngestService

    init(runner: any BackgroundRunner = ImmediateBackgroundRunner(),
         now: @escaping @Sendable () -> Date = { importConnection }) throws {
        database = try .inMemory()
        store = SQLiteWorkoutImportStore(database: database)
        ledger = SQLiteIngestLedger(database: database, now: now, user: .owner)
        ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: importSecret),
            ledger: ledger, processor: processor, archive: InMemoryRawBodyArchive(),
            runner: runner, now: now
        )
    }

    func service(_ source: ImportPageSource,
                 pagesPerPass: Int = 20,
                 now: @escaping @Sendable () -> Date = { importConnection }) -> WorkoutImportService {
        WorkoutImportService(store: store, user: .owner,
            fetchPage: { try await source.fetch(page: $0, size: $1) },
            fetchWorkout: { try await source.workout($0) },
            submit: { await ingest.submitDiscoveredWorkout(workoutID: $0) },
            constants: WorkoutImportConstants(maximumPagesPerPass: pagesPerPass), now: now)
    }
}

@Suite("Workout import service")
struct WorkoutImportServiceTests {
    @Test("The lifecycle checks immediately and retries a source failure at the configured cadence")
    func lifecycleRetriesFailure() async throws {
        let harness = try ImportHarness()
        let probe = ImportCadenceProbe()
        let service = WorkoutImportService(store: harness.store, user: .owner,
            fetchPage: { try await probe.page($0, size: $1) }, fetchWorkout: { _ in HevyWorkout() },
            submit: { await harness.ingest.submitDiscoveredWorkout(workoutID: $0) },
            constants: WorkoutImportConstants(intervalSeconds: 47),
            now: { importConnection }, sleep: { try await probe.sleep($0) })
        await #expect(throws: ImportCadenceProbe.Finished.self) { try await service.run() }
        #expect(await probe.fetches == 3, "Failed first check, then two stable empty scans")
        #expect(await probe.delays == [.seconds(47), .seconds(47)])
        let status = try await harness.store.status(configured: true, for: .owner)
        #expect(status.bootstrapCompletedAt == importConnection)
        #expect(status.failureCode == nil)
    }

    @Test("A new player's long history is read to its end at once, so their last session is not kept waiting between passes")
    func firstLookGoesOnSoon() async throws {
        let harness = try ImportHarness()
        let source = ImportPageSource((1...6).map { index in
            [sourceWorkout("w\(index)", endedAt: importConnection.addingTimeInterval(Double(-index)))]
        })
        let delays = ImportDelays(stoppingAfter: 7)
        let service = WorkoutImportService(store: harness.store, user: .owner,
            fetchPage: { try await source.fetch(page: $0, size: $1) }, fetchWorkout: { try await source.workout($0) },
            submit: { await harness.ingest.submitDiscoveredWorkout(workoutID: $0) },
            constants: WorkoutImportConstants(intervalSeconds: 300, maximumPagesPerPass: 3, firstLookPauseSeconds: 5),
            now: { importConnection }, sleep: { try await delays.sleep($0) })
        await #expect(throws: ImportDelays.Finished.self) { try await service.run() }
        // Six pages, read twice: three in the first pass, and in each after it two
        // and a look at the newest. Nothing is hurried once the session is in.
        #expect(await delays.seen == Array(repeating: .seconds(5), count: 5) + [.seconds(300), .seconds(300)])
        #expect(await harness.processor.ids == ["w1"])
    }

    @Test("A list that never holds still is not hurried after for ever")
    func firstLookGivesUpHurrying() async throws {
        let harness = try ImportHarness()
        let source = ImportPageSource([[sourceWorkout("selected", endedAt: importConnection.addingTimeInterval(-100))]])
        // What the list says of it and what Hevy says of it alone never agree.
        await source.override("selected", with: sourceWorkout("selected", endedAt: importConnection.addingTimeInterval(-200)))
        let delays = ImportDelays(stoppingAfter: 4)
        let service = WorkoutImportService(store: harness.store, user: .owner,
            fetchPage: { try await source.fetch(page: $0, size: $1) }, fetchWorkout: { try await source.workout($0) },
            submit: { await harness.ingest.submitDiscoveredWorkout(workoutID: $0) },
            constants: WorkoutImportConstants(intervalSeconds: 300, firstLookPauseSeconds: 5, firstLookPasses: 2),
            now: { importConnection }, sleep: { try await delays.sleep($0) })
        await #expect(throws: ImportDelays.Finished.self) { try await service.run() }
        #expect(await delays.seen == [.seconds(5), .seconds(5), .seconds(300), .seconds(300)])
        #expect(await harness.processor.ids.isEmpty)
    }

    @Test("Shutdown rejects a late response without source success, cursor or error writes")
    func cancelledPassRejectsLatePage() async throws {
        let harness = try ImportHarness()
        let source = HeldImportSource()
        let service = WorkoutImportService(store: harness.store, user: .owner,
            fetchPage: { await source.page($0, size: $1) }, fetchWorkout: { _ in HevyWorkout() },
            submit: { await harness.ingest.submitDiscoveredWorkout(workoutID: $0) },
            now: { importConnection })
        let pass = Task { try await service.runOnce() }
        await source.waitUntilRequested()
        await service.stop()
        await source.release()
        await #expect(throws: CancellationError.self) { try await pass.value }
        let state = try #require(try await harness.store.state(for: .owner))
        #expect(state.nextPage == 1)
        #expect(state.lastSourceContactAt == nil)
        #expect(state.bootstrapCompletedAt == nil)
        #expect(state.failureCode == nil)
        await #expect(throws: CancellationError.self) { try await service.runOnce() }
    }

    @Test("Concurrent callers share a held pass; cancelling a waiter does not cancel discovery")
    func concurrentPassesCoalesce() async throws {
        let harness = try ImportHarness()
        let source = HeldImportSource()
        let service = WorkoutImportService(store: harness.store, user: .owner,
            fetchPage: { await source.page($0, size: $1) }, fetchWorkout: { _ in HevyWorkout() },
            submit: { await harness.ingest.submitDiscoveredWorkout(workoutID: $0) },
            now: { importConnection })
        let first = Task { try await service.runOnce() }
        await source.waitUntilRequested()
        let second = Task { try await service.runOnce() }
        // Give the joining task executor time without a wall-clock sleep; the
        // first source response stays held throughout this scheduling window.
        for _ in 0..<100 { await Task.yield() }
        #expect(await source.requests == 1)
        second.cancel()
        await source.release()
        try await first.value
        try await second.value
        #expect(await source.requests == 2, "Two empty observed scans, shared by both callers")
        #expect(try await harness.store.state(for: .owner)?.bootstrapCompletedAt == importConnection)
    }

    @Test("Shrinking source history restarts a deep cursor and requires stable replacement scans")
    func shrinkingHistory() async throws {
        let harness = try ImportHarness()
        let source = ImportPageSource((1...3).map {
            [sourceWorkout("old\($0)", endedAt: importConnection.addingTimeInterval(Double(-$0)))]
        })
        let service = harness.service(source, pagesPerPass: 2)
        try await service.runOnce()
        #expect(try await harness.store.state(for: .owner)?.nextPage == 3)
        await source.replace([[sourceWorkout("replacement", endedAt: importConnection.addingTimeInterval(-10))]])
        try await service.runOnce()
        #expect(await source.pageCalls == [1, 2, 1, 1])
        #expect(await harness.processor.ids == ["replacement"])
        #expect(try await harness.store.state(for: .owner)?.bootstrapWorkoutID == "replacement")
    }

    @Test("Head checks discover an ongoing arrival while a deep bootstrap scan is unfinished")
    func headArrivalDuringDeepScan() async throws {
        let harness = try ImportHarness()
        _ = try await harness.store.connect(at: importConnection, for: .owner)
        let oldPages = (1...5).map {
            [sourceWorkout("old\($0)", endedAt: importConnection.addingTimeInterval(Double(-$0)))]
        }
        let source = ImportPageSource(oldPages)
        let service = harness.service(source, pagesPerPass: 3,
            now: { importConnection.addingTimeInterval(100) })
        try await service.runOnce()
        #expect(try await harness.store.state(for: .owner)?.nextPage == 4)
        var changed = oldPages
        changed[0].append(sourceWorkout("arrival", endedAt: importConnection.addingTimeInterval(30)))
        await source.replace(changed)
        try await service.runOnce()
        #expect(await source.pageCalls == [1, 2, 3, 1, 4, 5])
        #expect(await harness.processor.ids == ["arrival"])
        #expect(try await harness.store.state(for: .owner)?.bootstrapCompletedAt == nil)
    }

    @Test("Unordered history bootstraps one newest candidate after two complete observed scans")
    func stableBootstrap() async throws {
        let harness = try ImportHarness()
        let source = ImportPageSource([
            [sourceWorkout("middle", endedAt: importConnection.addingTimeInterval(-200))],
            [sourceWorkout("newest", endedAt: importConnection.addingTimeInterval(-100))],
            [sourceWorkout("oldest", endedAt: importConnection.addingTimeInterval(-300))]
        ])
        let service = harness.service(source)
        try await service.runOnce()
        #expect(await source.pageCalls == [1, 2, 3, 1, 2, 3])
        #expect(await source.canonicalCalls == ["newest"])
        #expect(await harness.processor.ids == ["newest"])
        let status = try await harness.store.status(configured: true, for: .owner)
        #expect(status.bootstrapWorkoutID == "newest")
        #expect(status.bootstrapCompletedAt == importConnection)
        #expect(status.lastSuccessfulImportAt == importConnection)
        try await service.runOnce()
        #expect(await harness.processor.ids == ["newest"])
    }

    @Test("A one-page pass budget still advances a deep scan and survives recreated service ownership")
    func smallBudgetMakesProgress() async throws {
        let harness = try ImportHarness()
        let source = ImportPageSource((1...3).map { index in
            [sourceWorkout("w\(index)", endedAt: importConnection.addingTimeInterval(Double(-index)))]
        })
        for _ in 0..<6 {
            // A new service each pass has no in-memory cursor to rely upon.
            try await harness.service(source, pagesPerPass: 1).runOnce()
        }
        #expect(await source.pageCalls == [1, 2, 3, 1, 2, 3])
        #expect(await harness.processor.ids == ["w1"])
        #expect(try await harness.store.state(for: .owner)?.bootstrapCompletedAt != nil)
    }

    @Test("An item shifted behind the cursor is recovered by another complete scan", arguments: [false, true])
    func sourceOffsetShift(bootstrapping: Bool) async throws {
        let harness = try ImportHarness()
        _ = try await harness.store.connect(at: importConnection, for: .owner)
        if !bootstrapping {
            try await harness.service(ImportPageSource([])).runOnce()
        }
        let offsets: [Double] = bootstrapping ? [-100, -10, -300] : [10, 20, 30]
        let workouts = zip(["a", "b", "c"], offsets).map { id, offset in
            sourceWorkout(id, endedAt: importConnection.addingTimeInterval(offset))
        }
        let source = ImportPageSource(workouts.map { [$0] })
        let service = harness.service(source, pagesPerPass: 1,
            now: { importConnection.addingTimeInterval(100) })
        try await service.runOnce() // Page one sees a, leaving b on page two.
        await source.replace([[workouts[1]], [workouts[0]], [workouts[2]]])
        // b moves onto the already-read page, so the mixed scan misses it.
        for _ in 0..<2 { try await service.runOnce() }
        #expect(await harness.processor.ids == (bootstrapping ? [] : ["a", "c"]))
        for _ in 0..<3 { try await service.runOnce() }
        #expect(await harness.processor.ids == (bootstrapping ? [] : ["a", "c", "b"]))
        if bootstrapping {
            #expect(try await harness.store.state(for: .owner)?.bootstrapCompletedAt == nil,
                "The corrected complete scan differs from the mixed scan")
        }
        for _ in 0..<3 { try await service.runOnce() }
        #expect(await harness.processor.ids == (bootstrapping ? ["b"] : ["a", "c", "b"]))
        #expect(try await harness.store.state(for: .owner)?.bootstrapWorkoutID == (bootstrapping ? "b" : nil))
    }

    @Test("A changed or disappeared candidate does not complete bootstrap or submit its stale identity", arguments: [false, true])
    func changedCanonicalCandidateRestarts(disappeared: Bool) async throws {
        let harness = try ImportHarness()
        let original = sourceWorkout("selected", endedAt: importConnection.addingTimeInterval(-100))
        let source = ImportPageSource([[original]])
        if disappeared {
            await source.removeCanonical("selected")
        } else {
            await source.override("selected", with: sourceWorkout("selected",
                endedAt: importConnection.addingTimeInterval(-200)))
        }
        try await harness.service(source).runOnce()
        let state = try #require(try await harness.store.state(for: .owner))
        #expect(state.bootstrapCompletedAt == nil)
        #expect(!state.bootstrapReady)
        #expect(state.nextPage == 1)
        #expect(await harness.processor.ids.isEmpty)
    }

    @Test("Recovery hands off at most the available source job capacity")
    func boundedHandoff() async throws {
        let runner = ImportHoldingRunner()
        let harness = try ImportHarness(runner: runner)
        _ = try await harness.store.connect(at: importConnection, for: .owner)
        let source = ImportPageSource([(1...10).map {
            sourceWorkout("w\($0)", endedAt: importConnection.addingTimeInterval(Double($0)))
        }])
        let service = harness.service(source, now: { importConnection.addingTimeInterval(100) })
        try await service.runOnce()
        var status = try await harness.store.status(configured: true, for: .owner)
        #expect(status.processingCount == 4)
        #expect(status.queuedCount == 6)
        #expect(status.lastSuccessfulImportAt == nil, "Accepted is not awarded")
        try await service.runOnce()
        status = try await harness.store.status(configured: true, for: .owner)
        #expect(status.processingCount == 4)
        #expect(status.queuedCount == 6)
        await runner.finishAll()
        try await service.runOnce()
        #expect(try await harness.store.status(configured: true, for: .owner).processingCount == 4)
        #expect(await harness.processor.ids == ["w1", "w2", "w3", "w4"])
        await runner.finishAll()
    }

    @Test("Already durable discoveries still reach ingest while Hevy is unavailable")
    func sourceFailureDoesNotStrandQueue() async throws {
        let harness = try ImportHarness()
        _ = try await harness.store.connect(at: importConnection, for: .owner)
        _ = try await harness.store.acceptPage([
            DiscoveredWorkout(workoutID: "waiting", endedAt: importConnection)
        ], page: 1, pageCount: 1, advancing: true, observedAt: importConnection, for: .owner)
        let source = ImportPageSource([])
        await source.fail(.transport(underlying: "private upstream diagnostics"))
        await #expect(throws: HevyError.self) { try await harness.service(source).runOnce() }
        #expect(await harness.processor.ids == ["waiting"])
        let status = try await harness.store.status(configured: true, for: .owner)
        #expect(status.failureCode == .sourceUnavailable)
        #expect(status.lastSuccessfulImportAt == importConnection)
        let json = String(decoding: try JSONEncoder().encode(status), as: UTF8.self)
        #expect(!json.contains("private upstream"))
    }

    @Test("An invalid page or workout cannot be accepted as an empty successful source check", arguments: [0, 1, 2])
    func invalidSourceResponse(kind: Int) async throws {
        let harness = try ImportHarness()
        let page: HevyPage<HevyWorkout> = switch kind {
        case 0: HevyPage(page: 2, pageCount: 2, items: [])
        case 1: HevyPage(page: 1, pageCount: 1, items: [HevyWorkout(id: "missing-end")])
        default: HevyPage(page: 1, pageCount: -1, items: [])
        }
        let service = WorkoutImportService(store: harness.store, user: .owner,
            fetchPage: { _, _ in page }, fetchWorkout: { _ in HevyWorkout() },
            submit: { await harness.ingest.submitDiscoveredWorkout(workoutID: $0) },
            now: { importConnection })
        await #expect(throws: WorkoutImportError.self) { try await service.runOnce() }
        let status = try await harness.store.status(configured: true, for: .owner)
        #expect(status.bootstrapCompletedAt == nil)
        #expect(status.lastCompletedSourceCheckAt == nil)
        #expect(status.lastSourceContactAt == nil)
        #expect(status.failureCode == .invalidSourceResponse)
        #expect(await harness.processor.ids.isEmpty)
    }

    @Test("Discovery and a later webhook cannot steal a slow live claim, even after five minutes")
    func slowLiveClaimIsNeverStolen() async throws {
        let runner = ImportHoldingRunner()
        let harness = try ImportHarness(runner: runner,
            now: { importConnection.addingTimeInterval(3_600) })
        // Give the persisted claim an older clock without launching another owner.
        let firstLedger = SQLiteIngestLedger(database: harness.database,
            now: { importConnection }, user: .owner)
        #expect(try await firstLedger.claim(workoutID: "slow"))
        #expect(await harness.ingest.submitDiscoveredWorkout(workoutID: "slow") == .duplicate(workoutID: "slow"))
        #expect(await harness.ingest.receive(authorizationHeader: importSecret,
            body: Data(#"{"workoutId":"slow"}"#.utf8)) == .duplicate(workoutID: "slow"))
        #expect(try await harness.ledger.status(workoutID: "slow") == .inFlight(since: importConnection))
        await runner.finishAll()
        #expect(await harness.processor.ids.isEmpty)
    }

    @Test("The sync route uses the read key and reports absence truthfully")
    func syncRouteAuthentication() async throws {
        let harness = try ImportHarness()
        let router = WebhookRouter.build(ingest: harness.ingest,
            webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: importReadKey, workoutImport: harness.store,
            workoutImportConfigured: false)
        let application = Application(router: router)
        try await application.test(.router) { client in
            try await client.execute(uri: "/sync", method: .get,
                headers: [.authorization: importSecret]) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: "/sync", method: .get,
                headers: [.authorization: importReadKey]) { response in
                #expect(response.status == .ok)
                let payload = try JSONDecoder().decode(WorkoutSyncPayload.self,
                    from: Data(response.body.readableBytesView))
                #expect(!payload.configured)
                #expect(payload.connectedAt == nil)
                #expect(payload.lastSuccessfulImportAt == nil)
            }
        }
    }
    @Test(arguments: [IronroadCore.WorkoutXPFinalizationPolicy.immediateNeutral, .energyEvidence], [true, false])
    func syncCarriesLivePolicy(policy: IronroadCore.WorkoutXPFinalizationPolicy, configured: Bool) async throws {
        let harness = try ImportHarness()
        let router = WebhookRouter.build(ingest: harness.ingest,
            webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: importReadKey,
            workoutImport: configured ? harness.store : nil,
            workoutImportConfigured: configured,
            workoutXPFinalizationPolicy: policy)
        try await Application(router: router).test(.router) { client in
            try await client.execute(uri: "/sync", method: .get,
                headers: [.authorization: importReadKey]) { response in
                #expect(response.status == .ok)
                let payload = try JSONDecoder().decode(WorkoutSyncPayload.self,
                    from: Data(response.body.readableBytesView))
                #expect(payload.configured == configured)
                #expect(payload.liveWorkoutXPFinalizationPolicy == policy)
                #expect(payload.liveWorkoutXPPolicy == .published(policy: policy))
            }
        }
    }

}
