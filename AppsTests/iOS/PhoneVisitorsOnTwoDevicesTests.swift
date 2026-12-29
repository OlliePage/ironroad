import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// One account's visitors, as the server would hold them for all its devices.
private actor VisitorServer {
    var enabled: Bool
    var hasRoadwarden = true
    var refusesSwitch = false
    var seenStatus: Int?
    var completed: [RandomEventPayload] = []
    var active: RandomEventPayload?
    var departed: [RandomEventPayload] = []
    private(set) var switched: [Bool] = []
    private(set) var seen: [String] = []
    private(set) var reads = 0
    private var offline = false
    private var silent = false
    private var passed: TimeInterval = 0
    let clock: Date

    init(enabled: Bool = true, clock: Date) { self.enabled = enabled; self.clock = clock }

    func set(completed: [RandomEventPayload] = [], active: RandomEventPayload? = nil, departed: [RandomEventPayload] = []) {
        self.completed = completed; self.active = active; self.departed = departed
    }
    func withoutRoadwarden() { hasRoadwarden = false }
    func refuseSwitch(_ value: Bool) { refusesSwitch = value }
    func answerSeen(with status: Int?) { seenStatus = status }
    func goOffline(_ value: Bool) { offline = value }
    func neverAnswer(_ value: Bool) { silent = value }
    func pass(_ seconds: TimeInterval) { passed += seconds }

    private var payload: RandomEventsPayload {
        .init(enabled: enabled, active: active, completed: completed, departed: departed,
              serverNow: clock.addingTimeInterval(passed))
    }
    func visits() async throws -> RandomEventsPayload {
        reads += 1
        if silent { try await Task.sleep(for: .seconds(60)) }
        if offline { throw SkillsAPIError.transport }
        return payload
    }
    func register(_ value: Bool) throws -> RandomEventsPayload {
        if refusesSwitch { throw SkillsAPIError.transport }
        switched.append(value)
        if hasRoadwarden { enabled = value }
        return payload
    }
    func mark(_ id: Int64, _ rewarded: Bool) throws -> RandomEventSeenReceipt {
        seen.append("\(id):\(rewarded)")
        if let seenStatus { throw PhoneRandomEventRequestError.httpStatus(seenStatus) }
        return .init(eventID: id, seenAt: clock)
    }
}

@MainActor
private final class StillHealth: CardioHealthReading {
    var isHealthDataAvailable = true
    var changeHandler: (() async -> Void)?
    func requestReadAuthorization() async throws {}
    func startObserving() async {}
    func stopObserving() async {}
    func workoutChanges(after anchorData: Data?, since activationAt: Date) async throws -> HealthKitWorkoutChanges {
        .init(addedWorkouts: [], deletedWorkoutIDs: [], anchorData: nil)
    }
    func workouts(ids: Set<String>) async throws -> [RecordedCardioWorkout] { [] }
    func maximumHeartRate(inYearEnding end: Date) async throws -> Double? { nil }
    func ageInYears(at date: Date) throws -> Double? { nil }
    func restingHeartRate(inDaysEnding end: Date, days: Int) async throws -> Double? { nil }
}

/// A device's own clock, which a test can put forward.
private final class WallClock: @unchecked Sendable {
    private let lock = NSLock()
    private var ahead: TimeInterval = 0
    var now: Date { lock.withLock { Date().addingTimeInterval(ahead) } }
    func advance(by seconds: TimeInterval) { lock.withLock { ahead += seconds } }
}

/// One of the player's devices, with its own files.
@MainActor
private final class Device {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let settings = ConnectionSettings.preview()
    let server: VisitorServer
    let wall = WallClock()
    private(set) var cardio: CardioAwardStore
    private(set) var store: PhoneRandomEventStore
    private var scope: String { RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey) }

    /// `cardioOn` nil leaves the saved choice unread.
    init(_ server: VisitorServer, cardioOn: Bool? = false, saved: PhoneRandomEventDocument? = nil) async throws {
        self.server = server
        settings.serverURLString = "https://visitors.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        (cardio, store) = Self.open(settings, root, server, wall)
        if let cardioOn {
            var document = CardioAwardLocalDocument(activationAt: server.clock)
            document.enabled = cardioOn
            try await CardioAwardPersistence(rootOverride: root).save(document, scope: scope)
            await cardio.start()
        }
        if let saved { try await PhoneRandomEventPersistence(rootOverride: root).save(saved, scope: scope) }
    }

    private static func open(_ settings: ConnectionSettings, _ root: URL, _ server: VisitorServer, _ wall: WallClock)
        -> (CardioAwardStore, PhoneRandomEventStore) {
        let cardio = CardioAwardStore(settings: settings, persistence: .init(rootOverride: root), healthKit: StillHealth())
        return (cardio, PhoneRandomEventStore(
            settings: settings, cardioAwards: cardio, persistence: .init(rootOverride: root),
            fetchEvents: { _, _ in try await server.visits() },
            submitCompletion: { _, _, _, _ in throw SkillsAPIError.invalidRequest },
            registerCapability: { _, _, on in try await server.register(on) },
            markSeen: { _, _, id, rewarded in try await server.mark(id, rewarded) },
            now: { wall.now }))
    }

    func relaunch() async {
        store.setActive(false)
        (cardio, store) = Self.open(settings, root, server, wall)
        await cardio.start()
    }
    func refresh(_ times: Int = 1) async { for _ in 0..<times { await store.refresh() } }
    func document() async throws -> PhoneRandomEventDocument { try await PhoneRandomEventPersistence(rootOverride: root).load(scope: scope) }
    func close() { store.setActive(false); try? FileManager.default.removeItem(at: root) }
}

@MainActor
@Suite("Visitors on two devices")
struct PhoneVisitorsOnTwoDevicesTests {
    private let clock = Date()

    private func visit(_ id: Int64, completedAgo: TimeInterval? = nil, leftAgo: TimeInterval? = nil, seen: Bool = false) -> RandomEventPayload {
        .init(id: id, visitorID: .roadwarden, templateID: .distanceOuting, params: .init(skill: .endurance, target: 5_000),
              conditionText: "Cover 5 km in one outing", pitch: .atLevel, targetLevel: 20, lampGrade: .lesser,
              cosmeticAlreadyOwned: false, arrivedAt: clock.addingTimeInterval(-90 * 86_400),
              departsAt: leftAgo.map { clock.addingTimeInterval(-$0) }, completedAt: completedAgo.map { clock.addingTimeInterval(-$0) },
              reward: completedAgo == nil ? [] : [.init(itemID: "lamp_lesser", quantity: 1)],
              rewardWorkoutID: completedAgo == nil ? nil : "derived-proof", seenAt: seen ? clock : nil)
    }

    /// The receipts leave outside the refresh, so they are waited for.
    private func seen(_ server: VisitorServer, count: Int) async -> [String] {
        for _ in 0..<200 where await server.seen.count < count { try? await Task.sleep(for: .milliseconds(10)) }
        try? await Task.sleep(for: .milliseconds(30))
        return await server.seen
    }

    private func until(_ done: @MainActor () async -> Bool) async {
        for _ in 0..<1_000 {
            if await done() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: The Roadwarden's one switch

    @Test func aDeviceWithCardioOffLeavesTheRoadwardenAlone() async throws {
        let server = VisitorServer(clock: clock); await server.set(active: visit(1))
        let tablet = try await Device(server, cardioOn: false); defer { tablet.close() }
        await tablet.refresh(3)
        #expect(await server.switched.isEmpty && tablet.store.currentEvent?.id == 1)
    }

    @Test func aDeviceWithCardioOnAsksForHimWhenAnotherSentHimAway() async throws {
        let server = VisitorServer(enabled: false, clock: clock); await server.set(active: visit(1))
        let phone = try await Device(server, cardioOn: true); defer { phone.close() }
        await phone.refresh()
        #expect(await server.switched == [true] && phone.store.currentEvent?.id == 1)
        await phone.refresh(2)
        #expect(await server.switched == [true])
    }

    @Test func heIsAskedForAgainWhenAnotherDeviceSendsHimAwayTwice() async throws {
        let server = VisitorServer(enabled: false, clock: clock); await server.set(active: visit(1))
        let phone = try await Device(server, cardioOn: true); defer { phone.close() }
        await phone.refresh()
        _ = try await server.register(false)
        await phone.refresh()
        #expect(await server.switched == [true, false, true] && phone.store.currentEvent?.id == 1)
    }

    @Test func turningCardioOffHereSendsHimAwayOnceAcrossRelaunches() async throws {
        let server = VisitorServer(clock: clock)
        let phone = try await Device(server, cardioOn: true); defer { phone.close() }
        await phone.refresh()
        await phone.cardio.setEnabled(false)
        await phone.refresh(2)
        await phone.relaunch()
        await phone.refresh(2)
        #expect(await server.switched == [false])
    }

    @Test func twoDevicesNeverArgue() async throws {
        let server = VisitorServer(enabled: false, clock: clock)
        let phone = try await Device(server, cardioOn: true), tablet = try await Device(server, cardioOn: false)
        defer { phone.close(); tablet.close() }
        for _ in 0..<3 { await phone.refresh(); await tablet.refresh() }
        #expect(await server.switched == [true])
    }

    @Test func aChoiceNotYetReadIsNotOff() async throws {
        let server = VisitorServer(clock: clock)
        var saved = PhoneRandomEventDocument(); saved.hasRoadwarden = true
        let phone = try await Device(server, cardioOn: nil, saved: saved); defer { phone.close() }
        await phone.refresh(2)
        #expect(await server.switched.isEmpty)
    }

    @Test func aServerWithoutHimIsAskedOnceAndAFailedAskStillShowsTheVisits() async throws {
        let server = VisitorServer(enabled: false, clock: clock)
        await server.withoutRoadwarden(); await server.set(completed: [visit(7, completedAgo: 60)])
        await server.refuseSwitch(true)
        let phone = try await Device(server, cardioOn: true); defer { phone.close() }
        await phone.refresh()
        #expect(phone.store.currentEvent?.id == 7)
        await server.refuseSwitch(false)
        await phone.refresh(3)
        #expect(await server.switched == [true])
    }

    // MARK: A reward and a farewell are each seen once

    @Test func whatAnotherDeviceOpenedIsNotShownAgain() async throws {
        let server = VisitorServer(clock: clock)
        await server.set(completed: [visit(1, completedAgo: 60, seen: true), visit(2, completedAgo: 90 * 86_400, seen: true)])
        let tablet = try await Device(server); defer { tablet.close() }
        await tablet.refresh()
        #expect(tablet.store.currentEvent == nil)
        // And the same for a device that has lain idle, whose bag must be read again.
        var idle = PhoneRandomEventDocument(); idle.cachedAt = clock.addingTimeInterval(-60 * 86_400)
        let second = try await Device(server, saved: idle); defer { second.close() }
        await second.refresh()
        #expect(second.store.currentEvent == nil && second.store.completionRevision == 1)
    }

    @Test func aRewardWaitingHereClosesWhenOpenedElsewhereUnlessItsCasketIsOpen() async throws {
        for (stage, stays) in [("stamp", false), ("casket", true)] {
            let server = VisitorServer(clock: clock); await server.set(completed: [visit(1, completedAgo: 60)])
            let tablet = try await Device(server); defer { tablet.close() }
            await tablet.refresh()
            #expect(await tablet.store.setPresentationStage(stage))
            await server.set(completed: [visit(1, completedAgo: 60, seen: true)])
            await tablet.refresh()
            #expect((tablet.store.currentEvent != nil) == stays)
        }
    }

    @Test func aRewardOpenedElsewhereIsNotOpenedAgainFromTheBoard() async throws {
        let server = VisitorServer(clock: clock); await server.set(completed: [visit(1, completedAgo: 60)])
        let tablet = try await Device(server); defer { tablet.close() }
        await tablet.refresh()
        // The answer it holds is moments old, so nothing is asked.
        await tablet.store.askBeforeReopening()
        #expect(await server.reads == 1 && tablet.store.currentEvent?.id == 1)
        // With no connection, what is held here still opens.
        tablet.wall.advance(by: 60)
        await server.goOffline(true)
        await tablet.store.askBeforeReopening()
        #expect(tablet.store.currentEvent?.id == 1)
        await server.goOffline(false)
        await server.set(completed: [visit(1, completedAgo: 60, seen: true)])
        await tablet.store.askBeforeReopening()
        #expect(tablet.store.currentEvent == nil)
    }

    /// The visit opens under the same lock as a read, so a read that is let go
    /// must give the lock back, whether the board or the app itself began it,
    /// and before any other that was asked for behind it.
    @Test(arguments: 0...2)
    func aRewardIsNotKeptWaitingForAServerThatNeverAnswers(alreadyAsked: Int) async throws {
        let server = VisitorServer(clock: clock); await server.set(completed: [visit(1, completedAgo: 60)])
        let tablet = try await Device(server); defer { tablet.close() }
        await tablet.refresh()
        tablet.wall.advance(by: 60)
        await server.neverAnswer(true)
        let store = tablet.store
        if alreadyAsked > 0 {
            Task { await store.refresh() }
            while await server.reads < 2 { try await Task.sleep(for: .milliseconds(5)) }
        }
        if alreadyAsked > 1 { await store.refresh() }
        let began = ContinuousClock.now
        await store.askBeforeReopening(for: .milliseconds(200))
        #expect(await store.setReturnDestination("quests", eventID: 1))
        #expect(ContinuousClock.now - began < .seconds(20))
        #expect(store.currentEvent?.id == 1)
        guard alreadyAsked == 2 else { #expect(await server.reads == 2); return }
        // The read behind it follows, and the visit's first button does not wait for that one either.
        while await server.reads < 3 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await store.setPresentationStage("casket", eventID: 1))
        #expect(ContinuousClock.now - began < .seconds(20))
        // It is asked again.
        while await server.reads < 4 { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func aNewDeviceShowsOnlyAFreshRewardAndTheVisitorWhoIsHere() async throws {
        let server = VisitorServer(clock: clock)
        await server.set(completed: [visit(1, completedAgo: 40 * 86_400), visit(2, completedAgo: 3_600)], active: visit(3))
        let tablet = try await Device(server); defer { tablet.close() }
        await tablet.refresh()
        #expect(tablet.store.currentEvent?.id == 2)
        #expect(await tablet.store.setPresentationStage("finished"))
        #expect(tablet.store.currentEvent?.id == 3, "Old rewards must not hide today's visitor")
        await tablet.refresh()
        #expect(await seen(server, count: 1) == ["2:true"], "A reward passed over was never seen")
    }

    @Test func finishingARewardTellsTheServerOnceAndAFailedTellingIsRepeated() async throws {
        let server = VisitorServer(clock: clock); await server.set(completed: [visit(1, completedAgo: 60)])
        let phone = try await Device(server); defer { phone.close() }
        await phone.refresh()
        await server.answerSeen(with: 503)
        #expect(await phone.store.setPresentationStage("finished"))
        #expect(await seen(server, count: 1) == ["1:true"])
        await server.answerSeen(with: nil)
        await phone.refresh()
        #expect(await seen(server, count: 2) == ["1:true", "1:true"])
        await phone.refresh(3)
        #expect(await seen(server, count: 2).count == 2)
    }

    @Test func anOlderServerIsToldOnce() async throws {
        let server = VisitorServer(clock: clock); await server.set(completed: [visit(1, completedAgo: 60)])
        await server.answerSeen(with: 404)
        let phone = try await Device(server); defer { phone.close() }
        await phone.refresh()
        #expect(await phone.store.setPresentationStage("finished"))
        await phone.refresh(3)
        #expect(await seen(server, count: 1) == ["1:true"])
        // Updated while this app stayed in memory: told when it is next opened.
        await server.answerSeen(with: nil)
        phone.store.setActive(false)
        phone.store.setActive(true)
        await phone.refresh()
        #expect(await seen(server, count: 2) == ["1:true", "1:true"])
    }

    @Test func rewardsFinishedBeforeTheUpdateAreReported() async throws {
        let server = VisitorServer(clock: clock); await server.set(completed: [visit(1, completedAgo: 30 * 86_400)])
        var saved = PhoneRandomEventDocument(); saved.presentations["1"] = .init(stage: "finished")
        let phone = try await Device(server, saved: saved); defer { phone.close() }
        await phone.refresh()
        #expect(await seen(server, count: 1) == ["1:true"])
    }

    @Test func aFarewellIsSaidOnOneDevice() async throws {
        let server = VisitorServer(clock: clock); await server.set(departed: [visit(1, leftAgo: 100)])
        let phone = try await Device(server); defer { phone.close() }
        await phone.refresh()
        #expect(phone.store.isDepartureFarewell)
        #expect(await phone.store.setPresentationStage("finished"))
        #expect(await seen(server, count: 1) == ["1:false"])
        await server.set(departed: [visit(1, leftAgo: 100, seen: true)])
        let tablet = try await Device(server); defer { tablet.close() }
        await tablet.refresh()
        #expect(tablet.store.currentEvent == nil)
    }

    /// On the board, or with his own page open: either way the page turns to
    /// his farewell at once, and the server hears of it without another read.
    @Test func aVisitThatRunsOutHereIsReportedAtOnce() async throws {
        for pageOpen in [false, true] {
            let server = VisitorServer(clock: clock); await server.set(active: visit(1, leftAgo: -1))
            let phone = try await Device(server); defer { phone.close() }
            await phone.refresh()
            #expect(phone.store.currentEvent?.id == 1)
            if pageOpen { #expect(await phone.store.setReturnDestination(nil)) }
            await until { phone.store.presentationStage == "farewell" }
            #expect(phone.store.isDepartureFarewell)
            #expect(await phone.store.setPresentationStage("finished"))
            #expect(await seen(server, count: 1) == ["1:false"])
            #expect(await server.reads == 1)
        }
    }

    @Test func aFarewellComesOnOnlyFromAnAnswerMomentsOld() async throws {
        let server = VisitorServer(clock: clock); await server.set(active: visit(1, leftAgo: -3_600))
        let phone = try await Device(server); defer { phone.close() }
        await phone.refresh()
        #expect(phone.store.mayComeOn(), "His arrival needs no asking")
        await server.set(active: visit(1, leftAgo: -1))
        await phone.refresh()
        await until { phone.store.isDepartureFarewell }
        await server.pass(2)
        await server.set(departed: [visit(1, leftAgo: -1)])
        // The visits held are from before he left. The server is asked once.
        for reads in 3...4 {
            let last = phone.store.answeredAt
            #expect(!phone.store.mayComeOn())
            await until { phone.store.answeredAt != last }
            #expect(phone.store.mayComeOn())
            #expect(await server.reads == reads)
            // Held back by something else on the screen, he is asked about again.
            phone.wall.advance(by: 60)
        }
    }

    @Test func aFarewellSaidElsewhereIsNotPlayedFromASavedVisit() async throws {
        let server = VisitorServer(clock: clock); await server.set(active: visit(1, leftAgo: -3_600))
        let tablet = try await Device(server); defer { tablet.close() }
        await tablet.refresh()
        // Two hours later he has gone, and this device opens with no connection.
        tablet.wall.advance(by: 7_200)
        await server.goOffline(true)
        await tablet.relaunch()
        await tablet.refresh()
        #expect(tablet.store.isDepartureFarewell, "The board still has it")
        #expect(!tablet.store.mayComeOn())
        await until { await server.reads == 3 }
        #expect(tablet.store.currentEvent?.id == 1)
        await server.pass(7_200)
        await server.set(departed: [visit(1, leftAgo: -3_600, seen: true)])
        await server.goOffline(false)
        await until { await tablet.refresh(); return tablet.store.currentEvent == nil }
        #expect(tablet.store.currentEvent == nil && !tablet.store.mayComeOn())
    }

    @Test func aFarewellOnTheScreenIsLeftToFinish() async throws {
        for finished in [true, false] {
            let server = VisitorServer(clock: clock); await server.set(departed: [visit(1, leftAgo: 100)])
            let tablet = try await Device(server); defer { tablet.close() }
            await tablet.refresh()
            #expect(tablet.store.mayComeOn())
            #expect(await tablet.store.setReturnDestination(nil))
            await server.set(departed: [visit(1, leftAgo: 100, seen: true)])
            await tablet.refresh()
            #expect(tablet.store.isDepartureFarewell && tablet.store.presentationStage == "farewell")
            // Finished here, or closed part-way by something else: he does not return.
            if finished { #expect(await tablet.store.setPresentationStage("finished")) }
            #expect(!tablet.store.mayComeOn())
            #expect(tablet.store.currentEvent == nil)
        }
    }

    @Test func aPageLeftOpenUntilHeHasGoneWaitsToBeToldWhichFarewellItIs() async throws {
        // Side by side, because each has to wait until he has gone.
        async let elsewhere: Void = leaveAPageOpen(saidElsewhere: true)
        async let nowhere: Void = leaveAPageOpen(saidElsewhere: false)
        _ = try await (elsewhere, nowhere)
    }

    private func leaveAPageOpen(saidElsewhere: Bool) async throws {
        let server = VisitorServer(clock: clock); await server.set(active: visit(1, leftAgo: -3_600))
        let tablet = try await Device(server); defer { tablet.close() }
        await tablet.refresh()
        #expect(await tablet.store.setReturnDestination(nil))
        await server.set(active: visit(1, leftAgo: -2))
        await tablet.refresh()
        tablet.store.setActive(false)
        try await Task.sleep(for: .milliseconds(2_300))
        tablet.store.setActive(true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(tablet.store.currentEvent?.id == 1 && !tablet.store.isDepartureFarewell)
        #expect(tablet.store.presentationStage == "arrival")
        await server.pass(3)
        await server.set(departed: [visit(1, leftAgo: -2, seen: saidElsewhere)])
        await tablet.refresh()
        #expect((tablet.store.currentEvent == nil) == saidElsewhere)
        #expect(tablet.store.isDepartureFarewell == !saidElsewhere)
    }

    @Test func documentsSavedBeforeThisStillLoad() throws {
        let old = Data(#"{"schemaVersion":1,"presentations":{"1":{"stage":"stamp","bestMetres":3}},"proofs":{}}"#.utf8)
        let document = try JSONDecoder().decode(PhoneRandomEventDocument.self, from: old).validated()
        #expect(document.hasRoadwarden == nil && document.presentations["1"]?.skipped == nil)
    }

    @Test func aDeviceThatMeasuresNothingDoesNotSayZero() {
        func label(metres: Int, here: Bool) -> String {
            RandomEventNotice(event: visit(1), bestMetres: metres, checking: false, isDeparture: false, measuredHere: here)
                .challengeProgress.label
        }
        #expect(label(metres: 0, here: false) == RandomEventPresentationCopy.progressUnknown)
        #expect(label(metres: 0, here: true) != RandomEventPresentationCopy.progressUnknown)
        #expect(label(metres: 4_600, here: false) == label(metres: 4_600, here: true))
    }
}
