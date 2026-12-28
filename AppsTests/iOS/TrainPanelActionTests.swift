import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// A press on the Lock Screen with nobody watching: the app has just been
/// started for it, has no screen, and finds the workout on the disk.
@Suite("A press with the app closed")
@MainActor
struct TrainPanelActionTests {
    @Test("Log set is on the disk, with its rest from the press")
    func logsWithTheAppClosed() throws {
        let bench = try PanelBench(), row = try bench.plant().blocks[0].rows[0].id
        bench.now += 60
        #expect(bench.open().store.perform(.logSet(rowID: row, repetitions: 8)) == .go)
        let workout = try #require(bench.open().store.workout), set = workout.blocks[0].rows[0]
        #expect(set.set.repetitions == 8 && set.set.weightKilograms == 80 && set.loggedAt == bench.now)
        #expect(workout.rest?.startedAt == bench.now && workout.rest?.endsAt == bench.now + 150)
    }

    @Test("A second tap lands on the next set's button and logs nothing")
    func twoPressesLogOneSet() async throws {
        let bench = try PanelBench(), rows = try bench.plant().blocks[0].rows.map(\.id), app = bench.open()
        await app.host.press(.logSet(rowID: rows[0], repetitions: 8))
        let once = bench.draft
        bench.now += 0.4
        await app.host.press(.logSet(rowID: rows[1], repetitions: 8))
        #expect(bench.draft == once && once?.blocks[0].loggedCount == 1 && once?.rest?.endsAt == PanelBench.six + 150)
        #expect(app.store.perform(.logSet(rowID: rows[1], repetitions: 8)) == .tooSoon)
    }

    @Test("On a slow phone the second tap is told by when it was made and when the panel had been drawn")
    func aSlowPhone() async throws {
        let bench = try PanelBench(), workout = try bench.plant(), rows = workout.blocks[0].rows.map(\.id)
        bench.panels.add(workout.id, .lift(workout, reading: nil, revision: 1, now: bench.now) { _ in nil })
        let app = bench.open()
        // The first is on the disk eight seconds before the panel shows the next set.
        bench.panels.onUpdate = { bench.now += 8 }
        await app.host.press(.logSet(rowID: rows[0], repetitions: 8))
        bench.panels.onUpdate = nil
        #expect(bench.panels.lift?.next?.rowID == rows[1])
        let tapped = bench.now + 1
        // And the app is long busy before it comes to the second.
        bench.now += 20
        await app.host.press(.logSet(rowID: rows[1], repetitions: 8), at: tapped)
        #expect(bench.draft?.blocks[0].loggedCount == 1)
        // One made now is for the next set.
        await app.host.press(.logSet(rowID: rows[1], repetitions: 8))
        #expect(bench.draft?.blocks[0].loggedCount == 2)
    }

    @Test("A set logged in the app since the panel was drawn is not logged again, and the panel is put right")
    func aStalePanelLogsNothing() async throws {
        let bench = try PanelBench(), workout = try bench.plant(), rows = workout.blocks[0].rows.map(\.id)
        bench.panels.add(workout.id, .lift(workout, reading: nil, revision: 1, now: bench.now) { _ in nil })
        #expect(bench.panels.lift?.next?.rowID == rows[0])
        try bench.files.write(LiveWorkoutDraft(deviceID: "bench", revision: 2, updatedAt: bench.now, body: {
            var workout = workout
            try workout.log(.repetitions(8), at: bench.now)
            return workout
        }()), scope: "one")
        let file = try bench.draftFile, bytes = try Data(contentsOf: file)
        bench.now += 60
        await bench.open().host.press(.logSet(rowID: rows[0], repetitions: 8))
        #expect(try Data(contentsOf: file) == bytes)
        #expect(bench.panels.lift?.next?.rowID == rows[1] && bench.panels.lift?.rest != nil)
    }

    @Test("Nobody would see that a set was not kept, so it is not logged, and can be pressed again")
    func diskFirst() async throws {
        let bench = try PanelBench(), workout = try bench.plant(), row = workout.blocks[0].rows[0].id
        let folder = try bench.draftFile.deletingLastPathComponent().path, app = bench.open()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        await app.host.press(.logSet(rowID: row, repetitions: 8))
        #expect(app.store.workout == workout && app.store.problem == nil && bench.notice.shown == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        #expect(bench.draft == workout)
        await app.host.press(.logSet(rowID: row, repetitions: 8))
        #expect(bench.draft?.blocks[0].loggedCount == 1)
    }

    @Test("Another count is kept through a closed app, and is what is logged")
    func changedRepsSurvive() async throws {
        let bench = try PanelBench(), workout = try bench.plant(), row = workout.blocks[0].rows[0].id
        bench.panels.add(workout.id, .lift(workout, reading: nil, revision: 1, now: bench.now) { _ in nil })
        await bench.open().host.press(.changeRepetitions(rowID: row, by: 1))
        let drawn = try #require(bench.panels.lift?.next?.repetitions)
        #expect(drawn == 9)
        await bench.open().host.press(.logSet(rowID: row, repetitions: drawn))
        #expect(bench.draft?.blocks[0].rows.map(\.set.repetitions) == [9, 8, 8, 8])
    }

    @Test("A count the panel has not shown yet is still the one logged", arguments: [([1], 8, 9), ([1, 1], 8, 10), ([1, -1], 9, 8)])
    func countNotDrawnYet(steps: [Int], drawn: Int, logged: Int) async throws {
        let bench = try PanelBench(), row = try bench.plant().blocks[0].rows[0].id, app = bench.open()
        for step in steps { await app.host.press(.changeRepetitions(rowID: row, by: step)) }
        await app.host.press(.logSet(rowID: row, repetitions: drawn))
        #expect(bench.draft?.blocks[0].rows.map(\.set.repetitions) == [logged, 8, 8, 8])
    }

    @Test("A count stops at one and at the end of the strip", arguments: [(30, 1), (1, -1)])
    func countStops(from count: Int, by step: Int) throws {
        let bench = try PanelBench(), row = try bench.plant(repetitions: count).blocks[0].rows[0].id, store = bench.open().store
        #expect(store.perform(.changeRepetitions(rowID: row, by: step)) == .go)
        #expect(store.workout?.blocks[0].rows[0].set.repetitions == count)
    }

    @Test("A workout that cannot be read yet is not taken for none")
    func unreadableIsNotEmpty() async throws {
        let bench = try PanelBench(), workout = try bench.plant(), row = workout.blocks[0].rows[0].id
        bench.panels.add(workout.id, .lift(workout, reading: nil, revision: 1, now: bench.now) { _ in nil })
        let file = try bench.draftFile, bytes = try Data(contentsOf: file)
        // Before the first unlock after a restart it is there and will not open.
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let app = bench.open()
        await app.host.press(.logSet(rowID: row, repetitions: 8))
        await bench.rest()
        #expect(app.store.workout == nil && bench.panels.all.count == 1 && bench.panels.updates == 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test("Fifteen seconds more on a rest going on, and fifteen from now on one that is over")
    func moreRest() throws {
        let bench = try PanelBench()
        try bench.plant { try $0.log(.repetitions(8), at: PanelBench.six) }
        let store = bench.open().store
        bench.now += 100
        store.perform(.addRest(seconds: 15))
        #expect(bench.draft?.rest?.endsAt == PanelBench.six + 165)
        bench.now += 100
        store.perform(.addRest(seconds: 15))
        #expect(bench.draft?.rest?.endsAt == bench.now + 15)
    }

    @Test("No button on the panel ends a hold, and the set after it can be logged once it is over")
    func duringAHold() throws {
        let bench = try PanelBench(), workout = try bench.plant(hold: true) { $0.startHold(targetSeconds: 45, at: PanelBench.six) }
        let store = bench.open().store, press = workout.blocks[1].rows[0].id
        bench.now += 20
        #expect(store.perform(.logSet(rowID: press, repetitions: 8)) == .notThisSet && store.perform(.addRest(seconds: 15)) == .noRest)
        #expect(bench.draft == workout)
        bench.now += 60
        #expect(store.perform(.logSet(rowID: press, repetitions: 8)) == .go)
        #expect(bench.draft?.blocks.map(\.loggedCount) == [1, 1] && bench.draft?.blocks[0].rows[0].loggedAt == PanelBench.six + 50)
    }

    @Test("The disk first, then the end of rest, and the panel last")
    func inOrder() async throws {
        let bench = try PanelBench(), workout = try bench.plant(), row = workout.blocks[0].rows[0].id
        bench.panels.add(workout.id, .lift(workout, reading: nil, revision: 1, now: bench.now) { _ in nil })
        bench.panels.onUpdate = {
            #expect(bench.draft?.blocks[0].loggedCount == 1)
            #expect(bench.notice.shown == .init(endsAt: bench.now + 150, title: "Rest is over", body: "Press\nSet 2 of 4"))
        }
        await bench.open().host.press(.logSet(rowID: row, repetitions: 8))
        #expect(bench.panels.updates == 1)
    }

    @Test("Where alerts were refused a press sets none, and it never asks")
    func alertsRefused() async throws {
        let bench = try PanelBench(), row = try bench.plant().blocks[0].rows[0].id
        bench.alertsAreAllowed = false
        await bench.open().host.press(.logSet(rowID: row, repetitions: 8))
        #expect(bench.draft?.rest != nil && bench.notice.shown == nil && bench.asked == 0)
    }
}
