import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// The server behind a whole hub: it answers the two actions and counts what is read.
@MainActor
private final class HubServer {
    var status = 200
    var isOffline = false
    private(set) var sent: [String] = []
    private(set) var reads: [String: Int] = [:]
    private(set) var openIDs: Set<String> = []

    func act(_ request: URLRequest) throws -> (Data, URLResponse) {
        if isOffline { throw URLError(.notConnectedToInternet) }
        let path = request.url!.pathComponents.dropFirst()
        sent.append("\(request.httpMethod!) \(path.joined(separator: "/")) \(request.value(forHTTPHeaderField: "Authorization") ?? "")")
        let reply = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        guard status == 200 else { return (Data(#"{"error":"refused"}"#.utf8), reply) }
        if let place = path.firstIndex(of: "drops") {
            let dropID = path[place + 1]
            let isRepeat = !openIDs.insert(dropID).inserted
            return (try APIJSONCoding.encode(OpenDropsResponse(workoutID: dropID, items: [.init(itemID: "leather_hood", quantity: 1)],
                                                               opened: true, duplicate: isRepeat)), reply)
        }
        return (try APIJSONCoding.encode(ActivityAnswerReceiptPayload(recordID: "health-a", answer: .same,
                                                                      activityIDs: ["activity-health-a"], duplicate: false)), reply)
    }

    func read<Value>(_ what: String, _ value: Value) throws -> Value {
        reads[what, default: 0] += 1
        if isOffline { throw SkillsAPIError.transport }
        return value
    }

    var drops: SessionDropsPayload {
        .init(bundles: ["w1", "activity-hevy-w1-0"].map {
            .init(workoutID: $0, parentWorkoutID: $0 == "w1" ? nil : "w1", occurredAt: Date(timeIntervalSince1970: 100),
                  state: openIDs.contains($0) ? .opened : .unopened, items: [.init(itemID: "leather_hood", quantity: 1)])
        }, fragmentSets: [])
    }
}

/// Opening a box and answering a question through the whole hub: which request goes out, and which
/// reads follow it.
@MainActor
@Suite("What the hub does for a box and a question", .serialized)
final class WatchHubAnswersTests {
    private let server = HubServer()
    private let suite = "watch-hub-answers-\(UUID().uuidString)"
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let settings: ConnectionSettings
    private let hub: WatchWorkoutHub
    private var generation: Int64 = 0

    init() throws {
        let server = server, root = root
        let settings = ConnectionSettings(defaults: UserDefaults(suiteName: suite)!, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        self.settings = settings
        let coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .denied),
            application: WatchRemoteApplicationFake(), haptics: WatchHapticFake(),
            installation: .init(platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test", receiptStorage: .memory())
        let page = try APIJSONCoding.decode(WorkoutOutcomeListPayload.self,
            from: Data(#"{"schemaVersion":1,"items":[],"outcomes":[],"unseenCount":0,"hasMore":false}"#.utf8))
        let skills = SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: 1, earnedXP: 0,
                  grantedXP: 0, totalXP: 0, xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: 0), progress: 0)
        }, totalLevel: 15)
        hub = WatchWorkoutHub(settings: settings, notifications: coordinator,
            skills: .init(settings: settings, cache: .skills(rootURL: root),
                          request: { _, _ in try await server.read("skills", skills) }),
            history: .init(settings: settings, cache: .history(rootURL: root),
                           request: { _, _ in try await server.read("history", .init(workouts: [])) }),
            results: .init(settings: settings, rootURL: root, request: { _, _ in try await server.read("results", page) }),
            equipment: .init(settings: settings, rootURL: root, request: { _, _ in try await server.read("equipment", .empty) }),
            bag: .init(settings: settings, rootURL: root,
                       request: { _, _ in try await server.read("bag", .init(stacks: [], worn: [], coins: 0)) }),
            actions: WatchActions(settings: settings, transport: { try await server.act($0) }),
            drops: { _, _ in try await server.read("boxes", server.drops) },
            sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        connect("a")
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    /// The connection and the key, as the iPhone sends them.
    private func connect(_ account: String, alerts: String = "alerts") {
        generation += 1
        let message = ConnectionSettings.watchApplicationContext(serverURL: "https://\(account).invalid/api",
            readKey: "\(account)-read", notificationWriteKey: alerts, connectivityGeneration: generation,
            recoveryEnergySnapshot: .initial(now: Date(timeIntervalSince1970: 0)))
        #expect(WatchConnectionTransfer.parse(message).map { settings.applyTransferredContext($0) } == true)
        settings.takeWatchGrant(.init(scope: ReadRequestIdentity.current(settings).scope, revision: 100 + generation,
                                      watchKey: "irw1_fixture-watch-key", changes: .on, readsOutings: nil))
    }

    private func open(_ dropID: String) async {
        await hub.boxes.open(hub.box(dropID), isOnScreen: { true }, play: { _ in })?.value
    }

    @Test("A box goes out by its own id with the Watch's key; then the bag, the results and the boxes are read")
    func box() async throws {
        await hub.boxes.refresh()
        #expect(hub.boxes.next(on: "w1") == "w1")
        await open("w1")
        #expect(server.sent == ["POST api/drops/w1/open irw1_fixture-watch-key"])
        #expect(server.reads == ["boxes": 2, "bag": 1, "results": 1])
        #expect(!hub.isRefreshing, "None of it goes through the hub's own pass.")
        // Kept inside the same entry, with an id of its own.
        #expect(hub.boxes.next(on: "w1") == "activity-hevy-w1-0")
        await open("activity-hevy-w1-0")
        #expect(server.sent.last == "POST api/drops/activity-hevy-w1-0/open irw1_fixture-watch-key")
        #expect(hub.boxes.next(on: "w1") == nil)
    }

    @Test("No signal leaves the box shut with its reason, and the list unknown")
    func boxOffline() async throws {
        await hub.boxes.refresh()
        server.isOffline = true
        await open("w1")
        #expect(hub.boxes.current(hub.box("w1")).state == .failed("No signal. Try again when this Watch is online."))
        #expect(!hub.boxes.isKnownShut("w1"))
        #expect(hub.boxes.next(on: "w1") == "w1", "The chest may stay: opening twice is safe.")
        server.isOffline = false
        await open("w1")
        #expect(hub.boxes.current(hub.box("w1")).isShut == false)
    }

    @Test("A clue casket keeps its name in History while the Watch has the result that brought it")
    func clueCasketInHistory() throws {
        #expect(hub.box("evening-row").casket == .loot)
        hub.results.recordCanonical(.outcome(try watchBoxOutcome(clue: true)), scope: ReadRequestIdentity.current(settings).scope)
        #expect(hub.box("evening-row").casket == .clue)
        #expect(hub.box("w1").casket == .loot)
    }

    @Test("A new connection for another account shows none of the boxes; the same one saved again loses nothing")
    func boxesOfAnotherAccount() async throws {
        await hub.boxes.refresh()
        connect("a", alerts: "other-alerts")
        #expect(hub.boxes.next(on: "w1") == "w1")
        connect("b")
        #expect(hub.boxes.next(on: "w1") == nil)
    }

    @Test("Taken, settled elsewhere and gone all read the entry, history, skills and results again", arguments: [200, 409, 404])
    func question(status: Int) async throws {
        server.status = status
        var told: [String] = [], entryReads = 0
        hub.questions.answered = { told.append($0) }
        await hub.questions.answer("health-a", .same, reloadEntry: { entryReads += 1 })?.value
        #expect(server.sent == ["POST api/activities/questions/health-a/answer irw1_fixture-watch-key"])
        #expect(server.reads == ["history": 1, "skills": 1, "results": 1])
        #expect(entryReads == 1)
        #expect(hub.questions.messages.isEmpty)
        #expect(told == (status == 200 ? ["health-a"] : []))
        #expect(hub.outingsTaken == 1, "An entry left and opened again meanwhile still shows the question.")
    }

    @Test("A new connection for another account shows nothing of the answers given here before")
    func questionsOfAnotherAccount() async throws {
        server.isOffline = true
        await hub.questions.answer("health-a", .same, reloadEntry: {})?.value
        #expect(hub.outingsTaken == 0)
        connect("a", alerts: "other-alerts")
        #expect(hub.questions.messages.count == 1)
        connect("b")
        #expect(hub.questions.messages.isEmpty)
    }
}
