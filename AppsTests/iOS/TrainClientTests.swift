import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// The Train routes as the phone reads them, and what the tab is decided by.
@Suite("Train client and store")
@MainActor
struct TrainClientTests {
    private final class Sent: @unchecked Sendable {
        private let lock = NSLock()
        private var requests: [URLRequest] = []
        func add(_ request: URLRequest) { lock.withLock { requests.append(request) } }
        var last: URLRequest? { lock.withLock { requests.last } }
        var count: Int { lock.withLock { requests.count } }
        func query(_ name: String) -> [String?] {
            last?.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
                .queryItems?.filter { $0.name == name }.map(\.value) ?? []
        }
    }

    private func client(_ status: Int, _ body: Data = Data(), sent: Sent = Sent()) -> SkillsAPIClient {
        SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write",
                        transport: { request in
            sent.add(request)
            return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        })
    }

    // MARK: - Save

    private static func failure(_ code: String) -> Data {
        Data(#"{"error":{"code":"\#(code)","message":"No."}}"#.utf8)
    }

    @Test("Each refusal of a saved workout has its own name", arguments: [
        (400, LoggedWorkoutRefusal.invalid(reason: nil)), (403, .notOpenToThisPlayer), (409, .conflict), (413, .tooLarge),
    ])
    func refusals(status: Int, refusal: LoggedWorkoutRefusal) async {
        await #expect(throws: refusal) {
            _ = try await client(status, Self.failure("logged_workout_conflict")).saveLoggedWorkout(body: Data("{}".utf8))
        }
    }

    @Test("A workout that is not valid comes back with the field that is wrong")
    func invalidField() async {
        let body = Data(#"{"error":{"code":"logged_workout_invalid","message":"No.","reason":"endedAt"}}"#.utf8)
        await #expect(throws: LoggedWorkoutRefusal.invalid(reason: "endedAt")) {
            _ = try await client(400, body).saveLoggedWorkout(body: Data("{}".utf8))
        }
    }

    @Test("A refused key and a server that is off are the errors every route has", arguments: [
        (401, SkillsAPIError.unauthorised), (503, .server(status: 503)),
    ])
    func usualErrors(status: Int, error: SkillsAPIError) async {
        await #expect(throws: error) { _ = try await client(status).saveLoggedWorkout(body: Data()) }
    }

    @Test("A workout already in the Log comes back with its name and start")
    func alreadyInLog() async {
        let there = AlreadyInLogPayload(error: .init(code: "already_in_log", message: "There."), workoutID: "w1",
                                        title: "Push A", startedAt: Date(timeIntervalSince1970: 1_798_394_400))
        await #expect(throws: LoggedWorkoutRefusal.alreadyInLog(there)) {
            _ = try await client(409, try APIJSONCoding.encode(there)).saveLoggedWorkout(body: Data())
        }
    }

    @Test("The bytes sent are the bytes kept")
    func bytes() async throws {
        let sent = Sent(), body = Data(#"{ "id" : "kept as written" }"#.utf8)
        let receipt = LoggedWorkoutReceipt(schemaVersion: 1, workoutID: "ironroad-1", state: .scored, duplicate: false, resultID: "r1")
        let answer = try await client(200, try APIJSONCoding.encode(receipt), sent: sent).saveLoggedWorkout(body: body)
        #expect(answer == receipt)
        #expect(sent.last?.httpBody == body)
        #expect(sent.last?.httpMethod == "POST")
        #expect(sent.last?.url?.path == "/train/workouts")
    }

    // MARK: - Reads

    @Test("Figures are asked for by the instant, to the millisecond, with one list of names")
    func figures() async throws {
        let sent = Sent(), start = Date(timeIntervalSince1970: 1_798_394_400)
        let answer = TrainFixture.start.figures
        _ = try await client(200, try APIJSONCoding.encode(answer), sent: sent).trainFigures(
            ids: ["A", "B"], startedAt: start, at: start.addingTimeInterval(1_927.25), energy: nil)
        #expect(sent.query("ids") == ["A,B"])
        #expect(sent.query("startedAt") == ["2026-12-27T18:00:00.000Z"])
        #expect(sent.query("at") == ["2026-12-27T18:32:07.250Z"])
        #expect(sent.query("energy") == [])
    }

    @Test("A routine that has been deleted says so")
    func routineGone() async {
        await #expect(throws: XPForecastRoutineIsGone.self) {
            _ = try await client(404, Self.failure("routine_not_found")).trainStart(routineID: "r", energy: nil)
        }
    }

    // MARK: - The store

    @MainActor private final class Account {
        var scope = "one", client: SkillsAPIClient?
        let defaults = UserDefaults(suiteName: "train-\(UUID().uuidString)")!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lift-\(UUID().uuidString)", isDirectory: true)
    }

    private func store(_ account: Account, isReady: Bool = true, canLog: Bool = true) -> LiveWorkoutStore {
        LiveWorkoutStore(.init(client: { account.client }, scope: { account.scope }, energy: { nil },
                               now: { Date(timeIntervalSince1970: 1_798_394_400) }, isReady: isReady, canLog: canLog,
                               defaults: account.defaults,
                               // The first look is given the app's own folder, to show that it leaves it alone.
                               files: canLog ? LiveWorkoutFiles(directory: account.folder) : LiveWorkoutFiles()))
    }

    private func home(_ parts: Set<TrainPart>) throws -> Data {
        try APIJSONCoding.encode(TrainHomePayload(schemaVersion: 1, parts: .init(parts), suggested: nil, routines: [],
                                                  problem: nil, fetchedAt: nil))
    }

    @Test("Any one part switched on shows the tab", arguments: TrainPart.allCases)
    func onePart(part: TrainPart) async throws {
        let account = Account(), store = store(account)
        #expect(!store.showsTrain)
        account.client = client(200, try home([part]))
        await store.refreshHome()
        #expect(store.showsTrain)
    }

    @Test("The tab goes when every part is off, and not because a read failed")
    func tabStays() async throws {
        let account = Account(), store = store(account)
        account.client = client(200, try home([.lift]))
        await store.refreshHome()
        account.client = client(500)
        await store.refreshHome()
        #expect(store.showsTrain)
        #expect(store.homeProblem == .server)
        #expect(store.home != nil)
        // Closed and opened with no signal.
        #expect(self.store(account).showsTrain)
        account.client = client(200, try home([]))
        await store.refreshHome()
        #expect(!store.showsTrain)
        #expect(store.homeProblem == nil)
    }

    @Test("Another account sees nothing of the first, which has its tab again on coming back")
    func accounts() async throws {
        let account = Account(), store = store(account)
        account.client = client(200, try home([.lift]))
        await store.refreshHome()
        account.scope = "two"
        store.accountChanged()
        #expect(!store.showsTrain)
        #expect(store.home == nil)
        account.scope = "one"
        store.accountChanged()
        #expect(store.showsTrain)
    }

    @Test("An answer for the last account is dropped")
    func lateAnswer() async throws {
        let account = Account(), store = store(account), answer = try home([.lift])
        account.client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", transport: { request in
            await MainActor.run {
                account.scope = "two"
                store.accountChanged()
            }
            return (answer, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        await store.refreshHome()
        #expect(store.home == nil)
        #expect(!store.showsTrain)
    }

    @Test("A build that is not ready asks nothing and shows nothing")
    func notReady() async throws {
        let account = Account(), sent = Sent()
        account.client = client(200, try home([.lift]), sent: sent)
        let store = store(account, isReady: false)
        await store.refreshHome()
        #expect(sent.count == 0)
        #expect(!store.showsTrain)
    }

    @Test("What went wrong is told apart")
    func problems() async {
        let account = Account(), store = store(account)
        await store.refreshHome()
        #expect(store.homeProblem == .notConnected)
        account.client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read",
                                         transport: { _ in throw URLError(.notConnectedToInternet) })
        await store.refreshHome()
        #expect(store.homeProblem == .noSignal)
    }

    @Test("START starts one workout, and never replaces it")
    func starts() async throws {
        let account = Account(), store = store(account)
        account.client = client(200, try APIJSONCoding.encode(TrainFixture.start))
        try await store.start(routineID: "push-a")
        let going = try #require(store.workout)
        #expect(going.title == TrainFixture.start.title)
        try await store.start(routineID: "push-a")
        #expect(store.workout == going)
    }

    // MARK: - The first look

    /// Every file the app has kept inside a folder named Train, wherever that is, and when it was last
    /// written: a simulator the screen tests have run on has some of theirs already.
    private static func keptFiles() -> [String: Date?] {
        let home = URL(fileURLWithPath: NSHomeDirectory()), key = URLResourceKey.contentModificationDateKey
        let files = (FileManager.default.enumerator(at: home, includingPropertiesForKeys: [key])?.allObjects as? [URL] ?? [])
            .filter { $0.pathComponents.contains("Train") }
        return Dictionary(files.map { ($0.path, try? $0.resourceValues(forKeys: [key]).contentModificationDate) }) { first, _ in first }
    }

    @Test("Until a set can be logged a workout is looked at and left, and nothing is sent or kept")
    func firstLook() async throws {
        let account = Account(), store = store(account, canLog: false), sent = Sent(), before = Self.keptFiles()
        let home = try home([.lift]), start = try APIJSONCoding.encode(TrainFixture.start)
        account.client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write",
                                         transport: { request in
            sent.add(request)
            if request.httpMethod != "GET" { Issue.record("The look sent \(request.httpMethod ?? "") \(request.url?.path ?? "")") }
            return (request.url!.path == "/train" ? home : start,
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        await store.refreshHome()
        await store.read(routineID: "push-a")
        try await store.start(routineID: "push-a")
        #expect(store.workout?.title == TrainFixture.start.title)
        // The app is closed in the middle of it: the look has simply ended.
        #expect(self.store(account, canLog: false).workout == nil)
        store.leave()
        #expect(store.workout == nil && store.home != nil && store.showsTrain)
        // It can be opened again, and another player finds none of it.
        try await store.start(routineID: "push-a")
        #expect(store.workout != nil)
        account.scope = "two"
        store.accountChanged()
        #expect(store.workout == nil)
        #expect(sent.count == 4)
        #expect(Self.keptFiles() == before)
    }

    @Test("Routines never read from Hevy are read as TRAIN is, once, without the player asking")
    func neverRead() async throws {
        let account = Account(), store = store(account, canLog: false), sent = Sent()
        let never = TrainHomePayload(schemaVersion: 1, parts: .init([.lift]), problem: "library_unavailable")
        let empty = try APIJSONCoding.encode(never), read = try home([.lift])
        account.client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write",
                                         transport: { request in
            sent.add(request)
            // Hevy is asked by the second request, and answered from then on.
            return (sent.count > 2 ? read : empty,
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        await store.refreshHome()
        #expect(store.home != nil && store.home?.problem == nil && sent.count == 3)
        // Hevy that cannot be read is not asked again each time the page is.
        let other = Account(), stuck = self.store(other, canLog: false), asked = Sent()
        other.client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write",
                                       transport: { request in
            asked.add(request)
            return (empty, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        await stuck.refreshHome()
        await stuck.refreshHome()
        #expect(asked.count == 4)
    }

    @Test("START on another routine opens that one, not the one looked at before")
    func anotherLook() async throws {
        let account = Account(), store = store(account, canLog: false), start = TrainFixture.start
        account.client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: nil,
                                         transport: { request in
            let id = request.url!.lastPathComponent
            let asked = TrainStartPayload(schemaVersion: 1, routineID: id, title: id, exercises: start.exercises,
                                          figures: start.figures, lastXP: nil)
            return (try APIJSONCoding.encode(asked),
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        try await store.start(routineID: "push-a")
        let first = store.workout
        // The same one again goes back to it, its clock still running.
        try await store.start(routineID: "push-a")
        #expect(store.workout == first && first != nil)
        try await store.start(routineID: "legs-a")
        #expect(store.workout?.routineID == "legs-a" && store.workout?.title == "legs-a")
    }

    @Test("Leave never throws away a workout whose sets can be logged")
    func leaveKeepsALoggedWorkout() async throws {
        let account = Account(), store = store(account)
        account.client = client(200, try APIJSONCoding.encode(TrainFixture.start))
        try await store.start(routineID: "push-a")
        store.leave()
        #expect(store.workout != nil)
    }

    @Test("START answered after the account has changed starts nothing, and says so to the page")
    func startForTheLastAccount() async throws {
        let account = Account(), store = store(account), answer = try APIJSONCoding.encode(TrainFixture.start)
        account.client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", transport: { request in
            await MainActor.run {
                account.scope = "two"
                store.accountChanged()
            }
            return (answer, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        // The page opens the workout unless this throws, and there is none to open.
        await #expect(throws: (any Error).self) { try await store.start(routineID: "push-a") }
        #expect(store.workout == nil && store.opened == nil)
    }
}
