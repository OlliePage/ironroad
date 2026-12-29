import Foundation
import IronroadCore
import Testing
import UserNotifications

@testable import Ironroad

/// The one alert a rest has: there only while the app is away, and only if the
/// player said it may be. No screen and no real notification is involved.
@Suite("Rest alert")
@MainActor
struct RestAlertTests {
    nonisolated private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    @MainActor private final class ScriptedAlert: RestAlerting {
        struct Shown: Equatable { let endsAt: Date, title: String, body: String }
        private(set) var shown: Shown?
        func set(endsAt: Date, title: String, body: String) { shown = .init(endsAt: endsAt, title: title, body: body) }
        func cancel() { shown = nil }
    }

    /// Three sets of one lift, 90 s of rest after each.
    @MainActor private final class Device {
        let alert = ScriptedAlert(), defaults = UserDefaults(suiteName: "rest-\(UUID().uuidString)")!
        let files = LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent("rest-\(UUID().uuidString)"))
        var now = six, isAllowed = true, asked = 0, holds = 0

        func store() -> LiveWorkoutStore {
            let set = LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8), sprint = LoggedSet(kind: "normal", distanceMetres: 400)
            let payload = TrainStartPayload(
                schemaVersion: 1, routineID: "push-a", title: "Push A",
                exercises: [.init(templateID: "press", title: "Press", notes: nil, supersetID: nil, restSeconds: 90, targets: [set, set, set]),
                            .init(templateID: "run", title: "Run", notes: nil, supersetID: nil, restSeconds: 90, targets: [sprint]),
                            .init(templateID: "hold", title: "Hold", notes: nil, supersetID: nil, restSeconds: 90,
                                  targets: Array(repeating: LoggedSet(kind: "normal", durationSeconds: 45), count: holds))],
                figures: .init(player: .init(schemaVersion: 1, scoringVersion: 9, instant: six, bodyMassKilograms: 80, energyMultiplier: 1,
                                             trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []),
                               exercises: [.init(templateID: "press", title: "Press", entryKind: .weighted, shares: [], rollingBest: nil),
                                           .init(templateID: "run", title: "Run", entryKind: .distance,
                                                 activity: .init(type: .running, countsDistance: true), shares: [], rollingBest: nil),
                                           .init(templateID: "hold", title: "Hold", entryKind: .timed, shares: [], rollingBest: nil)]),
                lastXP: nil)
            let client = SkillsAPIClient(baseURL: URL(string: "https://rest.invalid")!, readKey: "read", transport: { request in
                (try APIJSONCoding.encode(payload), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            })
            return LiveWorkoutStore(.init(client: { client }, scope: { "one" }, energy: { nil }, now: { self.now }, isReady: true,
                                          canLog: true, defaults: defaults, files: files, restAlert: alert,
                                          askForAlerts: { self.asked += 1; return self.isAllowed }))
        }
    }

    /// In front, with the first set logged and the question about alerts answered.
    private func resting(_ device: Device) async throws -> LiveWorkoutStore {
        let store = device.store()
        try await store.start(routineID: "push-a")
        store.isAway = false
        store.log(.repetitions(8))
        try await answered(device, 1)
        return store
    }

    private func answered(_ device: Device, _ count: Int) async throws {
        for _ in 0..<200 where device.asked < count { try await Task.sleep(for: .milliseconds(5)) }
        // The answer is taken in just after it is given.
        try await Task.sleep(for: .milliseconds(20))
    }

    @Test("Away with rest left, there is one alert for the instant it ends, and coming back takes it away")
    func away() async throws {
        let device = Device(), store = try await resting(device)
        #expect(device.alert.shown == nil)
        device.now += 50
        store.isAway = true
        #expect(device.alert.shown == .init(endsAt: Self.six + 90, title: "Rest is over", body: "Press\nSet 2 of 3"))
        store.isAway = false
        #expect(device.alert.shown == nil)
        device.now += 60
        store.isAway = true
        #expect(device.alert.shown == nil, "It was over before the app went away")
    }

    @Test("A rest moved before or while the app is away moves its alert")
    func moved() async throws {
        let device = Device(), store = try await resting(device)
        store.change { $0.moveRest(by: 15, now: device.now) }
        store.isAway = true
        #expect(device.alert.shown?.endsAt == Self.six + 105)
        store.change { $0.moveRest(by: 15, now: device.now) }
        #expect(device.alert.shown?.endsAt == Self.six + 120)
    }

    @Test("Undo, START NOW and Discard take the alert away", arguments: ["undo", "run", "discard"])
    func cancelled(by way: String) async throws {
        let device = Device(), store = try await resting(device), blocks = try #require(store.workout?.blocks)
        if way == "run" { store.change { $0.bringForward(blocks[1].id) } }
        store.isAway = true
        try #require(device.alert.shown != nil)
        switch way {
        case "undo": store.undoLast(in: blocks[0].id)
        case "run": store.change { $0.startClock(at: device.now + 5) }
        default: store.discard()
        }
        #expect(device.alert.shown == nil)
    }

    @Test("After the last set there is nothing to come back for")
    func lastSet() async throws {
        let device = Device(), store = try await resting(device), run = try #require(store.workout?.blocks[1])
        store.log(.repetitions(8))
        store.log(.repetitions(8))
        store.change { $0.setTime(95, .init(block: run.id, row: run.rows[0].id)) }
        store.logDistance(.init(block: run.id, row: run.rows[0].id))
        try #require(store.workout?.current == nil)
        store.isAway = true
        #expect(device.alert.shown == nil)
    }

    @Test("A hold left running has the alert of the rest after it, and coming back takes it away")
    func holdLeftRunning() async throws {
        let device = Device()
        device.holds = 2
        let store = try await resting(device), hold = try #require(store.workout?.blocks[2].id)
        store.change { $0.bringForward(hold) }
        device.now += 60
        store.startHold()
        #expect(store.workout?.rest == nil && device.alert.shown == nil)
        device.now += 22
        store.isAway = true
        #expect(device.alert.shown == .init(endsAt: Self.six + 200, title: "Rest is over", body: "Hold\nSet 2 of 2"))
        device.now += 68
        store.isAway = false
        #expect(store.workout?.blocks[2].loggedCount == 1 && device.alert.shown == nil)
    }

    @Test("The workout's last set is a hold: nothing to come back for")
    func lastHoldLeftRunning() async throws {
        let device = Device()
        device.holds = 1
        let store = try await resting(device), blocks = try #require(store.workout?.blocks)
        for row in blocks[0].rows.dropFirst() + blocks[1].rows {
            let block = blocks[0].rows.contains { $0.id == row.id } ? blocks[0].id : blocks[1].id
            store.change { $0.removeSet(.init(block: block, row: row.id)) }
        }
        device.now += 60
        store.startHold()
        try #require(store.workout?.hold != nil)
        store.isAway = true
        #expect(device.alert.shown == nil)
    }

    @Test("Permission is asked for once, by the first rest and not by going away")
    func asksOnce() async throws {
        let device = Device(), store = device.store()
        try await store.start(routineID: "push-a")
        store.isAway = false
        try await Task.sleep(for: .milliseconds(30))
        #expect(device.asked == 0)
        store.log(.repetitions(8))
        device.now += 60
        store.log(.repetitions(8))
        try await answered(device, 1)
        #expect(device.asked == 1 && !store.saysAlertsAreOff)

        // The rest of one that opens away from the player asks nobody.
        let other = Device()
        let second = other.store()
        try await second.start(routineID: "push-a")
        second.log(.repetitions(8))
        second.isAway = true
        try await Task.sleep(for: .milliseconds(30))
        #expect(other.asked == 0 && other.alert.shown == nil)
    }

    @Test("Refused, no alert is set, and the bar says so in one rest and never again")
    func refused() async throws {
        let device = Device()
        device.isAllowed = false
        let store = try await resting(device)
        #expect(store.saysAlertsAreOff)
        store.isAway = true
        #expect(device.alert.shown == nil)
        store.isAway = false
        device.now += 60
        store.log(.repetitions(8))
        #expect(!store.saysAlertsAreOff)
        try await answered(device, 2)
        #expect(!store.saysAlertsAreOff)

        let next = device.store()
        next.isAway = false
        #expect(next.workout?.rest != nil)
        try await answered(device, 3)
        #expect(!next.saysAlertsAreOff)

        // Allowed in Settings meanwhile: the next rest has its alert.
        device.isAllowed = true
        device.now += 60
        next.log(.repetitions(8))
        try await answered(device, 4)
        next.isAway = true
        #expect(device.alert.shown != nil)
    }

    @Test("Closed for a minute of a rest of ninety seconds, it has thirty left")
    func closed() async throws {
        let device = Device()
        _ = try await resting(device)
        device.now += 60
        let store = device.store()
        #expect(try #require(store.workout?.rest).endsAt.timeIntervalSince(device.now) == 30)
    }

    /// A system that answers nothing until it is let.
    private final class SlowNotices: DeviceNotices, @unchecked Sendable {
        private let lock = NSLock(), gate = DispatchSemaphore(value: 0)
        private var heard: [String] = []
        var answered: [String] { lock.withLock { heard } }
        func answer(_ count: Int) { for _ in 0..<count { gate.signal() } }
        func add(_ notice: UNNotificationRequest) { take("add " + notice.content.title) }
        func remove(_ id: String) { take("remove " + id) }

        private func take(_ call: String) {
            // Waiting on the main thread here would stop the test as it does the app.
            let isMain = Thread.isMainThread
            if !isMain { gate.wait() }
            lock.withLock { heard.append(isMain ? "on the main thread: " + call : call) }
        }
    }

    @Test("A slow system holds nobody up, and a late cancel leaves the newer alert")
    func slowSystem() async throws {
        let system = SlowNotices(), alert = LocalRestAlert(request: "rest", notices: system), end = Date.now + 90
        alert.set(endsAt: end, title: "One", body: "")
        alert.cancel()
        alert.set(endsAt: end, title: "Two", body: "")
        #expect(system.answered.isEmpty)
        system.answer(3)
        for _ in 0..<4_000 where system.answered.count < 3 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(system.answered == ["add One", "remove rest", "add Two"])
    }
}
