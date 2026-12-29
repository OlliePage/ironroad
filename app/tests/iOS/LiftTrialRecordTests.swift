import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// A lift's part of the trial record, through the app's own store, panel and
/// announcer, as it is read off the disk.
@Suite("What a lift writes down")
@MainActor
struct LiftTrialRecordTests {
    @Test("From where each set came, the press refused and why, and who said that rest was over; and not what was lifted")
    func aLift() async throws {
        let bench = try PanelBench(), rows = try bench.plant().blocks[0].rows.map(\.id), app = await bench.openInFront()
        app.store.log(.repetitions(8))
        await bench.until { bench.asked > 0 }
        await bench.rest()
        bench.now += 60
        app.store.isAway = true
        await app.host.press(.logSet(rowID: rows[1], repetitions: 8))
        await app.host.press(.addRest(seconds: 15))
        bench.now += 1
        await app.host.press(.logSet(rowID: rows[2], repetitions: 8))
        // Looked at, and put down with twenty seconds to go.
        bench.now += 144
        app.store.isAway = false
        app.store.isAway = true
        bench.restEnds(at: PanelBench.six + 226)
        await bench.until { !bench.awake.isHeld }
        let lines = bench.trialLines
        #expect(TrialRecord.header(try #require(lines.first))?.kind == "lift")
        #expect(lines.dropFirst() == [
            "0.0, session takenUpAgain", "0.0, set logged app", "0.0, rest started", "60.0, rest leftToNotice",
            "60.0, rest cutShort", "60.0, set logged lockScreen", "60.0, rest started", "60.0, rest leftToNotice", "60.0, rest leftToNotice",
            "61.0, press tooSoon", "226.0, rest over panel 1",
        ])
    }

    @Test("A set that could not be kept is a press refused, and no set")
    func notKept() async throws {
        let bench = try PanelBench(), row = try bench.plant().blocks[0].rows[0].id, app = bench.open()
        let folder = try bench.draftFile.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        await app.host.press(.logSet(rowID: row, repetitions: 8))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        #expect(bench.trialLines.contains("0.0, press notKept") && !bench.trialLines.contains { $0.contains("set logged") })
    }

    @Test("Finished, gone on with, finished and saved, and what the server's silence was")
    func theEnd() async throws {
        let bench = try PanelBench()
        try bench.plant()
        bench.mayCall = true
        let app = bench.open()
        app.store.log(.repetitions(8))
        bench.now += 30
        await app.store.beginFinish()
        app.store.keepGoing()
        bench.now += 5
        await app.store.beginFinish()
        _ = await app.store.save()
        #expect(bench.trialLines.suffix(4) == [
            "30.0, session finished", "30.0, session keptGoing", "35.0, session finished", "35.0, save submission noSignal",
        ])
    }
}
