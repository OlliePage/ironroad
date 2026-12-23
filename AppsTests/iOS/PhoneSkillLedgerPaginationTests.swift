@testable import Ironroad
import IronroadCore
import XCTest

@MainActor
final class PhoneSkillLedgerPaginationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testContinuationKeepsAuthoritativeWeeksForTheParentChart() async throws {
        for hasNewWeeks in [true, false] {
            let fixture = WorkoutReadFixture()
            defer { fixture.removeCache() }
            let old = weeks(xp: 110), fresh = weeks(xp: 2_547)
            let first = page(entries: [entry("one")], cursor: "older", weekly: old, today: 40)
            let next = page(entries: [entry("two"), entry("one")], cursor: nil,
                weekly: hasNewWeeks ? fresh : nil, today: hasNewWeeks ? 2_477 : nil)
            let calls = ControlledWorkoutRead(next)
            let model = PhoneSkillLedgerViewModel(skill: .chest, settings: fixture.settings,
                request: { _ in first }, pageRequest: { skill, cursor in
                    XCTAssertEqual(skill, .chest)
                    XCTAssertEqual(cursor, "older")
                    return try await calls.read()
                })
            await model.refresh()
            XCTAssertEqual(model.payload?.weeklyXP, old)
            await model.loadMore()
            // The parent observes this same model after returning from XP HISTORY.
            XCTAssertEqual(model.payload?.weeklyXP, hasNewWeeks ? fresh : old)
            XCTAssertEqual(model.payload?.todayXP, hasNewWeeks ? 2_477 : 40)
            XCTAssertEqual(model.payload?.entries.map(\.id), ["one", "two"])
            XCTAssertEqual(model.payload?.hasMore, false)
            XCTAssertNil(model.payload?.nextCursor)
            XCTAssertNil(model.errorMessage)
            let count = await calls.calls
            XCTAssertEqual(count, 1)
        }
    }

    func testOldServerWeeksRemainUnknownUnlessContinuationSuppliesThem() async {
        for supplied in [true, false] {
            let fixture = WorkoutReadFixture()
            defer { fixture.removeCache() }
            let first = page(entries: [], cursor: "older", weekly: nil)
            let next = page(entries: [], cursor: nil, weekly: supplied ? weeks(xp: 500) : nil)
            let model = PhoneSkillLedgerViewModel(skill: .chest, settings: fixture.settings,
                request: { _ in first }, pageRequest: { _, _ in next })
            await model.refresh()
            await model.loadMore()
            XCTAssertEqual(model.payload?.weeklyXP, next.weeklyXP)
        }
    }

    func testFailedContinuationDoesNotEraseWeeksOrRows() async {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let first = page(entries: [entry("one")], cursor: "older", weekly: weeks(xp: 100))
        let model = PhoneSkillLedgerViewModel(skill: .chest, settings: fixture.settings,
            request: { _ in first }, pageRequest: { _, _ in throw SkillsAPIError.malformedResponse })
        await model.refresh()
        await model.loadMore()
        XCTAssertEqual(model.payload, first)
        XCTAssertNotNil(model.errorMessage)
    }

    func testAccountRefreshRejectsThePreviousAccountsInFlightContinuation() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let first = page(entries: [entry("old-account")], cursor: "older", weekly: weeks(xp: 100))
        let next = page(entries: [entry("old-page")], cursor: nil, weekly: weeks(xp: 200))
        let firstRead = ControlledWorkoutRead(first)
        let continuation = ControlledWorkoutRead(next)
        await continuation.holdNext()
        let model = PhoneSkillLedgerViewModel(skill: .chest, settings: fixture.settings,
            request: { _ in try await firstRead.read() }, pageRequest: { _, _ in try await continuation.read() })
        await model.refresh()
        let pending = Task { await model.loadMore() }
        try await continuation.waitForCalls(1)
        fixture.settings.readKey = "different-account"
        let other = page(entries: [], cursor: nil, weekly: nil)
        await firstRead.succeed(other)
        await model.refresh()
        await continuation.release(1)
        await pending.value
        XCTAssertEqual(model.payload, other)
        XCTAssertNil(model.payload?.weeklyXP)
    }

    private func weeks(xp: Double) -> [WeeklyXPPayload] {
        SkillWeeklyXP.weekStarts(containing: now).map { .init(weekStart: $0, xp: xp) }
    }
    private func page(entries: [SkillLedgerEntryPayload], cursor: String?, weekly: [WeeklyXPPayload]?,
                      today: Double? = nil) -> SkillLedgerPayload {
        .init(skill: "chest", displayName: "Chest", activeEffects: [], entries: entries,
            hasMore: cursor != nil, nextCursor: cursor, weeklyXP: weekly, todayXP: today)
    }
    private func entry(_ id: String) -> SkillLedgerEntryPayload {
        .init(id: id, workoutID: id, workoutTitle: "Training", occurredAt: now,
            exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: 100,
            kind: "earned", detailsAvailable: false)
    }
}
