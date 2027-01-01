import Foundation
import IronroadCore
import Testing
import Combine
import SwiftUI
import UIKit
import XCTest
@testable import Ironroad

@MainActor
struct PhoneRandomEventStoreTests {
    @Test func presentationAndProofSurviveIndependentRestart() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = PhoneRandomEventPersistence(rootOverride: root)
        var document = PhoneRandomEventDocument()
        document.presentations["42"] = .init(stage: "opening", bestMetres: 5_340)
        let request = RandomEventCompletionRequest(
            awardID: "derived-11111111-1111-1111-1111-111111111111",
            startedAt: Date(timeIntervalSince1970: 1_800_000_100),
            endedAt: Date(timeIntervalSince1970: 1_800_001_900)
        )
        document.proofs["42"] = try .init(eventID: 42, request: request)
        try await persistence.save(document, scope: "server-a")
        let loaded = try await persistence.load(scope: "server-a")
        #expect(loaded == document)
        #expect(try await persistence.load(scope: "server-b") == PhoneRandomEventDocument())
        let proof = try #require(loaded.proofs["42"])
        let object = try #require(JSONSerialization.jsonObject(with: proof.body) as? [String: Any])
        #expect(Set(object.keys) == ["awardID", "startedAt", "endedAt", "formulaVersion", "satisfied"])
    }
}

@MainActor
final class NoEventHealth: CardioHealthReading {
    var recorded: [RecordedCardioWorkout] = []
    var isHealthDataAvailable = false
    var changeHandler: (() async -> Void)?
    func requestReadAuthorization() async throws {}
    func startObserving() async {}
    func stopObserving() async {}
    func workoutChanges(after anchorData: Data?, since activationAt: Date) async throws -> HealthKitWorkoutChanges {
        .init(addedWorkouts: [], deletedWorkoutIDs: [], anchorData: nil)
    }
    func workouts(ids: Set<String>) async throws -> [RecordedCardioWorkout] { recorded.filter { ids.contains($0.id) } }
    func maximumHeartRate(inYearEnding end: Date) async throws -> Double? { nil }
    func ageInYears(at date: Date) throws -> Double? { nil }
    func restingHeartRate(inDaysEnding end: Date, days: Int) async throws -> Double? { nil }
}

extension PhoneRandomEventStoreTests {
    @Test func canonicalCompletionResumesSavedPresentationWithoutAnotherRewardPost() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://event.example.test"
        settings.readKey = "read"
        let cardio = CardioAwardStore(settings: settings, healthKit: NoEventHealth())
        let event = RandomEventPayload(id: 42, visitorID: .roadwarden, templateID: .distanceOuting,
            params: .init(skill: .endurance, target: 5_000), conditionText: "Cover 5 km in one outing",
            pitch: .atLevel, targetLevel: 20, lampGrade: .lesser, cosmeticAlreadyOwned: false,
            arrivedAt: Date(timeIntervalSince1970: 1_800_000_000), departsAt: nil,
            completedAt: Date(timeIntervalSince1970: 1_800_002_000), reward: [.init(itemID: "lamp_lesser", quantity: 1)], rewardWorkoutID: "derived-proof")
        let fetch: PhoneRandomEventStore.FetchEvents = { _, _ in .init(enabled: false, active: nil, completed: [event]) }
        let first = PhoneRandomEventStore(settings: settings, cardioAwards: cardio,
            persistence: .init(rootOverride: root), fetchEvents: fetch,
            submitCompletion: { _, _, _, _ in Issue.record("Presentation must never submit completion"); throw SkillsAPIError.invalidRequest },
            // A first ever read passes over a reward more than three days old.
            now: { Date(timeIntervalSince1970: 1_800_002_100) })
        await first.refresh()
        #expect(first.currentEvent?.id == 42)
        #expect(first.presentationStage == "stamp")
        await first.setPresentationStage("opening")
        let restarted = PhoneRandomEventStore(settings: settings, cardioAwards: cardio,
            persistence: .init(rootOverride: root), fetchEvents: { _, _ in throw SkillsAPIError.transport })
        await restarted.refresh()
        #expect(restarted.presentationStage == "opening")
        settings.readKey = "other-account"
        #expect(restarted.currentEvent == nil)
        settings.readKey = "read"
        await restarted.setPresentationStage("finished")
        #expect(restarted.currentEvent == nil)
    }
}

private actor EventRefreshBarrier {
    private var keys: [String] = []
    private var blocked: CheckedContinuation<Void, Never>?
    private var started: CheckedContinuation<Void, Never>?
    private var second: CheckedContinuation<Void, Never>?
    func fetch(key: String) async -> RandomEventsPayload {
        keys.append(key)
        if keys.count == 1 {
            started?.resume(); started = nil
            await withCheckedContinuation { blocked = $0 }
        } else { second?.resume(); second = nil }
        return .init(enabled: false, active: nil, completed: [], serverNow: Date())
    }
    func waitForFirst() async {
        if !keys.isEmpty { return }
        await withCheckedContinuation { started = $0 }
    }
    func waitForSecond() async -> [String] {
        if keys.count < 2 { await withCheckedContinuation { second = $0 } }
        return keys
    }
    func release() { blocked?.resume(); blocked = nil }
}

extension PhoneRandomEventStoreTests {
    @Test(.timeLimit(.minutes(1)))
    func cancelledOwnerStillServicesQueuedNewAccountRefresh() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://event.example.test"
        settings.readKey = "account-a"
        let cardio = CardioAwardStore(settings: settings, healthKit: NoEventHealth())
        let barrier = EventRefreshBarrier()
        let store = PhoneRandomEventStore(settings: settings, cardioAwards: cardio,
            persistence: .init(rootOverride: root), fetchEvents: { _, key in await barrier.fetch(key: key) })
        let first = Task { await store.refresh() }
        await barrier.waitForFirst()
        settings.readKey = "account-b"
        first.cancel()
        await store.refresh()
        await barrier.release()
        await first.value
        #expect(await barrier.waitForSecond() == ["account-a", "account-b"])
    }
}

private actor RejectedEventProofServer {
    let event: RandomEventPayload
    let rejectedAwardID: String
    private(set) var postedAwardIDs: [String] = []
    private var completed: RandomEventPayload?
    init(event: RandomEventPayload, rejectedAwardID: String) { self.event = event; self.rejectedAwardID = rejectedAwardID }
    func fetch() -> RandomEventsPayload {
        .init(enabled: true, active: completed == nil ? event : nil,
              completed: completed.map { [$0] } ?? [], serverNow: Date())
    }
    func submit(eventID: Int64, body: Data) throws -> RandomEventCompletionReceipt {
        let request = try APIJSONCoding.decode(RandomEventCompletionRequest.self, from: body)
        postedAwardIDs.append(request.awardID)
        if request.awardID == rejectedAwardID { throw PhoneRandomEventRequestError.httpStatus(400) }
        completed = .init(id: event.id, visitorID: event.visitorID, templateID: event.templateID,
            params: event.params, conditionText: event.conditionText, pitch: event.pitch,
            targetLevel: event.targetLevel, lampGrade: event.lampGrade, cosmeticAlreadyOwned: false,
            arrivedAt: event.arrivedAt, departsAt: nil, completedAt: Date(),
            reward: [.init(itemID: "lamp_lesser", quantity: 1)], rewardWorkoutID: request.awardID)
        return .init(eventID: eventID, duplicate: false, rewardWorkoutID: request.awardID)
    }
}

extension PhoneRandomEventStoreTests {
    @Test func rejectedOldProofCannotBlockAnotherValidOutingAndRetainsExactBytes() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://event.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let now = Date()
        let scope = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
        let health = NoEventHealth()
        health.isHealthDataAvailable = true
        var cardioDocument = CardioAwardLocalDocument(activationAt: now.addingTimeInterval(-10_000))
        cardioDocument.enabled = true
        for id in ["11111111-1111-1111-1111-111111111111", "22222222-2222-2222-2222-222222222222"] {
            let workout = RecordedCardioWorkout(id: id, activity: .walking, start: now.addingTimeInterval(-3_000),
                end: now.addingTimeInterval(-60), heartRateSamples: [], activeEnergyKilocalories: nil, distanceMetres: 5_400)
            health.recorded.append(workout)
            cardioDocument.workoutsByID[id] = .init(state: .recorded, activity: .walking,
                start: workout.start, end: workout.end, awardID: CardioWorkoutScoring.awardID(for: workout),
                skill: .endurance, xp: 10, note: nil, updatedAt: now, randomEventAwardAccepted: true)
        }
        let cardioPersistence = CardioAwardPersistence(rootOverride: root)
        try await cardioPersistence.save(cardioDocument, scope: scope)
        let cardio = CardioAwardStore(settings: settings, persistence: cardioPersistence, healthKit: health)
        await cardio.start()
        let oldID = CardioWorkoutScoring.awardID(for: health.recorded[0])
        let newID = CardioWorkoutScoring.awardID(for: health.recorded[1])
        let event = RandomEventPayload(id: 43, visitorID: .roadwarden, templateID: .distanceOuting,
            params: .init(skill: .endurance, target: 5_000), conditionText: "Cover 5 km in one outing",
            pitch: .atLevel, targetLevel: 20, lampGrade: .lesser, cosmeticAlreadyOwned: false,
            arrivedAt: now.addingTimeInterval(-4_000), departsAt: nil, completedAt: nil, reward: [], rewardWorkoutID: nil)
        let server = RejectedEventProofServer(event: event, rejectedAwardID: oldID)
        let persistence = PhoneRandomEventPersistence(rootOverride: root)
        var pending = PhoneRandomEventDocument()
        pending.proofs["42"] = try .init(eventID: 42, request: .init(awardID: oldID,
            startedAt: health.recorded[0].start, endedAt: health.recorded[0].end))
        try await persistence.save(pending, scope: scope)
        let store = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in await server.fetch() },
            submitCompletion: { _, _, id, body in try await server.submit(eventID: id, body: body) },
            registerCapability: { _, _, _ in await server.fetch() })
        await store.refresh()
        #expect(await server.postedAwardIDs == [oldID, newID])
        #expect(store.currentEvent?.id == 43 && store.presentationStage == "stamp")
        let retained = try await persistence.load(scope: scope)
        let key = PhoneRandomEventDocument.rejectionKey(eventID: 42, awardID: oldID)
        #expect(retained.proofs["42"] == nil)
        #expect(retained.rejectedProofs?[key]?.proof.body == pending.proofs["42"]?.body)
    }
}

/// The server's side of one outing and of the Roadwarden's visit.
private actor OutingServer {
    let event: RandomEventPayload
    private var answers: [String: Result<ActivityLinkState, SkillsAPIError>] = [:]
    private var hasLeft = false
    private var goneAt: Date?
    private(set) var claims: [String] = []

    init(event: RandomEventPayload) { self.event = event }

    func answer(_ workoutID: String, with result: Result<ActivityLinkState, SkillsAPIError>) { answers[workoutID] = result }
    func leave() { hasLeft = true }
    /// He left, and is now listed among those who have.
    func leave(at date: Date) { hasLeft = true; goneAt = date }

    func submit(_ body: Data) throws -> HealthActivityReceiptPayload {
        let request = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
        let state = try (answers[request.workoutUUID] ?? .failure(.transport)).get()
        return .init(submissionID: request.submissionID, activityID: "activity-" + request.submissionID,
            linkState: state, method: request.method, explanation: "",
            baseXP: state == .pending ? [] : [.init(skill: .endurance, xp: 900)], duplicate: false)
    }

    func visit() -> RandomEventsPayload {
        let gone = claims.isEmpty ? goneAt.map { departsAt in
            RandomEventPayload(id: event.id, visitorID: event.visitorID, templateID: event.templateID, params: event.params,
                conditionText: event.conditionText, pitch: event.pitch, targetLevel: event.targetLevel, lampGrade: event.lampGrade,
                cosmeticAlreadyOwned: false, arrivedAt: event.arrivedAt, departsAt: departsAt, completedAt: nil, reward: [],
                rewardWorkoutID: nil)
        } : nil
        return .init(enabled: true, active: hasLeft || !claims.isEmpty ? nil : event, completed: [],
                     departed: [gone].compactMap { $0 }, serverNow: Date())
    }

    func complete(_ body: Data) throws -> RandomEventCompletionReceipt {
        claims.append(try APIJSONCoding.decode(RandomEventCompletionRequest.self, from: body).awardID)
        return .init(eventID: event.id, duplicate: false, rewardWorkoutID: claims[0])
    }
}

@MainActor
private struct OutingVisit {
    static let first = "11111111-1111-1111-1111-111111111111"
    static let second = "22222222-2222-2222-2222-222222222222"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let server: OutingServer
    let cardio: CardioAwardStore
    let store: PhoneRandomEventStore

    /// Both outings are past his 5 km and wait to be sent.
    init() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://event.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let now = Date(), health = NoEventHealth()
        health.isHealthDataAvailable = true
        var document = CardioAwardLocalDocument(activationAt: now.addingTimeInterval(-10_000))
        document.enabled = true
        for (id, start) in [(Self.first, -7_200.0), (Self.second, -3_600.0)] {
            let outing = RecordedCardioWorkout(id: id, activity: .walking, start: now.addingTimeInterval(start),
                end: now.addingTimeInterval(start + 3_000), heartRateSamples: [], activeEnergyKilocalories: nil,
                distanceMetres: 5_400, activityType: .walking, activeSeconds: 3_000)
            health.recorded.append(outing)
            document.workoutsByID[id] = .init(state: .queued, activity: .walking, start: outing.start, end: outing.end,
                awardID: "health-" + id, skill: .endurance, xp: 900, note: nil, updatedAt: now)
            document.activityOutboxBySubmissionID["health-" + id] = try .init(request: .init(
                submissionID: "health-" + id, workoutUUID: id, sourceRevision: 1, activity: .walking,
                startedAt: outing.start, endedAt: outing.end, activeSeconds: 3_000, distanceMetres: 5_400,
                averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: ScoringVersion.current.id))
        }
        let persistence = CardioAwardPersistence(rootOverride: root)
        try await persistence.save(
            document, scope: RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey))
        let server = OutingServer(event: .init(id: 44, visitorID: .roadwarden, templateID: .distanceOuting,
            params: .init(skill: .endurance, target: 5_000), conditionText: "Cover 5 km in one outing",
            pitch: .atLevel, targetLevel: 20, lampGrade: .lesser, cosmeticAlreadyOwned: false,
            arrivedAt: now.addingTimeInterval(-9_000), departsAt: nil, completedAt: nil, reward: [], rewardWorkoutID: nil))
        self.server = server
        cardio = CardioAwardStore(settings: settings, persistence: persistence, healthKit: health,
            submitHealthActivity: { _, _, _, body in try await server.submit(body) })
        store = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: .init(rootOverride: root),
            fetchEvents: { _, _ in await server.visit() },
            submitCompletion: { _, _, _, body in try await server.complete(body) },
            registerCapability: { _, _, _ in await server.visit() })
    }

    /// What opening the app does: the outings first, then the visitor.
    func open() async {
        await cardio.start()
        await store.refresh()
    }
}

extension PhoneRandomEventStoreTests {
    @Test func anOutingAwaitingAnAnswerIsNotCheckingAndIsClaimedOnceAnswered() async throws {
        let visit = try await OutingVisit()
        defer { try? FileManager.default.removeItem(at: visit.root) }
        await visit.open()
        #expect(visit.store.checking && visit.store.bestMetres == 5_400)

        // "Same activity?" is asked of both. Nothing more is being checked.
        for id in [OutingVisit.first, OutingVisit.second] { await visit.server.answer(id, with: .success(.pending)) }
        await visit.open()
        #expect(!visit.store.checking && visit.store.bestMetres == 5_400)
        #expect(await visit.server.claims.isEmpty)

        // The answer may come after he has gone.
        await visit.server.leave()
        await visit.open()
        for id in [OutingVisit.first, OutingVisit.second] { await visit.server.answer(id, with: .success(.linked)) }
        await visit.open()
        #expect(await visit.server.claims.count == 1)
    }

    @Test func whatWasDoneBeforeHeLeftIsJudgedByAPhoneThatOnlyNowLooks() async throws {
        let visit = try await OutingVisit()
        defer { try? FileManager.default.removeItem(at: visit.root) }
        for id in [OutingVisit.first, OutingVisit.second] { await visit.server.answer(id, with: .success(.founding)) }
        // Between the two outings, so only the first was his.
        await visit.server.leave(at: Date().addingTimeInterval(-3_800))
        await visit.open()
        #expect(await visit.server.claims == ["derived-" + OutingVisit.first])
    }

    @Test func anOutingThatWasNotPaidGivesWayToTheNext() async throws {
        for refusal in [SkillsAPIError.conflict, .invalidRequest] {
            let visit = try await OutingVisit()
            defer { try? FileManager.default.removeItem(at: visit.root) }
            // Neither has been answered, and the first is saved for him.
            await visit.open()
            await visit.server.answer(OutingVisit.first, with: .failure(refusal))
            await visit.open()
            // The second, still on its way, has taken its place before he leaves.
            #expect(visit.store.checking)
            await visit.server.leave()
            await visit.open()
            await visit.server.answer(OutingVisit.second, with: .success(.founding))
            await visit.open()
            #expect(await visit.server.claims == ["derived-" + OutingVisit.second])
        }
    }

    @Test func theCardStopsCheckingWhenNoOutingWasPaid() async throws {
        let visit = try await OutingVisit()
        defer { try? FileManager.default.removeItem(at: visit.root) }
        await visit.open()
        #expect(visit.store.checking)
        for id in [OutingVisit.first, OutingVisit.second] { await visit.server.answer(id, with: .failure(.conflict)) }
        await visit.open()
        #expect(!visit.store.checking && visit.store.bestMetres == 5_400)
        #expect(await visit.server.claims.isEmpty)
    }
}

// MARK: - The visitors who ask for minutes

/// A server with all three switched on.
private actor MinutesServer {
    private var judged: [RandomEventVisitorID: Bool] = [.floatingLlama: false, .stoker: false, .willow: false]
    private var event: RandomEventPayload?
    /// Each answer the phone gave, in turn.
    private(set) var answers: [[RandomEventVisitorID: Bool]] = []
    private(set) var claims: [RandomEventCompletionRequest] = []

    func arrive(_ visitorID: RandomEventVisitorID, _ templateID: RandomEventTemplateID, asking skill: Skill, for minutes: Int) {
        event = .init(id: 61, visitorID: visitorID, templateID: templateID, params: .init(skill: skill, target: minutes),
            conditionText: "Give them their minutes", pitch: .atLevel, targetLevel: 20, lampGrade: .lesser,
            cosmeticAlreadyOwned: false, arrivedAt: Date().addingTimeInterval(-9_000), departsAt: nil, completedAt: nil,
            reward: [], rewardWorkoutID: nil)
    }

    func visits() -> RandomEventsPayload {
        .init(enabled: true, active: claims.isEmpty ? event : nil, completed: [], serverNow: Date(), healthVisitors: judged)
    }

    func answer(_ said: [RandomEventVisitorID: Bool]) -> RandomEventsPayload {
        answers.append(said)
        judged.merge(said) { $1 }
        return visits()
    }

    /// The last outing turns out to be Endurance, which the phone could not know.
    func submit(_ body: Data) throws -> HealthActivityReceiptPayload {
        let request = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
        let skill: Skill = request.workoutUUID == MinutesVisit.long ? .endurance : .conditioning
        return .init(submissionID: request.submissionID, activityID: "activity-" + request.submissionID,
            linkState: .founding, method: request.method, explanation: "", baseXP: [.init(skill: skill, xp: 900)], duplicate: false)
    }

    func complete(_ body: Data) throws -> RandomEventCompletionReceipt {
        let claim = try APIJSONCoding.decode(RandomEventCompletionRequest.self, from: body)
        claims.append(claim)
        return .init(eventID: 61, duplicate: false, rewardWorkoutID: claim.awardID)
    }
}

@MainActor
private final class MinutesMindful: MindfulHealthReading {
    var sittings: [PrayerCredit.Session] = []
    var isHealthDataAvailable = true
    var changeHandler: (() async -> Void)?
    func requestReadAuthorization() async throws {}
    func startObserving() async {}
    func stopObserving() async {}
    func changes(after anchorData: Data?, since activationAt: Date) async throws -> HealthKitMindfulChanges {
        defer { sittings = [] }
        return .init(added: sittings, deletedSampleIDs: [], anchorData: nil)
    }
}

@MainActor
private struct MinutesVisit {
    static let short = "11111111-1111-1111-1111-111111111111"
    static let enough = "22222222-2222-2222-2222-222222222222"
    nonisolated static let long = "33333333-3333-3333-3333-333333333333"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let server = MinutesServer()
    let mindful = MinutesMindful()
    let cardio: CardioAwardStore
    let prayer: PrayerAwardStore
    let store: PhoneRandomEventStore

    /// Recorded workouts are on, with three outings waiting to be sent, and Mindful Minutes is off.
    init() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://event.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let now = Date(), health = NoEventHealth(), server = self.server
        health.isHealthDataAvailable = true
        var document = CardioAwardLocalDocument(activationAt: now.addingTimeInterval(-10_000))
        document.enabled = true
        for (id, start, seconds) in [(Self.short, -8_000.0, 898.0), (Self.enough, -6_000, 900), (Self.long, -4_000, 2_400)] {
            let outing = RecordedCardioWorkout(id: id, activity: .other, start: now.addingTimeInterval(start),
                end: now.addingTimeInterval(start + seconds), heartRateSamples: [], activeEnergyKilocalories: nil,
                distanceMetres: nil, activityType: .intervals, activeSeconds: seconds)
            health.recorded.append(outing)
            document.workoutsByID[id] = .init(state: .queued, activity: .other, start: outing.start, end: outing.end,
                awardID: "health-" + id, skill: .conditioning, xp: 900, note: nil, updatedAt: now, visitorSkill: .conditioning)
            document.activityOutboxBySubmissionID["health-" + id] = try .init(request: .init(
                submissionID: "health-" + id, workoutUUID: id, sourceRevision: 1, activity: .intervals,
                startedAt: outing.start, endedAt: outing.end, activeSeconds: seconds, distanceMetres: nil,
                averageWatts: nil, method: .heartRateFallback, heartRateBaseXP: 900, formulaVersion: ScoringVersion.current.id))
        }
        let persistence = CardioAwardPersistence(rootOverride: root)
        try await persistence.save(
            document, scope: RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey))
        cardio = CardioAwardStore(settings: settings, persistence: persistence, healthKit: health,
            submitHealthActivity: { _, _, _, body in try await server.submit(body) })
        prayer = PrayerAwardStore(settings: settings, persistence: .init(rootOverride: root), healthKit: mindful,
            readSleepIntervals: { _ in [] },
            submitAward: { _, _, _, body in
                let request = try APIJSONCoding.decode(DerivedAwardRequest.self, from: body)
                return .init(awardID: request.awardID, source: request.source, skill: request.skill, xp: request.xp,
                    occurredAt: request.occurredAt, formulaVersion: request.formulaVersion, duplicate: false,
                    skillAfter: .init(skill: request.skill.rawValue, displayName: request.skill.displayName, level: 2,
                        earnedXP: request.xp, grantedXP: 0, totalXP: request.xp, xpToNextLevel: 100, progress: 0.5))
            })
        store = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, prayerAwards: prayer,
            persistence: .init(rootOverride: root), fetchEvents: { _, _ in await server.visits() },
            submitCompletion: { _, _, _, body in try await server.complete(body) },
            registerCapability: { _, _, _ in await server.visits() },
            declareVisitors: { _, _, said in await server.answer(said) })
    }

    func open() async {
        await cardio.start()
        await prayer.start()
        await store.refresh()
    }
}

extension PhoneRandomEventStoreTests {
    @Test func thePhoneAnswersForEachVisitorByTheSettingTheyAreJudgedFrom() async throws {
        let visit = try await MinutesVisit()
        defer { try? FileManager.default.removeItem(at: visit.root) }
        await visit.open()
        await visit.open()
        #expect(await visit.server.answers == [[.stoker: true, .willow: true]])
        await visit.prayer.enable()
        await visit.store.refresh()
        #expect(await visit.server.answers.last == [.floatingLlama: true])
        await visit.cardio.setEnabled(false)
        await visit.store.refresh()
        await visit.store.refresh()
        #expect(await visit.server.answers.count == 3)
        #expect(await visit.server.answers.last == [.stoker: false, .willow: false])
    }

    @Test func oneLongEnoughOutingOfTheRightKindAnswersTheStoker() async throws {
        let visit = try await MinutesVisit()
        defer { try? FileManager.default.removeItem(at: visit.root) }
        await visit.server.arrive(.stoker, .conditioningOuting, asking: .conditioning, for: 15)
        await visit.open()
        let claims = await visit.server.claims
        #expect(claims.map(\.awardID) == ["derived-" + MinutesVisit.enough])
    }

    @Test func oneLongEnoughSittingAnswersTheLlama() async throws {
        let visit = try await MinutesVisit()
        defer { try? FileManager.default.removeItem(at: visit.root) }
        await visit.server.arrive(.floatingLlama, .mindfulSitting, asking: .prayer, for: 10)
        await visit.open()
        // Not shown until this phone reads Mindful Minutes.
        #expect(visit.store.currentEvent == nil)
        await visit.prayer.enable()
        let end = Date()
        visit.mindful.sittings = [.init(id: MinutesVisit.enough, start: end.addingTimeInterval(-600), end: end)]
        await visit.prayer.refresh()
        await visit.store.refresh()
        let claim = try #require(await visit.server.claims.first)
        #expect(claim.awardID == "derived-" + MinutesVisit.enough)
        #expect(abs(end.timeIntervalSince(claim.startedAt) - 600) < 0.01)
    }
}


// These tests exercise the native store's monotonic timer and the actual shell,
// rather than recreating the ChallengesPresentation transitions in a test.
@MainActor
final class PhoneVisitorLifecycleTests: XCTestCase {
    func testExpiryPublishesFarewellWithoutRefreshAndKeepsPermanentTab() async throws {
        try ReleaseCheck.leavesOut("waits ten seconds for a visitor to leave")
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let settings = fixture.reads.settings
        let cardio = CardioAwardStore(settings: settings, healthKit: NoEventHealth())
        let instant = Date()
        let event = visitorFixture(departsAt: instant.addingTimeInterval(10))
        let store = PhoneRandomEventStore(settings: settings, cardioAwards: cardio,
            persistence: .init(rootOverride: fixture.reads.directory.appendingPathComponent("visitor")),
            fetchEvents: { _, _ in .init(enabled: true, active: event, completed: [], serverNow: instant, liftingEnabled: true) })
        await store.refresh()
        let boardSaved = await store.setPresentationStage("board")
        XCTAssertTrue(boardSaved)
        let notifications = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: .denied), application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "visitor-test", inbox: fixture.inbox)
        let host = try WorkoutViewHost(PhoneRootScreen(viewModel: fixture.coordinator.skills,
            settings: settings, energyStore: RecoveryEnergyStore(settings: settings,
                persistence: RecoveryEnergyPersistence(rootOverride: fixture.reads.directory.appendingPathComponent("energy")),
                permitsRefresh: { false }), notifications: notifications, lampSpends: PhoneLampSpendBook(settings: settings),
            runsLiveRefreshes: false,
            workoutCoordinator: fixture.coordinator, initialDestination: .quests,
            cardioStore: cardio,
            diaries: PhoneDiaryStore(settings: settings, initialBook: DiarySamples.review(now: instant)),
            randomEvents: store).environment(\.scenePhase, .active))
        defer { host.close(); store.setActive(false) }
        let before = try await host.renderedText(test: self, name: "visitor-before-expiry", until: { $0.contains("visitor") })
        XCTAssertTrue(before.contains("visitor"), before)
        // The no-network shell disables background services on appear. Resume
        // this injected store alone: its real timer must invalidate SwiftUI.
        store.setActive(true)
        let expired = expectation(description: "Store publishes its timed expiry")
        let observation = store.$presentationStage.dropFirst().sink { stage in
            if stage == "farewell" { expired.fulfill() }
        }
        defer { observation.cancel() }
        await fulfillment(of: [expired], timeout: 15)
        XCTAssertEqual(store.currentEvent?.id, event.id)
        XCTAssertTrue(store.isDepartureFarewell)
        let after = try await host.renderedText(test: self, name: "visitor-after-expiry", until: { $0.contains("visitors") && $0.contains("barbell") })
        XCTAssertTrue(after.contains("barbell"), after)
        XCTAssertTrue(after.contains("visitors"), after)
        XCTAssertFalse(after.contains("road is quiet"), after)
    }

    func testExpiredGrantedRewardSurvivesRestartUntilFarewellFinishes() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let settings = fixture.reads.settings
        let cardio = CardioAwardStore(settings: settings, healthKit: NoEventHealth())
        let instant = Date()
        let event = visitorFixture(departsAt: instant.addingTimeInterval(-120), completed: true)
        let persistence = PhoneRandomEventPersistence(rootOverride: fixture.reads.directory.appendingPathComponent("visitor"))
        let first = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in .init(enabled: false, active: nil, completed: [event], serverNow: instant) },
            submitCompletion: { _, _, _, _ in XCTFail("Presentation must not award again"); throw SkillsAPIError.invalidRequest })
        await first.refresh()
        XCTAssertEqual(first.currentEvent?.id, event.id)
        let saved = await first.setPresentationStage("farewell")
        XCTAssertTrue(saved)
        let restarted = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in throw SkillsAPIError.transport })
        await restarted.refresh()
        XCTAssertEqual(restarted.currentEvent?.id, event.id)
        XCTAssertEqual(restarted.presentationStage, "farewell")
        let finished = await restarted.setPresentationStage("finished")
        XCTAssertTrue(finished)
        XCTAssertNil(restarted.currentEvent)
        let third = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in .init(enabled: false, active: nil, completed: [event], serverNow: instant) })
        await third.refresh()
        XCTAssertNil(third.currentEvent, "A refreshed completed grant must not reopen a finished farewell")
    }
}

private func visitorFixture(departsAt: Date, completed: Bool = false, id: Int64 = 42) -> RandomEventPayload {
    .init(id: id, visitorID: .roadwarden, templateID: .distanceOuting,
          params: .init(skill: .endurance, target: 5_000), conditionText: "Cover 5 km in one outing",
          pitch: .atLevel, targetLevel: 20, lampGrade: .lesser, cosmeticAlreadyOwned: false,
          arrivedAt: departsAt.addingTimeInterval(-3_600), departsAt: departsAt,
          completedAt: completed ? departsAt.addingTimeInterval(-60) : nil,
          reward: completed ? [.init(itemID: "lamp_lesser", quantity: 1)] : [],
          rewardWorkoutID: completed ? "derived-proof" : nil)
}


extension PhoneRandomEventStoreTests {
    @Test(arguments: RandomEventVisitorID.allCases)
    func everyVisitorCanReachItsBoardButCannotRevealAnUnearnedReward(_ visitorID: RandomEventVisitorID) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://visitors.example.test"
        settings.readKey = "account-a"
        let instant = Date()
        let visitor = RandomEventVisitors.visitor(for: visitorID)
        let event = RandomEventPayload(id: 91, visitorID: visitorID, templateID: visitor.templates[0],
            params: .init(skill: visitor.skills[0], target: 5), conditionText: "An agreed challenge",
            pitch: .atLevel, targetLevel: 20, lampGrade: .greater, cosmeticAlreadyOwned: false,
            arrivedAt: instant.addingTimeInterval(-100), departsAt: instant.addingTimeInterval(100),
            completedAt: nil, reward: [], rewardWorkoutID: nil,
            rook: visitorID == .rook ? RookVisit(name: "Pip", race: .init(kind: .walking, metres: 500, seconds: 300)) : nil)
        let store = PhoneRandomEventStore(settings: settings,
            cardioAwards: CardioAwardStore(settings: settings, healthKit: NoEventHealth()),
            persistence: .init(rootOverride: root),
            // As the server says it once it knows the visitors who are won in minutes: without that, they are kept from the player.
            fetchEvents: { _, _ in .init(enabled: true, active: event, completed: [], serverNow: instant, liftingEnabled: true,
                                         healthVisitors: Dictionary(uniqueKeysWithValues: RandomEventVisitors.healthMinutes.map { ($0, true) })) })
        await store.refresh()
        #expect(store.currentEvent?.visitorID == visitorID)
        #expect(await store.setPresentationStage("board"))
        #expect(!((await store.setPresentationStage("lamp"))), "An unverified visitor cannot grant a reward")
        store.setActive(false)
    }
}


extension PhoneRandomEventStoreTests {
    @Test func visitorDotIsScopedToTheVisibleUpdateAndNeverConsumesAVisitOrReward() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://visitors.example.test"
        settings.readKey = "account-a"
        let instant = Date()
        let end = instant.addingTimeInterval(30)
        let arrival = visitorFixture(departsAt: end)
        let replacement = visitorFixture(departsAt: end, id: 43)
        let completed = visitorFixture(departsAt: end, completed: true)
        let persistence = PhoneRandomEventPersistence(rootOverride: root)
        let cardio = CardioAwardStore(settings: settings, healthKit: NoEventHealth())
        func loaded(_ event: RandomEventPayload?, reward: Bool = false) async -> PhoneRandomEventStore {
            let store = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
                fetchEvents: { _, _ in
                    guard let event else { throw SkillsAPIError.transport }
                    return .init(enabled: true, active: reward ? nil : event, completed: reward ? [event] : [], serverNow: instant)
                }, now: { instant })
            await store.refresh()
            return store
        }
        let first = await loaded(arrival)
        let dot = try #require(first.visitorUpdate)
        #expect(dot.kind == .arrival(42))
        first.setActive(false)
        let failed = await loaded(nil)
        await failed.saw(dot)
        #expect(failed.visitorUpdate == dot)
        failed.setActive(false)
        let next = await loaded(replacement)
        await next.saw(dot)
        #expect(next.visitorUpdate?.kind == .arrival(43))
        next.setActive(false)
        let again = await loaded(arrival)
        await again.saw(dot)
        #expect(again.visitorUpdate == nil)
        #expect(again.currentEvent?.id == 42)
        #expect(again.presentationStage == "arrival")
        again.setActive(false)
        let restarted = await loaded(arrival)
        #expect(restarted.visitorUpdate == nil)
        restarted.setActive(false)
        settings.readKey = "account-b"
        let other = await loaded(arrival)
        await other.saw(dot)
        #expect(other.visitorUpdate?.kind == .arrival(42))
        other.setActive(false)
        settings.readKey = "account-a"
        let earned = await loaded(completed, reward: true)
        await earned.saw(dot)
        let reward = try #require(earned.visitorUpdate)
        #expect(reward.kind == .reward(42))
        await earned.saw(reward)
        #expect(earned.visitorUpdate == nil)
        #expect(earned.presentationStage == "stamp")
        #expect(earned.currentEvent?.rewardWorkoutID == "derived-proof")
        earned.setActive(false)
    }

    @Test func departureAcknowledgementSurvivesRestartAndDoesNotHideLateGrant() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://visitors.example.test"
        settings.readKey = "account-a"
        let instant = Date()
        let departed = visitorFixture(departsAt: instant.addingTimeInterval(-100))
        let persistence = PhoneRandomEventPersistence(rootOverride: root)
        let cardio = CardioAwardStore(settings: settings, healthKit: NoEventHealth())
        let first = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in .init(enabled: true, active: nil, completed: [], departed: [departed], serverNow: instant) })
        await first.refresh()
        #expect(first.currentEvent?.id == 42)
        #expect(first.presentationStage == "farewell")
        #expect(first.visitorUpdate == nil)
        #expect(!((await first.setPresentationStage("lamp"))))
        let cancelledAcknowledgement = Task { await first.setPresentationStage("finished", eventID: 42) }
        cancelledAcknowledgement.cancel()
        #expect(!(await cancelledAcknowledgement.value))
        #expect(first.currentEvent?.id == 42)
        #expect(await first.setPresentationStage("finished", eventID: 42))
        #expect(first.currentEvent == nil)
        let restart = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in .init(enabled: true, active: nil, completed: [], departed: [departed], serverNow: instant) })
        await restart.refresh()
        #expect(restart.currentEvent == nil)
        settings.readKey = "account-b"
        #expect(restart.currentEvent == nil)
        await restart.refresh()
        #expect(restart.currentEvent?.id == 42, "Farewell acknowledgement belongs to one account")
        settings.readKey = "account-a"
        let completed = visitorFixture(departsAt: instant.addingTimeInterval(-100), completed: true)
        let late = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in .init(enabled: false, active: nil, completed: [completed], serverNow: instant) })
        await late.refresh()
        #expect(late.currentEvent?.id == 42)
        #expect(late.presentationStage == "stamp", "Acknowledging departure must not consume an authoritative late grant")
        first.setActive(false); restart.setActive(false); late.setActive(false)
    }
}


extension PhoneRandomEventStoreTests {
    @Test(arguments: RandomEventVisitorID.allCases)
    func everyGrantedVisitorRewardSurvivesFlagOffUntilPresentationFinishes(_ visitorID: RandomEventVisitorID) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://visitors.example.test"
        settings.readKey = "account-a"
        let instant = Date()
        let visitor = RandomEventVisitors.visitor(for: visitorID)
        let event = RandomEventPayload(id: 92, visitorID: visitorID, templateID: visitor.templates[0],
            params: .init(skill: visitor.skills[0], target: 5), conditionText: "An agreed challenge",
            pitch: .atLevel, targetLevel: 20, lampGrade: .greater, cosmeticAlreadyOwned: false,
            arrivedAt: instant.addingTimeInterval(-200), departsAt: instant.addingTimeInterval(-100),
            completedAt: instant.addingTimeInterval(-50), reward: [.init(itemID: "lamp_greater", quantity: 1)],
            rewardWorkoutID: "authoritative-grant",
            rook: visitorID == .rook ? RookVisit(name: "Pip", race: .init(kind: .walking, metres: 500, seconds: 300)) : nil)
        let store = PhoneRandomEventStore(settings: settings,
            cardioAwards: CardioAwardStore(settings: settings, healthKit: NoEventHealth()),
            persistence: .init(rootOverride: root),
            fetchEvents: { _, _ in .init(enabled: false, active: nil, completed: [event], serverNow: instant) },
            submitCompletion: { _, _, _, _ in Issue.record("Browsing cannot grant an item"); throw SkillsAPIError.invalidRequest })
        await store.refresh()
        #expect(store.currentEvent?.visitorID == visitorID)
        #expect(store.presentationStage == "stamp")
        #expect(await store.setPresentationStage("finished", eventID: 92))
        #expect(store.currentEvent == nil)
        store.setActive(false)
    }
}

extension PhoneRandomEventStoreTests {
    @Test func smithDismissalLeavesTermsAvailableAndAnAcceptedWagerSurvivesALostRead() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://event.example.test"
        settings.readKey = "account-a"
        settings.appWriteKey = "write"
        let persistence = PhoneRandomEventPersistence(rootOverride: root)
        let cardio = CardioAwardStore(settings: settings, healthKit: NoEventHealth())
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        let offer = SmithWager(id: "wager", routineID: "push-a", routineTitle: "Push A",
            offeredAt: instant, expiresAt: instant.addingTimeInterval(600), state: .offered,
            silver: .init(productID: "silver", name: "Silver", bonusPercent: 25, workouts: 20, repairCost: 40),
            gold: .init(productID: "gold", name: "Gold", bonusPercent: 65, workouts: 12, repairCost: 60),
            targets: [], required: 3)
        let accepted = offer.resolved(state: .accepted, at: instant)
        let first = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in .init(enabled: false, active: nil, completed: [], serverNow: instant, smithEnabled: false) },
            enableSmith: { _, key in
                #expect(key == "write")
                return .init(enabled: false, active: nil, completed: [], serverNow: instant, smithWager: offer, smithEnabled: true)
            }, now: { instant })
        await first.refresh()
        #expect(first.smithOnHome)
        let mark = try #require(first.visitorUpdate)
        #expect(mark.kind == .offer(offer.id))
        await first.saw(mark)
        #expect(first.visitorUpdate == nil)
        #expect(first.smithOnHome && first.smithWager == offer)
        await first.hideSmith(offer.id)
        #expect(!first.smithOnHome)
        #expect(first.smithWager == offer)
        first.setActive(false)

        let second = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in throw SkillsAPIError.transport },
            decideWager: { _, key, request in
                #expect(key == "write")
                #expect(request == SmithWagerDecision(id: offer.id, accept: true))
                return accepted
            }, now: { instant })
        await second.refresh()
        #expect(!second.smithOnHome)
        #expect(await second.answerSmith(offer.id, accept: true))
        #expect(second.smithWager == accepted)
        #expect(second.visitorUpdate == nil)
        #expect(try await persistence.load(scope: settings.accountScope).cachedPayload?.smithWager == accepted)
        #expect(!(await second.answerSmith(offer.id, accept: true)))
        settings.readKey = "account-b"
        #expect(second.smithWager == nil)
        settings.readKey = "account-a"
        second.setActive(false)

        let later = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in throw SkillsAPIError.transport }, now: { accepted.expiresAt })
        await later.refresh()
        let expiredStake = accepted.resolved(state: .expired, at: accepted.expiresAt)
        #expect(later.smithWager == expiredStake)
        #expect(later.smithFarewell == expiredStake)
        #expect(!later.smithExpiryConfirmed)
        #expect(!later.smithOnHome)
        #expect(!later.hasSmithVisit)
        later.setActive(false)

        let expiredOffer = offer.resolved(state: .expired, at: offer.expiresAt)
        let loss = accepted.resolved(state: .lost, at: accepted.expiresAt)
        let win = accepted.resolved(state: .won, at: accepted.expiresAt)
        for (receipt, days, visible) in [(expiredOffer, 0, false), (expiredStake, 30, true),
                                         (loss, 6, true), (loss, 7, false), (win, 7, false)] {
            let serverTime = receipt.expiresAt.addingTimeInterval(Double(days) * 86_400)
            let board = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
                fetchEvents: { _, _ in
                    .init(enabled: false, active: nil, completed: [], serverNow: serverTime,
                          smithWager: receipt, smithEnabled: true)
                }, now: { serverTime })
            await board.refresh()
            #expect((board.smithWager != nil) == visible)
            #expect((board.smithFarewell != nil) == (receipt == expiredStake))
            #expect(board.smithExpiryConfirmed == (receipt == expiredStake))
            #expect(!board.smithOnHome)
            board.setActive(false)
        }
    }
}

private actor SmithSeenRecorder {
    private(set) var ids: [String] = []

    func mark(_ request: SmithFarewellRequest) throws -> SmithFarewellRequest {
        ids.append(request.id)
        if ids.count == 1 { throw SkillsAPIError.transport }
        return request
    }

    func waitFor(_ count: Int) async throws {
        for _ in 0..<200 where ids.count < count { try await Task.sleep(for: .milliseconds(10)) }
        try #require(ids.count == count)
    }
}

extension PhoneRandomEventStoreTests {
    @Test func smithFarewellAcknowledgementSurvivesOfflineRestartAndRetriesForOnlyItsOwner() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://event.example.test"
        settings.readKey = "account-a"
        settings.appWriteKey = "write-a"
        let persistence = PhoneRandomEventPersistence(rootOverride: root)
        let cardio = CardioAwardStore(settings: settings, healthKit: NoEventHealth())
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let deadline = start.addingTimeInterval(SmithRules.lifetime)
        func stake(_ id: String) -> SmithWager {
            SmithWager(id: id, routineID: "push-a", routineTitle: "Push A", offeredAt: start,
                       expiresAt: deadline, acceptedAt: start, state: .accepted,
                       silver: SmithArmour.silver, gold: SmithArmour.gold, targets: [], required: 3)
        }
        let accepted = stake("first")
        var cached = PhoneRandomEventDocument()
        cached.cachedAt = start
        cached.cachedPayload = .init(enabled: false, active: nil, completed: [], serverNow: start,
                                     smithWager: accepted, smithEnabled: true)
        try await persistence.save(cached, scope: settings.accountScope)
        let server = SmithSeenRecorder()
        let seen: PhoneRandomEventStore.MarkSmithSeen = { _, key, request in
            #expect(key == "write-a")
            return try await server.mark(request)
        }
        let offline = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
            fetchEvents: { _, _ in throw SkillsAPIError.transport }, markSmithSeen: seen, now: { deadline })
        await offline.refresh()
        #expect(!(await offline.dismissSmithFarewell("second")))
        #expect(await offline.dismissSmithFarewell(accepted.id))
        #expect(offline.smithFarewell == nil)
        #expect(offline.smithWager == nil)
        try await server.waitFor(1)
        let saved = try await persistence.load(scope: settings.accountScope)
        #expect(saved.seenSmithFarewellID == accepted.id)
        #expect(saved.cachedPayload?.smithWager == accepted)
        offline.setActive(false)

        func read(_ wager: SmithWager) async -> PhoneRandomEventStore {
            let board = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence,
                fetchEvents: { _, _ in
                    .init(enabled: false, active: nil, completed: [], serverNow: deadline, smithWager: wager, smithEnabled: true)
                }, markSmithSeen: seen, now: { deadline })
            await board.refresh()
            return board
        }

        let expired = accepted.resolved(state: .expired, at: deadline)
        let restarted = await read(expired)
        #expect(restarted.smithFarewell == nil)
        try await server.waitFor(2)
        await restarted.refresh()
        #expect(await server.ids == [accepted.id, accepted.id])
        settings.readKey = "account-b"
        #expect(!(await restarted.dismissSmithFarewell(accepted.id)))
        await restarted.refresh()
        #expect(restarted.smithFarewell == expired)
        restarted.setActive(false)

        settings.readKey = "account-a"
        let lateWin = accepted.resolved(state: .won, at: deadline)
        let winner = await read(lateWin)
        #expect(winner.smithWager == lateWin)
        #expect(winner.smithFarewell == nil)
        winner.setActive(false)
        let next = await read(stake("second").resolved(state: .expired, at: deadline))
        #expect(next.smithFarewell?.id == "second")
        next.setActive(false)
    }
}

private actor InnReplyFixture {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    private(set) var replies: [RookVisitReply] = []
    private var rival = RookVisit(name: "Pip", templateID: "bench", lift: "Bench press",
        rounds: Array(repeating: .init(kilograms: 60, reps: 5, roll: 3, sides: 10, xp: 100), count: 3),
        usual: 310, callback: "I scored 300 XP.")

    func board() -> RandomEventsPayload {
        let grade: RandomEventLampGrade = rival.stretch ? .greater : .standard
        let event = RandomEventPayload(id: 77, visitorID: .rook, templateID: .rookMatch,
            params: .init(target: rival.target), conditionText: rival.task,
            pitch: rival.stretch ? .stretch : .atLevel, targetLevel: 1, lampGrade: grade,
            cosmeticAlreadyOwned: false, arrivedAt: now.addingTimeInterval(-100), departsAt: now.addingTimeInterval(3600),
            completedAt: nil, reward: [.init(itemID: grade.itemID.rawValue, quantity: 1)], rewardWorkoutID: nil, rook: rival)
        return .init(enabled: false, active: event, completed: [], serverNow: now, liftingEnabled: true)
    }

    func loseReceipt(_ reply: RookVisitReply) throws -> RandomEventPayload {
        replies.append(reply)
        rival.reply(stretch: reply.stretch, at: now)
        throw SkillsAPIError.transport
    }
}

extension PhoneRandomEventStoreTests {
    @Test func aCapablePhoneRegistersWithItsOwnWriteKey() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://visitors.example.test"
        settings.readKey = "account-a"
        settings.appWriteKey = "write-a"
        let server = InnReplyFixture()
        let store = PhoneRandomEventStore(settings: settings,
            cardioAwards: CardioAwardStore(settings: settings, healthKit: NoEventHealth()),
            persistence: .init(rootOverride: root),
            fetchEvents: { _, key in
                #expect(key == "account-a")
                return .init(enabled: false, active: nil, completed: [], liftingEnabled: true, rookEnabled: false)
            },
            enableRook: { _, key in
                #expect(key == "write-a")
                return await server.board()
            })
        defer { store.setActive(false) }
        await store.refresh()
        #expect(store.currentEvent?.rook?.needsReply == true)
    }

    @Test func aLostInnReplyReadsTheFrozenChoiceWithoutOpeningAWagerOrClaimingALamp() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://visitors.example.test"
        settings.readKey = "account-a"
        settings.appWriteKey = "write-a"
        let server = InnReplyFixture()
        let store = PhoneRandomEventStore(settings: settings,
            cardioAwards: CardioAwardStore(settings: settings, healthKit: NoEventHealth()),
            persistence: .init(rootOverride: root),
            fetchEvents: { _, _ in await server.board() },
            submitCompletion: { _, _, _, _ in Issue.record("Only the server judges it"); throw SkillsAPIError.invalidRequest },
            decideWager: { _, _, _ in Issue.record("This visit is free"); throw SkillsAPIError.invalidRequest },
            replyToRook: { _, key, reply in
                #expect(key == "write-a")
                return try await server.loseReceipt(reply)
            })
        defer { store.setActive(false) }
        await store.refresh()
        settings.readKey = "account-b"
        #expect(!(await store.answerRook(77, stretch: false)))
        settings.readKey = "account-a"
        #expect(!(await store.answerRook(78, stretch: false)))
        #expect(await store.answerRook(77, stretch: true))
        #expect(!(await store.answerRook(77, stretch: false)))
        #expect(await server.replies == [RookVisitReply(id: 77, stretch: true)])
        let event = try #require(store.currentEvent)
        let notice = RandomEventNotice(event: event, bestMetres: 0, checking: false, isDeparture: false)
        #expect(notice.title == "Pip" && notice.rook?.needsReply == false)
        #expect(notice.lampGrade == .greater && !notice.cosmeticAwarded && !notice.verified)
        #expect(notice.artwork.backdropSlot == "VisitorRookInn" && notice.artwork.hasScene)
        #expect(!(await store.setPresentationStage("lamp")))
    }
}

extension PhoneRandomEventStoreTests {
    @Test func theYardPaintingRequiresTheActualScene() {
        let yard = RandomEventArtwork(visitorID: .rook, rookScene: .yard)
        #expect(yard.hasScene && yard.backdropSlot == "VisitorRookYard")
        #expect(!RandomEventArtwork(visitorID: .rook).hasScene)
    }

    @Test(arguments: RookKeepsake.allCases)
    func onlyTheGrantedKeepsakeFollowsTheLamp(_ item: RookKeepsake) throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func visit(won: Bool, seen: Bool = false) -> RandomEventPayload {
            var rival = RookVisit(name: "Pip", race: .init(kind: .walking, metres: 500, seconds: 300))
            if won { rival.record(.init(kind: .walking, metres: 500, seconds: 298)) }
            return .init(id: 15, visitorID: .rook, templateID: .rookMatch,
                params: .init(target: rival.target), conditionText: rival.task, pitch: .atLevel,
                targetLevel: 1, lampGrade: .standard, cosmeticAlreadyOwned: false,
                arrivedAt: now.addingTimeInterval(-600), departsAt: now.addingTimeInterval(600),
                completedAt: won ? now : nil,
                reward: [.init(itemID: item.rawValue, quantity: 1), .init(itemID: "lamp_standard", quantity: 1)],
                rewardWorkoutID: won ? "effort" : nil, seenAt: seen ? now : nil, rook: rival)
        }
        let offered = RandomEventNotice(event: visit(won: false), bestMetres: 0, checking: false, isDeparture: false)
        #expect(!offered.cosmeticAwarded && offered.earnedKeepsake == nil)
        let paid = visit(won: true)
        let notice = RandomEventNotice(event: paid, bestMetres: 0, checking: false, isDeparture: false)
        #expect(notice.artwork.backdropSlot == "VisitorRookRoad" && notice.artwork.hasScene)
        #expect(RandomEventPresentationStage.lamp.next(verified: notice.verified,
            hasCosmetic: notice.cosmeticAwarded) == .cosmetic)
        #expect(notice.cosmeticItemID == item.itemID)
        let artwork = ItemArtworkAsset.name(for: item.itemID) { UIImage(named: $0) != nil }
        #expect(artwork == "Item_" + item.rawValue)
        #expect(notice.keepsakeKind == item.benefit)
        #expect(notice.destination(at: .lamp) == RandomEventPresentationCopy.bag)
        #expect(notice.destination(at: .cosmetic) == "Added to your collection")
        let result = RandomEventsPayload(enabled: false, active: nil, completed: [paid])
        #expect(RandomEventGlance(result, at: now)?.keepsake == item)
        let kept = RandomEventsPayload(enabled: false, active: nil, completed: [visit(won: true, seen: true)])
        #expect(RandomEventGlance(kept, at: now) == nil)
        #expect(kept.completed.compactMap(\.earnedRookKeepsake) == [item])
    }
}
