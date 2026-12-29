import Testing
@testable import IronroadAppOrchestration

struct ChestOpeningTimelineTests {
    private typealias T = ChestOpeningTimeline

    @Test func lidStaysShutDuringThePressThenOpensMonotonically() {
        #expect(T.lid(at: 0) == 0)
        #expect(T.lid(at: T.pressMS) == 0)
        #expect(T.lid(at: T.lidUpMS) == 1)
        #expect(T.lid(at: 5_000) == 1)
        let samples = stride(from: 0.0, through: 900, by: 25).map(T.lid(at:))
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(T.press(at: 75) > 0.99)
        #expect(T.press(at: 0) == 0 && T.press(at: T.pressMS) == 0 && T.press(at: 400) == 0)
    }

    @Test func itemsNeverStartBeforeTheLidIsUpOrBeforeTheAnswer() {
        #expect(T.itemsStart(answeredAtMS: 100) == T.lidUpMS)
        #expect(T.itemsStart(answeredAtMS: 2_000) == 2_000)
    }

    @Test func itemsRiseOneAfterAnotherAndEndAtRest() {
        #expect(T.rise(item: 0, itemsAgeMS: 0) == 0)
        #expect(T.rise(item: 1, itemsAgeMS: T.itemStaggerMS - 1) == 0)
        #expect(T.rise(item: 1, itemsAgeMS: T.itemStaggerMS + 100) > 0)
        #expect(T.rise(item: 0, itemsAgeMS: 300) > T.rise(item: 1, itemsAgeMS: 300))
        let samples = stride(from: 0.0, through: 900, by: 30).map { T.rise(item: 0, itemsAgeMS: $0) }
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(T.rise(item: 2, itemsAgeMS: T.settledAfter(itemCount: 3)) == 1)
    }

    @Test func settlesWhenTheLastItemLandsAndAnEmptyDropSettlesAtOnce() {
        #expect(T.settledAfter(itemCount: 3) == 2 * T.itemStaggerMS + T.itemRiseMS)
        #expect(!T.isSettled(itemCount: 3, itemsAgeMS: T.settledAfter(itemCount: 3) - 1))
        #expect(T.isSettled(itemCount: 3, itemsAgeMS: T.settledAfter(itemCount: 3)))
        #expect(T.isSettled(itemCount: 0, itemsAgeMS: 0))
    }

    @Test func badgePopsOnlyAfterItsItemLandsAndEndsAtFullSize() {
        #expect(T.badgeScale(item: 0, itemsAgeMS: T.itemRiseMS - 1) == 0)
        #expect(T.badgeScale(item: 0, itemsAgeMS: T.itemRiseMS + 125) > 0)
        #expect(abs(T.badgeScale(item: 0, itemsAgeMS: T.itemRiseMS + 250) - 1) < 1e-9)
    }

    @Test func aFailedChestShakesThenStopsDead() {
        #expect(T.shake(at: 100) != 0)
        #expect(T.shake(at: T.shakeMS) == 0)
    }

    @Test func restingSlotsCentreEachRowNearestTheChestFirst() {
        #expect(T.restingSlot(index: 0, count: 1).column == 0)
        #expect((0..<3).map { T.restingSlot(index: $0, count: 3).column } == [-1, 0, 1])
        #expect((0..<2).map { T.restingSlot(index: $0, count: 2).column } == [-0.5, 0.5])
        let five = (0..<5).map { T.restingSlot(index: $0, count: 5) }
        #expect(five.map(\.row) == [0, 0, 0, 1, 1])
        #expect(five[3].column == -0.5 && five[4].column == 0.5)
        #expect(T.rows(count: 5) == 2 && T.rows(count: 0) == 0 && T.rows(count: 3) == 1)
    }
}
