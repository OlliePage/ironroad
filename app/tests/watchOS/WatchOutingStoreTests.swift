import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch outings: finding and keeping", .serialized)
struct WatchOutingStoreTests {
    private let bench = OutingBench()
    private var store: WatchOutingStore { bench.store }
    private var sent: [String] {
        get throws { try bench.server.bodies.map { try APIJSONCoding.decode(HealthActivitySubmission.self, from: $0).workoutUUID } }
    }

    // MARK: Asking

    @Test("Health is asked only from a tap, and only when it has something to ask")
    func asksOnlyFromATap() async {
        await store.setActive(true)
        #expect(store.panel == .ask && store.showsPanelInHistory)
        #expect(bench.health.timesAsked == 0 && bench.health.begunFrom.isEmpty)
        await store.lookInHealth()
        #expect(bench.health.timesAsked == 1)
        #expect(store.panel == .looking(lastFound: nil) && !store.showsPanelInHistory)

        let other = OutingBench()
        other.health.hasSomethingToAsk = false
        await other.startLooking()
        #expect(other.health.timesAsked == 0)
    }

    @Test("When Health cannot be asked, the button stays for another tap")
    func askingCanFail() async {
        bench.health.refusesToAsk = true
        await store.setActive(true)
        await store.lookInHealth()
        #expect(store.panel == .ask && store.showsPanelInHistory && !store.isAsking)
        #expect(bench.health.begunFrom.isEmpty)
    }

    @Test("The tap is remembered, and a restart goes on looking from the same place")
    func theTapIsRemembered() async throws {
        await bench.startLooking()
        try await bench.hand(anchor: "here")
        bench.restart()
        await store.setActive(true)
        #expect(bench.health.timesAsked == 1)
        #expect(bench.health.begunFrom.last == Data("here".utf8))
    }

    @Test("It looks only while Ironroad is open")
    func looksOnlyWhileActive() async throws {
        await bench.startLooking()
        try await bench.hand(anchor: "here")
        await store.setActive(false)
        try await bench.until { !bench.health.isListening }
        await store.refresh()
        #expect(bench.health.begunFrom.count == 1)
        await store.setActive(true)
        #expect(bench.health.begunFrom == [nil, Data("here".utf8)])
    }

    @Test("An outing Health hands over late is caught by the same reading")
    func handedOverLate() async throws {
        await bench.startLooking()
        let run = OutingBench.outing(), walk = OutingBench.outing(.walking, metres: 4_000)
        try await bench.hand(run)
        try await bench.hand(walk)
        #expect(try sent == [run.id, walk.id])
        #expect(bench.health.begunFrom.count == 1)
    }

    // MARK: What counts

    @Test("An outing counts when it ends on or after the start of the day of the tap")
    func startLine() async throws {
        await bench.startLooking()
        let line = OutingBench.startOfDay
        let before = OutingBench.outing(endedAt: line.addingTimeInterval(-1))
        let on = OutingBench.outing(endedAt: line)
        let across = OutingBench.outing(endedAt: line.addingTimeInterval(600))
        try await bench.hand(before, on, across)
        try await bench.until { store.rows.isEmpty }
        #expect(try sent == [on.id, across.id])
        #expect(store.panel == .looking(lastFound: across.end))
    }

    @Test("The start line never moves back, or forward")
    func startLineIsSavedOnce() async throws {
        await bench.startLooking()
        #expect(try bench.saved().progress.startLine == OutingBench.startOfDay)
        for days in [3.0, -3] {
            bench.now = OutingBench.noon.addingTimeInterval(days * 86_400)
            bench.restart()
            await store.setActive(true)
            #expect(try bench.saved().progress.startLine == OutingBench.startOfDay)
        }
    }

    @Test("What the iPhone would score another way is left to it, without a word")
    func onlyDistance() async throws {
        await bench.startLooking()
        let walk = OutingBench.outing(.walking, minutes: 60, metres: 5_000)
        let swim = OutingBench.outing(.swimming, minutes: 30, metres: 1_200)
        let ride = OutingBench.outing(.cycling, metres: 15_000, watts: 180)
        try await bench.hand(
            OutingBench.outing(.cycling, metres: 15_000, isIndoor: true),
            OutingBench.outing(.cycling, metres: 15_000, watts: 180, isIndoor: true),
            OutingBench.outing(.running, metres: nil),
            OutingBench.outing(.running, minutes: 10, metres: 90_000),
            OutingBench.outing(.yoga, metres: nil), OutingBench.outing(.tennis, metres: 3_000),
            walk, swim, ride)
        try await bench.until { store.rows.isEmpty }
        #expect(Set(try sent) == [walk.id, swim.id, ride.id])
        // The iPhone sends a ride's power with it, so this does too.
        let watts = try bench.server.bodies.compactMap {
            try APIJSONCoding.decode(HealthActivitySubmission.self, from: $0).averageWatts
        }
        #expect(watts == [180])
    }

    @Test("The bytes are the iPhone's own for the same outing")
    func sameBytesAsTheIPhone() async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        try await bench.hand(run)
        guard case .submit(let submission, _) = try HealthActivityAdapter.outcome(
            for: run, maximumHeartRate: 190, restingHeartRate: 60, version: .current, now: bench.now)
        else { Issue.record("The iPhone would not send it."); return }
        #expect(bench.server.bodies == [try APIJSONCoding.encode(submission)])
    }

    // MARK: Never losing one

    @Test("A lost answer sends the same bytes again, and a repeat opens nothing")
    func lostAnswer() async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        try await bench.keepOffline(run)
        bench.now += 3_600
        bench.restart()
        bench.server.answers = [StandInServer.answer(duplicate: true)]
        await store.setActive(true)
        #expect(bench.server.bodies.count == 2 && bench.server.bodies[0] == bench.server.bodies[1])
        #expect(store.rows.isEmpty && bench.news.isEmpty)
        #expect(try bench.saved().kept.isEmpty)
    }

    @Test("An outing purged from Health while it waits is still sent")
    func purge() async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        try await bench.keepOffline(run)
        // All Health says of a purge is that there is nothing new.
        try await bench.hand(anchor: "purged")
        #expect(store.rows.map(\.id) == [run.id])
        await store.refresh()
        #expect(store.rows.isEmpty)
        #expect(Set(try sent) == [run.id])
    }

    @Test("An outing that could not be written is read again, and nothing after it moves the place past it")
    func outingNotWritten() async throws {
        await bench.startLooking()
        try await bench.hand(anchor: "before")
        let run = OutingBench.outing(), next = OutingBench.outing(.walking, metres: 4_000)
        // A folder in the way of this outing's file alone: the place could still be saved.
        let folder = try #require(try FileManager.default.contentsOfDirectory(at: bench.folder, includingPropertiesForKeys: nil).first)
        let inTheWay = folder.appendingPathComponent("kept-\(run.id).json")
        try FileManager.default.createDirectory(at: inTheWay.appendingPathComponent("full"), withIntermediateDirectories: true)
        bench.health.hand([run], anchor: "after")
        bench.health.hand([next], anchor: "later")
        try await bench.until { !bench.health.isListening }
        try FileManager.default.removeItem(at: inTheWay)
        #expect(try bench.saved().kept.isEmpty)
        #expect(try bench.saved().progress.anchor == Data("before".utf8))

        await store.refresh()
        #expect(bench.health.begunFrom.last == Data("before".utf8))
        try await bench.hand(run, next)
        #expect(Set(try sent) == [run.id, next.id])
    }

    @Test("Stopping between an outing and its place keeps the bytes first written")
    func readTwice() async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        try await bench.keepOffline(run)
        let first = try #require(try bench.saved().kept.first)
        // Health hands over the same outing with a corrected distance.
        let again = RecordedCardioWorkout(
            id: run.id, activity: run.activity, start: run.start, end: run.end, heartRateSamples: [],
            activeEnergyKilocalories: nil, distanceMetres: 8_100, activityType: .running, activeSeconds: run.activeSeconds)
        try await bench.hand(again)
        #expect(try bench.saved().kept == [first])
    }

    @Test("A locked Watch is tried again next time, from the same place")
    func wristLocked() async throws {
        await bench.startLooking()
        try await bench.hand(anchor: "here")
        await store.setActive(false)
        bench.health.nextError = .locked
        await store.setActive(true)
        await bench.quiet()
        #expect(store.panel == .looking(lastFound: nil))
        await store.refresh()
        #expect(bench.health.isListening)
        #expect(bench.health.begunFrom == [nil, Data("here".utf8), Data("here".utf8)])
    }

    @Test("Files that will not open yet are not taken for empty")
    func beforeTheFirstUnlock() async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        try await bench.keepOffline(run)
        let files = try FileManager.default.subpathsOfDirectory(atPath: bench.folder.path)
            .map { bench.folder.appendingPathComponent($0) }.filter { $0.pathExtension == "json" }
        #expect(files.count == 2)
        for file in files { try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path) }
        bench.restart()
        await store.setActive(true)
        #expect(bench.server.bodies.count == 1 && bench.health.begunFrom.count == 1)
        for file in files { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
        await store.refresh()
        #expect(try sent == [run.id, run.id])
    }

    @Test("A saved place that makes no sense is read again from the start")
    func unreadablePlace() async throws {
        await bench.startLooking()
        try await bench.hand(anchor: "broken")
        await store.setActive(false)
        bench.health.nextError = .anchorUnreadable
        await store.setActive(true)
        try await bench.until { try bench.saved().progress.anchor == nil }
        await store.refresh()
        #expect(bench.health.begunFrom.last == .some(nil))
        #expect(try bench.saved().progress.startLine == OutingBench.startOfDay)
    }

    @Test("A damaged outing is set aside and Health read again; the others are sent")
    func damagedOuting() async throws {
        await bench.startLooking()
        let run = OutingBench.outing(), walk = OutingBench.outing(.walking, metres: 4_000)
        try await bench.keepOffline(run, walk)
        let file = try #require(try FileManager.default.subpathsOfDirectory(atPath: bench.folder.path)
            .first { $0.contains(run.id) })
        try Data("{".utf8).write(to: bench.folder.appendingPathComponent(file))
        bench.restart()
        await store.setActive(true)
        #expect(try sent.last == walk.id)
        #expect(bench.health.begunFrom.last == .some(nil))
        try await bench.hand(run)
        #expect(try sent.last == run.id)
        #expect(store.rows.isEmpty)
    }

    @Test("A damaged reading asks for a new tap and still sends what was kept")
    func damagedReading() async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        try await bench.keepOffline(run)
        let file = try #require(try FileManager.default.subpathsOfDirectory(atPath: bench.folder.path)
            .first { $0.hasSuffix("progress.json") })
        try Data("{".utf8).write(to: bench.folder.appendingPathComponent(file))
        bench.restart()
        await store.setActive(true)
        #expect(store.panel == .ask)
        #expect(try sent == [run.id, run.id])
    }

    @Test("The folder names nobody and stays out of the backup")
    func theFolder() async throws {
        bench.permission = .init(scope: "https://ironroad.example|someone", readsOutings: true, changesOff: false)
        await bench.startLooking()
        let folder = try #require(try FileManager.default.contentsOfDirectory(
            at: bench.folder, includingPropertiesForKeys: [.isExcludedFromBackupKey]).first)
        #expect(folder.lastPathComponent.count == 64 && folder.lastPathComponent.allSatisfy(\.isHexDigit))
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    // MARK: The iPhone's switches and the account

    @Test("Either switch off forgets what was kept and stops looking; on again draws a new line without a new tap",
          arguments: [WatchOutingPermission(scope: "first", readsOutings: false, changesOff: false),
                      .init(scope: "first", readsOutings: true, changesOff: true),
                      .init(scope: "first", readsOutings: nil, changesOff: true)])
    func switchedOff(_ off: WatchOutingPermission) async throws {
        await bench.startLooking()
        try await bench.keepOffline(OutingBench.outing())
        bench.permission = off
        await store.refresh()
        #expect(store.rows.isEmpty)
        #expect(store.panel == (off.changesOff ? .changesOff : .offOnPhone))
        #expect(try bench.saved() == .init(scope: "first", progress: .init(asked: true), kept: [], visitor: .init()))
        try await bench.until { !bench.health.isListening }

        bench.now += 2 * 86_400
        bench.permission = .init(scope: "first", readsOutings: true, changesOff: false)
        await store.refresh()
        #expect(bench.health.isListening && bench.health.begunFrom.last == .some(nil))
        #expect(try bench.saved().progress.startLine == OutingBench.startOfDay.addingTimeInterval(2 * 86_400))
        #expect(bench.health.timesAsked == 1)
        #expect(bench.server.bodies.count == 1)
    }

    @Test("Not known changes nothing: it goes on as it was")
    func notKnown() async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        try await bench.keepOffline(run)
        bench.permission = .init(scope: "first", readsOutings: nil, changesOff: false)
        bench.restart()
        await store.setActive(true)
        #expect(bench.health.isListening)
        #expect(try sent == [run.id, run.id])
        #expect(store.panel == .looking(lastFound: run.end))
    }

    @Test("Before the iPhone has said, there is nothing to tap")
    func notKnownYet() async {
        bench.permission = .init(scope: "first", readsOutings: nil, changesOff: false)
        await store.setActive(true)
        #expect(store.panel == .notKnown)
        await store.lookInHealth()
        #expect(bench.health.timesAsked == 0 && bench.health.begunFrom.isEmpty)
    }

    @Test("While no key can be had there is no button that promises to send; what is kept already stays, and it goes on looking")
    func noKeyToBeHad() async throws {
        let impossible = WatchOutingPermission(scope: "first", readsOutings: true, changesOff: false, isPossible: false)
        bench.permission = impossible
        await store.setActive(true)
        #expect(store.panel == .notPossible)
        await store.lookInHealth()
        #expect(bench.health.timesAsked == 0 && bench.health.begunFrom.isEmpty)

        bench.permission = .init(scope: "first", readsOutings: true, changesOff: false)
        await store.refresh()
        #expect(store.panel == .ask)
        await bench.startLooking()
        let run = OutingBench.outing()
        try await bench.keepOffline(run)
        bench.permission = impossible
        await store.refresh()
        #expect(store.panel == .looking(lastFound: run.end))
        #expect(bench.health.isListening)
        #expect(try bench.saved().progress.startLine == OutingBench.startOfDay)
    }

    @Test("While the account is not known everything is kept and nothing is done",
          arguments: [nil, WatchOutingPermission(scope: RecoveryEnergyScopeIdentity.unconfigured, readsOutings: false, changesOff: true)])
    func accountNotKnown(_ permission: WatchOutingPermission?) async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        try await bench.keepOffline(run)
        let before = try bench.saved()
        bench.permission = permission
        await store.refresh()
        try await bench.until { !bench.health.isListening }
        bench.restart()
        await store.setActive(true)
        #expect(bench.server.bodies.count == 1 && bench.health.begunFrom.count == 1)
        #expect(try bench.saved() == before)
    }

    @Test("Another account forgets the first one's outings, once the iPhone has said what it may do")
    func anotherAccount() async throws {
        await bench.startLooking()
        try await bench.keepOffline(OutingBench.outing())
        bench.permission = .init(scope: "second", readsOutings: nil, changesOff: false)
        await store.refresh()
        #expect(store.rows.isEmpty)
        #expect(try bench.saved("first").kept.count == 1)

        bench.permission = .init(scope: "second", readsOutings: true, changesOff: false)
        bench.now += 86_400
        await store.refresh()
        #expect(try bench.saved("first").kept.isEmpty)
        #expect(bench.server.bodies.count == 1)
        // The second player has not tapped, and gets a line of their own.
        #expect(store.panel == .ask)
        await store.lookInHealth()
        #expect(try bench.saved("second").progress.startLine == OutingBench.startOfDay.addingTimeInterval(86_400))
    }

    @Test("An answer that comes back to another account changes nothing")
    func accountChangesDuringASend() async throws {
        await bench.startLooking()
        let walk = OutingBench.outing(.walking, endedAt: OutingBench.noon.addingTimeInterval(-7_200), metres: 4_000)
        let run = OutingBench.outing()
        // The walk is taken. The account changes while the run is on its way.
        bench.server.duringSend = { [weak bench] in
            guard let bench, bench.server.bodies.count == 2 else { return }
            bench.permission = .init(scope: "second", readsOutings: nil, changesOff: false)
        }
        bench.health.hand([run, walk], anchor: "found")
        try await bench.until { bench.permission?.scope == "second" }
        await bench.quiet()
        #expect(bench.server.bodies.count == 2 && bench.news.isEmpty)
        #expect(try bench.saved("first").kept.map(\.id) == [run.id])
    }

    @Test("A batch that arrives after the switch went off is not kept")
    func batchAfterTheSwitch() async throws {
        await bench.startLooking()
        bench.permission = .init(scope: "first", readsOutings: false, changesOff: false)
        bench.health.hand([OutingBench.outing()], anchor: "late")
        try await bench.until { !bench.health.isListening }
        #expect(try bench.saved().kept.isEmpty)
        #expect(bench.server.bodies.isEmpty)
    }

    // MARK: The clock

    @Test("A clock put back behind the start line reads nothing until it is right")
    func clockBeforeTheLine() async throws {
        await bench.startLooking()
        await store.setActive(false)
        bench.now -= 86_400
        await store.setActive(true)
        #expect(bench.health.begunFrom.count == 1)
        bench.now += 86_400
        await store.refresh()
        #expect(bench.health.begunFrom.count == 2)
    }

    @Test("An outing that ends later than the clock waits for it, since the server would refuse it for good")
    func outingFromTheFuture() async throws {
        await bench.startLooking()
        let run = OutingBench.outing(endedAt: bench.now.addingTimeInterval(3_600))
        try await bench.hand(run)
        #expect(bench.server.bodies.isEmpty && store.rows.map(\.reason) == [nil])
        bench.now += 3_600
        await store.refresh()
        #expect(try sent == [run.id])
    }
}
