import Combine
import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// Counts what the hub reads. Its results are what a test puts there.
@MainActor
private final class HubReads {
    private(set) var counts: [String: Int] = [:]
    /// The unread ones, as far as the server's page goes.
    var results: [WorkoutOutcomePayload] = []
    /// Every result, by the ID of its workout, for whoever asks for one alone.
    var alone: [String: WorkoutOutcomePayload] = [:]
    var failsAlone = false
    /// Runs while a result asked for alone is on its way.
    var duringAlone: (() -> Void)?

    func result(of workoutID: String) throws -> ProgressionInboxItem? {
        let item = note("result", alone[workoutID].map(ProgressionInboxItem.outcome))
        duringAlone?()
        if failsAlone { throw SkillsAPIError.transport }
        return item
    }

    func note<Value>(_ what: String, _ value: Value) -> Value {
        counts[what, default: 0] += 1
        return value
    }

    func page() throws -> WorkoutOutcomeListPayload {
        struct Page: Encodable {
            let schemaVersion = 1, items: [ProgressionInboxItem], outcomes: [WorkoutOutcomePayload], unseenCount: Int, hasMore = false
        }
        return try note("results", APIJSONCoding.decode(WorkoutOutcomeListPayload.self, from: APIJSONCoding.encode(
            Page(items: results.map(ProgressionInboxItem.outcome), outcomes: results, unseenCount: results.count))))
    }

    func forget() { counts = [:] }
}

/// A whole hub over a stand-in Health and server, with the iPhone's own grant.
@MainActor
private final class HubBench {
    let watch = ActionFixture()
    let health = StandInHealth()
    let server = StandInServer()
    let reads = HubReads()
    let api = WatchOutcomeAPIFake()
    let haptics = WatchHapticFake()
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("hub-outings-\(UUID().uuidString)", isDirectory: true)
    let coordinator: WatchNotificationCoordinator
    let hub: WatchWorkoutHub

    init() {
        let settings = watch.settings, reads = reads, api = api, root = root
        coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .denied),
            application: WatchRemoteApplicationFake(), haptics: haptics,
            installation: .init(platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test", receiptStorage: .memory())
        coordinator.configure(settings: settings, clientFactory: { _, _, _ in api }, retryImmediately: false)
        let skills = SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: 1, earnedXP: 0,
                  grantedXP: 0, totalXP: 0, xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: 0), progress: 0)
        }, totalLevel: 15)
        hub = WatchWorkoutHub(settings: settings, notifications: coordinator,
            skills: .init(settings: settings, cache: .skills(rootURL: root),
                          request: { _, _ in await reads.note("skills", skills) }),
            history: .init(settings: settings, cache: .history(rootURL: root),
                           request: { _, _ in await reads.note("history", .init(workouts: [])) }),
            source: .init(settings: settings, cache: .syncStatus(rootURL: root),
                          validate: ReadPayloadValidation.syncStatus, request: { _, _ in .init(configured: false) }),
            results: .init(settings: settings, rootURL: root, request: { _, _ in try await reads.page() },
                           requestOne: { _, _, workoutID in try await reads.result(of: workoutID) }),
            equipment: .init(settings: settings, rootURL: root, request: { _, _ in await reads.note("equipment", .empty) }),
            bag: .init(settings: settings, rootURL: root,
                       request: { _, _ in await reads.note("bag", .init(stacks: [], worn: [], coins: 0)) }),
            character: .init(settings: settings, cache: .init(kind: "character", rootURL: root, validate: WatchResourceValidation.character),
                             validate: WatchResourceValidation.character, request: { _, _ in throw SkillsAPIError.transport }),
            journey: .init(settings: settings, cache: .init(kind: "journey", rootURL: root, validate: WatchResourceValidation.journey),
                           validate: WatchResourceValidation.journey, request: { _, _ in throw SkillsAPIError.transport }),
            quests: .init(settings: settings, cache: .init(kind: "quests", rootURL: root, validate: WatchResourceValidation.quests),
                          validate: WatchResourceValidation.quests, request: { _, _ in throw SkillsAPIError.transport }),
            outings: .init(reader: health, sender: server, permission: { .current(settings) }, rootURL: root,
                           calendar: { OutingBench.london }, now: { OutingBench.noon }),
            sleep: { _ in try await Task.sleep(for: .seconds(600)) })
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    /// Open and asked once, so that this Watch listens to Health.
    func startLooking() async throws {
        hub.setActive(true)
        try await until { self.hub.outings.panel == .ask && !self.hub.isRefreshing }
        await hub.outings.lookInHealth()
        try await until { self.health.isListening }
        await quiet()
    }

    /// One outing found, and still here because `reason` held it up.
    func keep(_ reason: WatchOutingWait = .noSignal) async throws -> RecordedCardioWorkout {
        try await startLooking()
        server.answers = [{ _ in .wait(reason) }]
        let outing = OutingBench.outing()
        health.hand([outing], anchor: "kept")
        try await until { self.hub.outings.rows.map(\.reason) == [reason] }
        await quiet()
        return outing
    }

    func until(_ condition: () -> Bool, _ location: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<2_000 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        Issue.record("It never happened.", sourceLocation: location)
    }

    /// Lets anything already begun finish.
    func quiet() async {
        try? await Task.sleep(for: .milliseconds(50))
        for _ in 0..<50 { await Task.yield() }
    }

    /// The result the server makes of an outing.
    static func result(of outing: RecordedCardioWorkout, seenAt: Date? = nil) throws -> WorkoutOutcomePayload {
        let other = try watchLevelOutcome()
        return try WorkoutOutcomePayload(id: watchEventID(77), source: .healthKit, sourceWorkoutID: outing.id,
            workoutID: "activity-" + outing.id, workoutTitle: "Run", occurredAt: other.occurredAt, finalizedAt: other.finalizedAt,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: other.totalXP, totalLevelBefore: other.totalLevelBefore, totalLevelAfter: other.totalLevelAfter,
            skillAwards: other.skillAwards, reward: nil, presentation: other.presentation, seenAt: seenAt).validated()
    }
}

@MainActor
@Suite("The outings joined to the app", .serialized)
struct WatchHubOutingsTests {
    // MARK: - Whose outings, and whether they may go

    @Test("Not known just now, no grant and switched off are three different things")
    func permission() {
        let watch = ActionFixture(connected: false, holdsKey: false)
        #expect(WatchOutingPermission.current(watch.settings) == nil, "Never connected.")
        watch.connect("a")
        let scope = ReadRequestIdentity.current(watch.settings).scope
        #expect(WatchOutingPermission.current(watch.settings) == .init(scope: scope, readsOutings: nil, changesOff: false))
        func current(revision: Int64, changes: WatchGrant.Changes, reads: Bool?) -> WatchOutingPermission? {
            watch.settings.takeWatchGrant(.init(scope: scope, revision: revision, watchKey: nil, changes: changes, readsOutings: reads))
            return .current(watch.settings)
        }
        #expect(current(revision: 1, changes: .on, reads: true) == .init(scope: scope, readsOutings: true, changesOff: false))
        #expect(current(revision: 2, changes: .on, reads: false) == .init(scope: scope, readsOutings: false, changesOff: false))
        #expect(current(revision: 3, changes: .off, reads: true) == .init(scope: scope, readsOutings: true, changesOff: true))
        // The iPhone can get no key. That is not the player's "off".
        #expect(current(revision: 4, changes: .unavailable, reads: true)
            == .init(scope: scope, readsOutings: true, changesOff: false, isPossible: false))
        #expect(WatchOutingPermission.current(watch.settings)?.isOff == false, "What is kept stays.")
        // Another account knows nothing of this one's grant.
        watch.connect("b")
        #expect(WatchOutingPermission.current(watch.settings)?.readsOutings == nil)
        #expect(WatchOutingPermission.current(watch.settings)?.scope == ReadRequestIdentity.current(watch.settings).scope)
        // Not unlocked since it restarted: nothing is known, not even that there is no grant.
        watch.restart(locked: true)
        #expect(WatchOutingPermission.current(watch.settings) == nil)
    }

    // MARK: - When it looks

    @Test("Health is read while the app is open, and not after", .timeLimit(.minutes(1)))
    func followsTheApp() async throws {
        let bench = HubBench()
        try await bench.startLooking()
        bench.hub.setActive(false)
        try await bench.until { !bench.health.isListening }
        bench.hub.setActive(true)
        try await bench.until { bench.health.isListening }
        bench.hub.setActive(false)
    }

    @Test("What is kept goes again after each of the hub's rounds, and no page waits for it", .timeLimit(.minutes(1)))
    func afterEachRound() async throws {
        let bench = HubBench()
        _ = try await bench.keep()
        bench.server.answers = [{ _ in .wait(.noSignal) }]
        // The outing leaves and is not answered, and the round is over all the same.
        bench.server.holdsAnswers = true
        var isOver = false
        Task {
            await bench.hub.refresh()
            isOver = true
        }
        try await bench.until { bench.server.bodies.count == 2 }
        try await bench.until { isOver }
        #expect(!bench.hub.isRefreshing)
        bench.server.holdsAnswers = false
        await bench.quiet()
        #expect(bench.hub.outings.rows.count == 1)
        await bench.hub.refresh()
        try await bench.until { bench.hub.outings.rows.isEmpty }
        bench.hub.setActive(false)
    }

    @Test("A new key sends at once what waited for it, and nothing else in the settings does", .timeLimit(.minutes(1)))
    func afterANewGrant() async throws {
        let bench = HubBench()
        _ = try await bench.keep(.needsKey)
        #expect(bench.server.bodies.count == 1)
        bench.watch.settings.objectWillChange.send()
        await bench.quiet()
        #expect(bench.server.bodies.count == 1)
        bench.reads.forget()
        bench.watch.take(revision: 101, key: "irw1_newer")
        try await bench.until { bench.hub.outings.rows.isEmpty }
        #expect(bench.server.bodies.count == 2)
        bench.hub.setActive(false)
    }

    @Test("Switched off on the iPhone, the outings here are forgotten at once", .timeLimit(.minutes(1)))
    func afterASwitch() async throws {
        let bench = HubBench()
        _ = try await bench.keep()
        bench.watch.take(revision: 101, key: nil, changes: .off)
        try await bench.until { bench.hub.outings.panel == .changesOff }
        #expect(bench.hub.outings.rows.isEmpty)
        #expect(!bench.health.isListening)
        #expect(bench.server.bodies.count == 1)
        bench.hub.setActive(false)
    }

    @Test("Another account does not see this one's outings", .timeLimit(.minutes(1)))
    func afterAnotherConnection() async throws {
        let bench = HubBench()
        _ = try await bench.keep()
        bench.watch.connect("b")
        try await bench.until { bench.hub.outings.rows.isEmpty }
        #expect(bench.server.bodies.count == 1)
        bench.hub.setActive(false)
    }

    // MARK: - What follows

    @Test("An outing the server takes has history, skills and results read again, and its result comes to the app",
          .timeLimit(.minutes(1)))
    func news() async throws {
        let bench = HubBench()
        try await bench.startLooking()
        let outing = OutingBench.outing()
        bench.reads.results = [try HubBench.result(of: outing)]
        bench.reads.forget()
        bench.health.hand([outing], anchor: "one")
        try await bench.until { bench.hub.outingResult != nil }
        #expect(bench.hub.outingResult?.workoutOutcome?.workoutID == "activity-" + outing.id)
        #expect(bench.reads.counts == ["history": 1, "skills": 1, "results": 1])
        #expect(bench.hub.outingsTaken == 1)
        // Nothing else is new, so nothing else opens.
        bench.hub.outingResult = nil
        await bench.hub.refresh()
        await bench.quiet()
        #expect(bench.hub.outingResult == nil)
        #expect(bench.hub.outingsTaken == 1)
        bench.hub.setActive(false)
    }

    /// The server lists the oldest first, twenty at a time. Whoever never opens a result has more than that.
    @Test("A result that the page of unread ones leaves out is asked for by itself, and opens all the same",
          .timeLimit(.minutes(1)))
    func resultOnNoPage() async throws {
        let bench = HubBench()
        try await bench.startLooking()
        let outing = OutingBench.outing(), result = try HubBench.result(of: outing)
        bench.reads.results = [try watchLevelOutcome()]
        bench.reads.alone = ["activity-" + outing.id: result]
        bench.reads.forget()
        bench.health.hand([outing], anchor: "one")
        try await bench.until { bench.hub.outingResult != nil }
        #expect(bench.hub.outingResult == .outcome(result))
        #expect(bench.reads.counts == ["history": 1, "skills": 1, "results": 1, "result": 1])
        #expect(bench.hub.results.items.count == 2, "Results has it as well.")
        #expect(bench.hub.outingsTaken == 1)
        bench.hub.setActive(false)
    }

    /// One joined to a workout from Hevy is paid in that entry, and has no result of its own.
    @Test("An outing whose result cannot be had opens nothing, and is asked about once",
          .timeLimit(.minutes(1)), arguments: [false, true])
    func noResult(fails: Bool) async throws {
        let bench = HubBench()
        try await bench.startLooking()
        bench.reads.failsAlone = fails
        bench.health.hand([OutingBench.outing()], anchor: "one")
        try await bench.until { bench.reads.counts["result"] == 1 }
        await bench.quiet()
        #expect(bench.hub.outingResult == nil && bench.hub.outingsTaken == 1)
        await bench.hub.refresh()
        await bench.quiet()
        #expect(bench.reads.counts["result"] == 1)
        bench.hub.setActive(false)
    }

    @Test("Closed, or with another account, while its result is on its way: it opens nothing",
          .timeLimit(.minutes(1)), arguments: [false, true])
    func leftWhileAsking(changesAccount: Bool) async throws {
        let bench = HubBench()
        try await bench.startLooking()
        let outing = OutingBench.outing(), result = try HubBench.result(of: outing)
        bench.reads.alone = ["activity-" + outing.id: result]
        bench.reads.duringAlone = { if changesAccount { bench.watch.connect("b") } else { bench.hub.setActive(false) } }
        bench.health.hand([outing], anchor: "one")
        try await bench.until { bench.reads.counts["result"] == 1 }
        await bench.quiet()
        #expect(bench.hub.outingResult == nil)
        #expect((bench.hub.results.result(for: "activity-" + outing.id) == nil) == changesAccount)
        bench.hub.setActive(false)
    }

    @Test("A visitor settled by an outing brings a reward, so the bag is read as well. The result opens before that",
          .timeLimit(.minutes(1)))
    func visitorSettled() async throws {
        let bench = HubBench()
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        try await bench.startLooking()
        let outing = OutingBench.outing()
        bench.reads.results = [try HubBench.result(of: outing)]
        bench.reads.forget()
        bench.server.holdsVisits = true
        bench.health.hand([outing], anchor: "one")
        try await bench.until { bench.hub.outingResult != nil }
        #expect(bench.reads.counts == ["history": 1, "skills": 1, "results": 1])
        #expect(bench.server.timesAskedForVisits == 1 && bench.server.proofs.isEmpty)
        bench.server.holdsVisits = false
        try await bench.until { bench.reads.counts["bag"] == 1 }
        await bench.quiet()
        #expect(bench.reads.counts == ["history": 1, "skills": 1, "results": 1, "bag": 1])
        #expect(bench.hub.outingsTaken == 1)
        #expect(bench.server.proofs.count == 1)
        bench.hub.setActive(false)
    }

    @Test("An outing taken after the app was closed opens nothing", .timeLimit(.minutes(1)))
    func closedMeanwhile() async throws {
        let bench = HubBench()
        try await bench.startLooking()
        let outing = OutingBench.outing()
        bench.reads.results = [try HubBench.result(of: outing)]
        bench.server.duringSend = { bench.hub.setActive(false) }
        bench.reads.forget()
        bench.health.hand([outing], anchor: "one")
        try await bench.until { bench.server.bodies.count == 1 && bench.hub.outings.rows.isEmpty }
        await bench.quiet()
        #expect(bench.hub.outingResult == nil)
        #expect(bench.reads.counts.isEmpty, "It reads everything when it is next opened.")
    }

    @Test("An answer to \"Same activity?\" given here lets the outing settle the visitor", .timeLimit(.minutes(1)))
    func questionAnswered() async throws {
        let bench = HubBench()
        try await bench.startLooking()
        let outing = OutingBench.outing()
        bench.server.answers = [StandInServer.answer(.pending)]
        bench.health.hand([outing], anchor: "one")
        try await bench.until { bench.server.bodies.count == 1 && bench.hub.outings.rows.isEmpty }
        await bench.quiet()
        #expect(bench.server.proofs.isEmpty)
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        await bench.hub.questions.answered?(ActivityAwards.healthRecordID(workoutUUID: outing.id))
        #expect(bench.server.proofs.count == 1)
        bench.hub.setActive(false)
    }

    // MARK: - Opening the result

    @Test("It opens on the launcher and in History, and never over another page")
    func place() {
        #expect(WatchOutingResultPlace.isFree([]))
        #expect(WatchOutingResultPlace.isFree([.tab(.adventureLog)]))
        for path: [WatchOutcomeDestination] in [[.tab(.settings)], [.workout("w1")], [.tab(.adventureLog), .workout("w1")],
                                                [.tab(.inventory)], [.connection]] {
            #expect(!WatchOutingResultPlace.isFree(path), "\(path)")
        }
    }

    @Test("It opens once, with its tap on the wrist, and its notice does not open it again")
    func opensOnce() async throws {
        let bench = HubBench()
        let outcome = try HubBench.result(of: OutingBench.outing()), item = ProgressionInboxItem.outcome(outcome)
        bench.coordinator.openArrived(item)
        #expect(bench.coordinator.presentedOutcome?.canonical?.item == item)
        #expect(bench.coordinator.acceptedResult?.item == item)
        #expect(bench.haptics.played == [.levelUp])
        bench.coordinator.presentedOutcome = nil
        bench.coordinator.openArrived(item)
        #expect(bench.coordinator.presentedOutcome == nil)
        await bench.coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false)
        #expect(bench.coordinator.presentedOutcome == nil)
        #expect(await bench.api.outcomeRequestCount() == 0)
        #expect(bench.haptics.played == [.levelUp])
    }

    @Test("It takes the place of no other result, and one already seen stays shut")
    func givesWay() async throws {
        let bench = HubBench()
        let outing = OutingBench.outing()
        let item = ProgressionInboxItem.outcome(try HubBench.result(of: outing))
        let other = WatchOutcomePresentation.unavailable(eventID: watchEventID(3), envelope: nil)
        bench.coordinator.presentedOutcome = other
        bench.coordinator.openArrived(item)
        #expect(bench.coordinator.presentedOutcome == other)
        bench.coordinator.presentedOutcome = nil
        bench.coordinator.openArrived(.outcome(try HubBench.result(of: outing, seenAt: Date(timeIntervalSince1970: 200))))
        #expect(bench.coordinator.presentedOutcome == nil)
        // Given way once, it can still open.
        bench.coordinator.openArrived(item)
        #expect(bench.coordinator.presentedOutcome?.canonical?.item == item)
        // Opened, read and closed: the server has been told, whatever this copy says.
        await bench.coordinator.didRenderCanonical(try #require(bench.coordinator.presentedOutcome?.canonical))
        bench.coordinator.presentedOutcome = nil
        bench.coordinator.openArrived(item)
        #expect(bench.coordinator.presentedOutcome == nil)
    }

    @Test("A notice on its way to the same result is the one that opens it", .timeLimit(.minutes(1)))
    func noticeFirst() async throws {
        let outcome = try HubBench.result(of: OutingBench.outing())
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome], holdOutcome: true), haptics = WatchHapticFake()
        let coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .denied),
            application: WatchRemoteApplicationFake(), haptics: haptics,
            installation: .init(platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test", receiptStorage: .memory())
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        let notice = Task { await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false) }
        await api.waitUntilOutcomeHeld()
        coordinator.openArrived(.outcome(outcome))
        #expect(coordinator.presentedOutcome == nil)
        await api.releaseOutcome()
        await notice.value
        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(outcome))
        #expect(haptics.played == [.levelUp])
    }
}
