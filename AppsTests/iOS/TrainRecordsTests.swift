import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// What the workout's one store does when a set beats a record.
@Suite("Records in a workout")
@MainActor
struct TrainRecordsTests {
    @MainActor private final class Clock { var now = Date(timeIntervalSince1970: 1_798_394_400) }

    private let clock = Clock()

    /// Bench Press with 80 × 8 as its best, 80 kg aimed at, and two minutes' rest.
    private func store() -> LiveWorkoutStore {
        let clock = clock, target = LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8)
        let marks = LiftRecordMarks(group: "bench", sets: [LiftRecordSet(type: "normal", weightKilograms: 80, repetitions: 8)])
        let start = TrainStartPayload(
            schemaVersion: 1, routineID: "a", title: "A",
            exercises: [.init(templateID: "79D0BB3A", title: "Bench Press", notes: nil, supersetID: nil, restSeconds: 120, targets: Array(repeating: target, count: 5))],
            figures: .init(player: .init(schemaVersion: 1, scoringVersion: 9, instant: clock.now, bodyMassKilograms: 90, energyMultiplier: 1,
                                         trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []),
                           exercises: [.init(templateID: "79D0BB3A", title: "Bench Press", entryKind: .weighted, shares: [],
                                             marks: TrainRecordMarks(standing: marks))]), lastXP: nil)
        let store = LiveWorkoutStore(.init(
            client: { nil }, scope: { "one" }, energy: { nil }, now: { clock.now }, isReady: true, canLog: true,
            defaults: UserDefaults(suiteName: "records-\(UUID().uuidString)")!,
            files: LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent("records-\(UUID().uuidString)"))))
        store.adopt(home: TrainHomePayload(schemaVersion: 1, parts: .init([.lift])), routine: nil, workout: LiveWorkout(start, id: UUID(), at: clock.now), problem: nil)
        return store
    }

    /// Whether the road is open so long after the last set.
    private func opens(_ store: LiveWorkoutStore, after seconds: TimeInterval) -> Bool {
        let place = TrainPlace(), workout = store.workout!, now = workout.rest!.startedAt.addingTimeInterval(seconds)
        place.followRest(workout, now: now, isPad: false, isBlocked: store.roadWaitsUntil.map { $0 > now } ?? false)
        return place.showsRoad(workout)
    }

    @Test("The road waits for the pill to be read, and for an ordinary set as before")
    func roadWaits() {
        let store = store()
        store.log(.repetitions(8))
        #expect(store.announcements.isEmpty && !opens(store, after: 1.9) && opens(store, after: 2.1))
        store.log(.repetitions(9))
        #expect(store.announcements.map(\.line) == [.record(.oneRepMax, figure: 104)])
        #expect(store.announcements.first?.startsAt == clock.now.addingTimeInterval(1.06))
        #expect(!opens(store, after: 4.6) && opens(store, after: 4.8))
    }

    @Test("A second record waits for the first; one taken back is not said; out of sight nothing is kept")
    func queue() throws {
        let store = store(), block = try #require(store.workout?.blocks.first?.id)
        store.log(.repetitions(9))
        clock.now += 1
        store.log(.repetitions(10))
        let waiting = store.announcements
        #expect(waiting.count == 2 && waiting[1].startsAt == waiting[0].endsAt)
        store.undoLast(in: block)
        #expect(store.announcements == [waiting[0]])
        store.announcementEnded(waiting[0].id)
        #expect(store.announcements.isEmpty)
        store.log(.repetitions(11))
        store.endAnnouncements()
        #expect(store.announcements.isEmpty && opens(store, after: 2.1))
        store.isAway = true
        store.log(.repetitions(12))
        #expect(store.announcements.isEmpty)
    }

    @Test("A record taken out and put back is not said again, though nobody saw it the first time")
    func putBack() throws {
        let store = store(), first = try #require(store.workout?.current)
        store.isAway = true
        store.log(.repetitions(9))
        store.isAway = false
        store.removeSet(first)
        store.putBackSet()
        #expect(store.workout?.row(first)?.loggedAt == clock.now && store.announcements.isEmpty && store.hit == nil)
    }

    @Test("A record put right is not said again, and its rosette goes with the figure")
    func putRight() throws {
        let store = store(), first = try #require(store.workout?.current)
        for count in [9, 8, 8, 8, 8] {
            store.log(.repetitions(count))
            clock.now += 1
        }
        store.endAnnouncements()
        for (count, isRecord) in [(10, true), (8, false), (9, true)] {
            store.change {
                $0.bringForward(first.block)
                $0.correct(first)
            }
            store.putRight(.repetitions(count))
            let hits = LiveRecords(try #require(store.workout)).hits(for: first.row)
            #expect(store.announcements.isEmpty && hits.isEmpty != isRecord, "\(count)")
        }
    }

    @Test("A finished row has the rosette for its number, and keeps its letter")
    func rows() throws {
        let store = store()
        store.log(.repetitions(8))
        store.log(.repetitions(9))
        try store.change { $0.setKind("failure", try #require($0.current)) }
        store.log(.repetitions(10))
        let workout = try #require(store.workout)
        let rows = LiveWorkoutPresentation(workout: workout, reading: nil, road: nil).rows(workout.blocks[0])
        #expect(rows.map(\.hasRecord) == [false, true, true, false, false])
        #expect(rows.map(\.mark) == ["1", "2", "F", "4", "5"])
    }
}
