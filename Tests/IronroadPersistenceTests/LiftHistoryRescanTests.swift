import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

private let day: Double = 86_400
private let firstDay = Date(timeIntervalSince1970: 1_646_611_200) // 7 Mar 2022
private let connectedAt = firstDay.addingTimeInterval(1_000 * day)

/// A Hevy account in memory: newest first, paged exactly as `/v1/workouts`
/// pages, with `GET /v1/workouts/{id}` answering 404 for anything deleted.
/// `afterPage` lets a test change the account between two page reads, which
/// is the only way the review's page-boundary shift can be reproduced.
private actor FakeHevyAccount {
    private(set) var workouts: [HevyWorkout]
    private var afterPage: [Int: @Sendable (FakeHevyAccount) async -> Void] = [:]
    private(set) var singleFetches: [String] = []

    init(count: Int) {
        workouts = (0..<count).reversed().map { FakeHevyAccount.workout("w\($0)", dayOffset: $0, reps: 5) }
    }

    static func workout(_ id: String, dayOffset: Int, reps: Double) -> HevyWorkout {
        let formatter = ISO8601DateFormatter()
        let ended = firstDay.addingTimeInterval(Double(dayOffset) * day)
        return HevyWorkout(
            id: id, title: "Push",
            startTime: formatter.string(from: ended.addingTimeInterval(-3_600)),
            endTime: formatter.string(from: ended),
            exercises: [
                HevyExercise(
                    index: 0, title: "Bench Press (Barbell)", exerciseTemplateID: "BB",
                    sets: [HevySet(index: 0, type: .normal, weightKg: 100, reps: reps)]
                )
            ]
        )
    }

    func onceAfterPage(_ page: Int, _ change: @escaping @Sendable (FakeHevyAccount) async -> Void) {
        afterPage[page] = change
    }

    func delete(_ id: String) {
        workouts.removeAll { $0.id == id }
    }

    func replace(_ workout: HevyWorkout) {
        guard let position = workouts.firstIndex(where: { $0.id == workout.id }) else { return }
        workouts[position] = workout
    }

    func page(_ number: Int, size: Int) async -> HevyPage<HevyWorkout> {
        let pageCount = (workouts.count + size - 1) / size
        let start = (number - 1) * size
        let items = start < workouts.count ? Array(workouts[start..<min(start + size, workouts.count)]) : []
        let result = HevyPage(page: number, pageCount: pageCount, items: items)
        if let change = afterPage.removeValue(forKey: number) {
            await change(self)
        }
        return result
    }

    func workout(id: String) throws -> HevyWorkout {
        singleFetches.append(id)
        guard let found = workouts.first(where: { $0.id == id }) else {
            throw HevyError.workoutNotFound(id: id)
        }
        return found
    }
}

private final class SteppingClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) { current = start }

    var now: Date {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func advance(by seconds: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        current = current.addingTimeInterval(seconds)
    }
}

private struct Harness {
    let database: IronroadDatabase
    let account: FakeHevyAccount
    let clock: SteppingClock
    let service: LiftHistoryImportService

    static let rescanInterval: Duration = .seconds(7 * 86_400)

    init(workouts: Int) async throws {
        database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(
                sql: "INSERT INTO workout_import_state (user_id, connected_at) VALUES ('owner', ?)",
                arguments: [connectedAt.timeIntervalSince1970]
            )
        }
        let account = FakeHevyAccount(count: workouts)
        let clock = SteppingClock(connectedAt.addingTimeInterval(day))
        self.account = account
        self.clock = clock
        service = LiftHistoryImportService(
            store: SQLiteLiftHistoryImportStore(database: database), user: .owner,
            fetchPage: { page, size in await account.page(page, size: size) },
            fetchWorkout: { id in try await account.workout(id: id) },
            constants: LiftHistoryImportConstants(
                pageSize: 10, pagePause: .zero, retryInterval: .zero, idleInterval: .zero,
                rescanInterval: Self.rescanInterval, maximumPagesPerPass: 60
            ),
            now: { clock.now }
        )
    }

    func historyIDs() async throws -> Set<String> {
        try await database.writer.read { db in
            Set(try String.fetchAll(db, sql: "SELECT workout_id FROM lift_history_workout WHERE user_id = 'owner'"))
        }
    }

    func repetitions(_ workoutID: String) async throws -> [Double] {
        try await database.writer.read { db in
            try Double.fetchAll(
                db, sql: "SELECT repetitions FROM lift_history_set WHERE user_id = 'owner' AND workout_id = ?",
                arguments: [workoutID]
            )
        }
    }

    /// The first scan, then its confirming second scan.
    func importAndConfirm() async throws {
        try await service.runOnce()
        clock.advance(by: 60)
        try await service.runOnce()
    }

    func runWeeklyRescan() async throws {
        clock.advance(by: 7 * day + 1)
        try await service.runOnce()
    }
}

@Suite("Lift history re-scan against a changing Hevy account")
struct LiftHistoryRescanTests {
    @Test("A history workout later deleted in Hevy stops counting after the weekly re-scan")
    func deletedWorkoutStopsCounting() async throws {
        let harness = try await Harness(workouts: 25)
        try await harness.importAndConfirm()
        #expect(try await harness.historyIDs().count == 25)

        await harness.account.delete("w7")
        try await harness.runWeeklyRescan()

        let ids = try await harness.historyIDs()
        #expect(ids.count == 24)
        #expect(!ids.contains("w7"))
        #expect(try await harness.repetitions("w7").isEmpty, "a removed workout's sets must go with it")
    }

    @Test("A history workout later edited in Hevy counts its new sets after the weekly re-scan")
    func editedWorkoutIsRefreshed() async throws {
        let harness = try await Harness(workouts: 25)
        try await harness.importAndConfirm()
        #expect(try await harness.repetitions("w3") == [5])

        await harness.account.replace(FakeHevyAccount.workout("w3", dayOffset: 3, reps: 8))
        try await harness.runWeeklyRescan()

        #expect(try await harness.repetitions("w3") == [8])
    }

    @Test("A history workout edited to end after the cutoff stops counting as history")
    func workoutMovedPastTheCutoffLeavesHistory() async throws {
        let harness = try await Harness(workouts: 25)
        try await harness.importAndConfirm()

        await harness.account.replace(FakeHevyAccount.workout("w0", dayOffset: 1_001, reps: 5))
        try await harness.runWeeklyRescan()

        #expect(!(try await harness.historyIDs().contains("w0")))
    }

    @Test("A workout shifted off a page boundary by a mid-scan deletion is filled by the confirming pass")
    func confirmingPassFillsAShiftedWorkout() async throws {
        let harness = try await Harness(workouts: 25)
        // Newest first: page 1 holds w24…w15, page 2 w14…w5. Deleting w24
        // after page 1 is read slides w14 onto page 1, which has gone.
        await harness.account.onceAfterPage(1) { account in await account.delete("w24") }

        try await harness.service.runOnce()
        let afterFirstScan = try await harness.historyIDs()
        #expect(!afterFirstScan.contains("w14"), "the fixture must reproduce the missed workout")
        #expect(afterFirstScan.contains("w24"))

        harness.clock.advance(by: 60)
        try await harness.service.runOnce()

        let confirmed = try await harness.historyIDs()
        #expect(confirmed.contains("w14"))
        #expect(!confirmed.contains("w24"))
        #expect(confirmed.count == 24)
    }

    @Test("Removal needs Hevy's own 404: a workout merely absent from the pages is kept and refreshed")
    func absentButPresentWorkoutIsKept() async throws {
        let harness = try await Harness(workouts: 25)
        try await harness.importAndConfirm()

        // The same shift during a weekly re-scan: w14 is already counted but
        // slides onto page 1 after page 1 was read, so the pages never show
        // it. Only Hevy's own answer for w14 may decide whether it goes.
        await harness.account.onceAfterPage(1) { account in await account.delete("w24") }
        try await harness.runWeeklyRescan()

        // w24 was read on page 1 before its deletion, so this scan still
        // counts it; the next scan's confirmation removes it.
        #expect(try await harness.historyIDs().contains("w14"), "w14 was skipped by the pages but Hevy still has it")
        #expect(await harness.account.singleFetches == ["w14"])
    }

    @Test("Nothing is re-read from Hevy before the weekly interval has passed")
    func noRescanBeforeTheInterval() async throws {
        let harness = try await Harness(workouts: 25)
        try await harness.importAndConfirm()
        await harness.account.delete("w7")

        harness.clock.advance(by: 6 * day)
        try await harness.service.runOnce()

        #expect(try await harness.historyIDs().contains("w7"))
    }
}
