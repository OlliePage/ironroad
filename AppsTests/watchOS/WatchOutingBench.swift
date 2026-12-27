import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// Health, without Health: it hands over what a test gives it.
@MainActor
final class StandInHealth: WatchOutingReading {
    var hasSomethingToAsk = true
    var refusesToAsk = false
    private(set) var timesAsked = 0
    /// The place each reading began from, in order.
    private(set) var begunFrom: [Data?] = []
    private(set) var isListening = false
    /// Thrown to the next reading as soon as it begins.
    var nextError: WatchOutingReadError?
    private var listener: AsyncThrowingStream<WatchOutingBatch, any Error>.Continuation?

    func shouldAsk() async -> Bool { hasSomethingToAsk }

    func ask() async throws {
        timesAsked += 1
        if refusesToAsk { throw WatchOutingReadError.failed }
    }

    func batches(after anchor: Data?) -> AsyncThrowingStream<WatchOutingBatch, any Error> {
        begunFrom.append(anchor)
        return AsyncThrowingStream { continuation in
            if let error = nextError {
                nextError = nil
                continuation.finish(throwing: error)
                return
            }
            isListening = true
            listener = continuation
            let reading = begunFrom.count
            continuation.onTermination = { _ in
                Task { @MainActor in if self.begunFrom.count == reading { self.isListening = false } }
            }
        }
    }

    func hand(_ workouts: [RecordedCardioWorkout], anchor: String) {
        listener?.yield(.init(workouts: workouts, anchor: Data(anchor.utf8)))
    }
}

/// The server, without one. An answer is used once, in order; after them it
/// takes everything.
@MainActor
final class StandInServer: WatchOutingSending {
    var answers: [(HealthActivitySubmission) -> WatchOutingSendResult] = []
    private(set) var bodies: [Data] = []
    var visit: RandomEventsPayload?
    private(set) var timesAskedForVisits = 0
    var proofAnswers: [WatchVisitResult] = []
    private(set) var proofs: [(eventID: Int64, body: Data)] = []
    /// Runs while an outing is on its way.
    var duringSend: (() -> Void)?
    /// An outing that arrives gets no answer while this is true.
    var holdsAnswers = false
    /// The question who is visiting gets no answer while this is true.
    var holdsVisits = false

    func sendOuting(_ body: Data) async -> WatchOutingSendResult {
        bodies.append(body)
        await Task.yield()
        while holdsAnswers, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
        duringSend?()
        // As a real request does when whoever waits for it is stopped.
        if Task.isCancelled { return .wait(.noSignal) }
        do {
            let submission = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
            return answers.isEmpty ? .taken(Self.receipt(submission)) : answers.removeFirst()(submission)
        } catch {
            Issue.record(error)
            return .rejected
        }
    }

    func visits() async -> RandomEventsPayload? {
        timesAskedForVisits += 1
        while holdsVisits, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
        return visit
    }

    func completeVisit(_ eventID: Int64, body: Data) async -> WatchVisitResult {
        proofs.append((eventID, body))
        return proofAnswers.isEmpty
            ? .settled(.init(eventID: eventID, duplicate: false, rewardWorkoutID: "event-\(eventID)")) : proofAnswers.removeFirst()
    }

    static func receipt(
        _ submission: HealthActivitySubmission, state: ActivityLinkState = .founding, duplicate: Bool = false
    ) -> HealthActivityReceiptPayload {
        .init(submissionID: submission.submissionID, activityID: "activity-" + submission.workoutUUID, linkState: state,
              method: submission.method, explanation: "Paid by distance.",
              baseXP: state == .pending ? [] : [.init(skill: "endurance", displayName: "Endurance", xp: 100)],
              duplicate: duplicate)
    }

    static func answer(_ state: ActivityLinkState = .founding, duplicate: Bool = false)
        -> (HealthActivitySubmission) -> WatchOutingSendResult {
        { .taken(receipt($0, state: state, duplicate: duplicate)) }
    }
}

/// One Watch: its folder, its clock, what the iPhone has told it, and a store
/// that can be restarted. Noon on 6 October 2026 in London, an hour before UTC.
@MainActor
final class OutingBench {
    static let london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    static let noon = Date(timeIntervalSince1970: 1_791_284_400)
    static let startOfDay = london.startOfDay(for: noon)

    let health = StandInHealth()
    let server = StandInServer()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("outings-\(UUID().uuidString)", isDirectory: true)
    var now = OutingBench.noon
    var permission: WatchOutingPermission? = .init(scope: "first", readsOutings: true, changesOff: false)
    private(set) var news: [WatchOutingNews] = []
    private(set) var store: WatchOutingStore!

    init() { restart() }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func restart() {
        store = WatchOutingStore(
            reader: health, sender: server, permission: { [unowned self] in permission }, rootURL: folder,
            calendar: { Self.london }, now: { [unowned self] in now })
        store.onNews = { [unowned self] in news.append($0) }
    }

    /// Active, tapped, and listening to Health.
    func startLooking() async {
        await store.setActive(true)
        await store.lookInHealth()
        #expect(health.isListening)
    }

    /// Hands over a batch and waits until the place after it is saved.
    func hand(_ workouts: RecordedCardioWorkout..., anchor: String = UUID().uuidString) async throws {
        health.hand(workouts, anchor: anchor)
        try await until { try self.saved().progress.anchor == Data(anchor.utf8) }
        await quiet()
    }

    /// Finds `workouts` while there is no signal, so that they stay kept.
    func keepOffline(_ workouts: RecordedCardioWorkout...) async throws {
        server.answers = [{ _ in .wait(.noSignal) }]
        health.hand(workouts, anchor: "kept")
        try await until { self.store.rows.count == workouts.count && self.store.rows.allSatisfy { $0.reason == .noSignal } }
        #expect(server.answers.isEmpty)
    }

    /// The first account's folder, as a full or locked disk would leave it.
    func setFolder(writable: Bool) throws {
        let folder = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        try FileManager.default.setAttributes([.posixPermissions: writable ? 0o700 : 0o500], ofItemAtPath: folder.path)
    }

    /// What is on the disk, read as a new store would.
    func saved(_ scope: String = "first") throws -> WatchOutingAccount { try WatchOutingFiles(root: folder).open(scope) }

    func until(_ condition: () throws -> Bool, _ location: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<2_000 {
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        Issue.record("It never happened.", sourceLocation: location)
    }

    /// Lets anything already begun finish.
    func quiet() async { for _ in 0..<50 { await Task.yield() } }

    /// Eight kilometres in forty minutes, unless a test says otherwise.
    static func outing(
        _ activity: ActivityType = .running, endedAt end: Date = noon.addingTimeInterval(-1_800),
        minutes: Double = 40, metres: Double? = 8_000, watts: Double? = nil, isIndoor: Bool = false
    ) -> RecordedCardioWorkout {
        .init(id: UUID().uuidString.lowercased(), activity: .other, start: end.addingTimeInterval(-minutes * 60), end: end,
              heartRateSamples: [], activeEnergyKilocalories: nil, distanceMetres: metres, activityType: activity,
              activeSeconds: minutes * 60, averageWatts: watts, isIndoor: isIndoor, isFromWatch: true)
    }

    /// The Roadwarden, who asks for five kilometres in one go.
    static func roadwarden(
        id: Int64 = 7, metres: Int = 5_000, arrivedAt: Date = noon.addingTimeInterval(-86_400), departsAt: Date? = nil
    ) -> RandomEventPayload {
        .init(id: id, visitorID: .roadwarden, templateID: .distanceOuting,
              params: .init(skill: .endurance, target: metres), conditionText: "Go five kilometres in one outing.",
              pitch: .atLevel, targetLevel: 20, lampGrade: .lesser, cosmeticAlreadyOwned: false, arrivedAt: arrivedAt,
              departsAt: departsAt, completedAt: nil, reward: [], rewardWorkoutID: nil)
    }
}
