import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Phone workout outcome inbox")
struct PhoneOutcomeInboxTests {
    @Test("A reconfigured inbox rejects an old list completion")
    func scopeChangeRejectsLateListCompletion() async throws {
        let outcome = try phoneOutcomeFixture()
        let oldAPI = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let newAPI = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        await oldAPI.holdNextList()
        let inbox = PhoneOutcomeInbox(clientProvider: { oldAPI })
        let pending = Task { await inbox.refresh(evaluateLaunchRule: true) }
        await oldAPI.waitForListRequest()
        inbox.configure(clientProvider: { newAPI })
        await inbox.refresh()
        await oldAPI.releaseList()
        await pending.value
        #expect(inbox.outcomes.isEmpty)
        #expect(inbox.presentedDetail == nil)
        #expect(inbox.unseenCount == 0)
        #expect(!inbox.isLoading)
    }

    @Test("A cancelled exact fetch never presents its late canonical result")
    func cancelledWorkCannotPublishOrAcknowledge() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 0), outcomes: [outcome.id: outcome]
        )
        await api.holdNextOutcome()
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        let pending = Task {
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        }
        await api.waitForOutcomeRequest()
        pending.cancel()
        await api.releaseOutcome()
        await pending.value
        #expect(inbox.banner == nil)
        #expect(inbox.presentedDetail == nil)
        #expect(await api.markedEventIDs().isEmpty)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        #expect(inbox.banner == .canonical(outcome))
        #expect(await api.outcomeRequestCount() == 2)
    }

    @Test("A changed dynamic identity rejects late success and failure")
    func scopeChangeRejectsLateExactCompletion() async throws {
        for fails in [false, true] {
            let outcome = try phoneOutcomeFixture()
            let api = PhoneOutcomeAPIFake(
                unseen: try phoneOutcomeList([], unseenCount: 0),
                outcomes: [outcome.id: outcome],
                outcomeErrors: fails ? [outcome.id: .transport] : [:]
            )
            var identity = PhoneOutcomeConnectionIdentity(readScope: "old", configurationVersion: 0)
            let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { identity })
            await api.holdNextOutcome()
            let pending = Task {
                await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
            }
            await api.waitForOutcomeRequest()
            identity = .init(readScope: "new", configurationVersion: 1)
            inbox.connectionDidChange(identity)
            await api.releaseOutcome()
            await pending.value
            #expect(inbox.banner == nil)
            #expect(inbox.presentedDetail == nil)
            #expect(inbox.errorMessage == nil)
        }
    }

    @Test("Reduce Motion exposes the final factual phase immediately")
    func reduceMotionRevealPolicy() {
        #expect(PhoneOutcomeRevealPolicy.displayedPhase(
            storedPhase: 0,
            reduceMotion: true
        ) == PhoneOutcomeRevealPolicy.finalPhase)
        #expect(PhoneOutcomeRevealPolicy.displayedPhase(
            storedPhase: 2,
            reduceMotion: false
        ) == 2)
    }

    @Test("Unseen counts choose one, short queue, and inbox presentation")
    func presentationRules() {
        #expect(PhoneOutcomeInbox.launchRule(for: 0) == .none)
        #expect(PhoneOutcomeInbox.launchRule(for: 1) == .presentOnlyOutcome)
        #expect(PhoneOutcomeInbox.launchRule(for: 2) == .waiting(count: 2))
        #expect(PhoneOutcomeInbox.launchRule(for: 3) == .waiting(count: 3))
        #expect(PhoneOutcomeInbox.launchRule(for: 4) == .openInbox(count: 4))
        #expect(PhoneOutcomeInbox.launchRule(for: 101) == .openInbox(count: 101))
    }

    @Test("Server order remains oldest-first and a sole outcome opens")
    func unseenOrderingAndSinglePresentation() async throws {
        let first = try phoneOutcomeFixture(
            id: phoneEventID(1),
            finalizedAt: Date(timeIntervalSince1970: 109)
        )
        let second = try phoneOutcomeFixture(
            id: phoneEventID(2),
            finalizedAt: Date(timeIntervalSince1970: 110)
        )
        let multipleAPI = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([first, second], unseenCount: 2)
        )
        let multiple = PhoneOutcomeInbox(clientProvider: { multipleAPI })
        await multiple.refresh(evaluateLaunchRule: true)

        #expect(multiple.outcomes.map(\.id) == [first.id, second.id])
        #expect(multiple.launchRule == .waiting(count: 2))
        #expect(multiple.presentedDetail == nil)

        let oneAPI = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([first], unseenCount: 1)
        )
        let one = PhoneOutcomeInbox(clientProvider: { oneAPI })
        await one.refresh(evaluateLaunchRule: true)
        #expect(one.presentedDetail == .canonical(first))
    }

    @Test("Four or more outcomes open the durable inbox without a reveal chain")
    func largeQueueOpensInbox() async throws {
        let outcomes = try (1...4).map {
            try phoneOutcomeFixture(
                id: phoneEventID($0),
                finalizedAt: Date(timeIntervalSince1970: 108 + Double($0))
            )
        }
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList(outcomes, unseenCount: 7)
        )
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)

        #expect(inbox.launchRule == .openInbox(count: 7))
        #expect(inbox.isShowingInbox)
        #expect(inbox.presentedDetail == nil)
        #expect(inbox.hasMore)
    }

    @Test("Foreground delivery suppresses duplicates and acknowledges only after render")
    func oneForegroundBannerAndDeferredReceipt() async throws {
        let presentation = WorkoutOutcomePresentationPayload(
            contentVersion: 37,
            category: .levelUp,
            categoryIdentifier: .levelUp,
            title: "A server-authored title!?",
            body: "Arbitrary frozen body: 3 → 7; exact punctuation.",
            iconToken: .skill(.chest),
            actionIdentifier: .viewLevels,
            actionTitle: "Inspect exact gains",
            route: .workoutOutcome
        )
        let outcome = try phoneOutcomeFixture(presentation: presentation)
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([outcome], unseenCount: 1),
            outcomes: [outcome.id: outcome]
        )
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        let payload = phonePushPayload(
            eventID: outcome.id,
            title: "Delivered title",
            body: "Delivered body"
        )

        await inbox.handle(userInfo: payload, origin: .foreground)
        await inbox.handle(userInfo: payload, origin: .foreground)

        #expect(inbox.banner == .canonical(outcome))
        #expect(await api.outcomeRequestCount() == 1)
        #expect(await api.markedEventIDs() == [])
        guard case .canonical(let rendered)? = inbox.banner else {
            Issue.record("Expected canonical banner")
            return
        }
        #expect(rendered.presentation == presentation)
        #expect(rendered.presentation.title == "A server-authored title!?")
        #expect(rendered.presentation.actionTitle == "Inspect exact gains")

        await inbox.didRenderCanonical(rendered)
        await inbox.didRenderCanonical(rendered)
        #expect(await api.markedEventIDs() == [outcome.id])
    }

    @Test("Malformed routes fall back to inbox without trusting alert text")
    func malformedRouteFallback() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomes: [outcome.id: outcome]
        )
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        var payload = phonePushPayload(
            eventID: outcome.id,
            title: "Claimed level 99",
            body: "Claimed loot"
        )
        payload["route"] = "invented_route"

        await inbox.handle(userInfo: payload, origin: .response)

        #expect(inbox.isShowingInbox)
        #expect(inbox.presentedDetail == nil)
        #expect(await api.outcomeRequestCount() == 0)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("Failed fetch shows only the bounded delivered envelope and remains unseen")
    func failedFetchUsesNonAuthoritativeEnvelope() async throws {
        let id = phoneEventID(11)
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 1),
            outcomeErrors: [id: .transport]
        )
        let receivedAt = Date(timeIntervalSince1970: 500)
        let envelopeStore = CachedNotificationEnvelopeStore(now: { receivedAt })
        let inbox = PhoneOutcomeInbox(
            clientProvider: { api },
            envelopeStore: envelopeStore
        )
        let longTitle = String(repeating: "T", count: 200)
        let longBody = String(repeating: "B", count: 700)

        await inbox.handle(
            userInfo: phonePushPayload(
                eventID: id,
                title: longTitle,
                body: longBody
            ),
            origin: .response,
            receivedAt: receivedAt
        )

        guard case .connectionRequired(let routedID, let envelope)? =
                inbox.presentedDetail else {
            Issue.record("Expected connection fallback")
            return
        }
        #expect(routedID == id)
        #expect(envelope?.title.utf8.count == 128)
        #expect(envelope?.body.utf8.count == 512)
        #expect(await api.markedEventIDs().isEmpty)
        #expect(inbox.unseenCount == 0)
    }

    @Test("An explicit tap opens an already-seen event without another receipt")
    func explicitAlreadySeenTap() async throws {
        let seen = try phoneOutcomeFixture(
            seenAt: Date(timeIntervalSince1970: 900)
        )
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomes: [seen.id: seen]
        )
        let inbox = PhoneOutcomeInbox(clientProvider: { api })

        await inbox.handle(
            userInfo: phonePushPayload(eventID: seen.id),
            origin: .response
        )
        #expect(inbox.presentedDetail == .canonical(seen))
        await inbox.didRenderCanonical(seen)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("Unknown exact events show an unavailable route into Adventure Log")
    func unknownEvent() async throws {
        let id = phoneEventID(12)
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomeErrors: [id: .notFound]
        )
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(
            userInfo: phonePushPayload(eventID: id),
            origin: .response
        )
        guard case .unavailable(let routedID, _)? = inbox.presentedDetail else {
            Issue.record("Expected unavailable outcome")
            return
        }
        #expect(routedID == id)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("Alert envelope cache is process-only, capped, expiring, and discarded")
    func boundedEnvelopeCache() {
        var clock = Date(timeIntervalSince1970: 1_000)
        let store = CachedNotificationEnvelopeStore(now: { clock })
        for index in 0...20 {
            store.capture(.init(
                eventID: phoneEventID(index),
                title: "Title \(index)",
                body: "Body \(index)",
                receivedAt: clock.addingTimeInterval(Double(index))
            ))
        }
        #expect(store.count == 20)
        #expect(store.envelope(for: phoneEventID(0)) == nil)
        #expect(store.envelope(for: phoneEventID(20))?.body == "Body 20")

        store.discard(eventID: phoneEventID(20))
        #expect(store.envelope(for: phoneEventID(20)) == nil)

        clock = clock.addingTimeInterval(CachedNotificationEnvelopeStore.lifetime + 22)
        #expect(store.count == 0)
    }
}

actor PhoneOutcomeAPIFake: PhoneWorkoutOutcomeAPI {
    struct RegistrationCall: Sendable, Equatable {
        let token: Data
        let expectedRevision: Int?
        let environment: NotificationPushEnvironment
    }

    struct DisableCall: Sendable, Equatable {
        let token: Data
        let expectedRevision: Int
    }

    private var unseen: WorkoutOutcomeListPayload
    private var outcomes: [String: WorkoutOutcomePayload]
    private var outcomeErrors: [String: WorkoutOutcomeClientError]
    private var outcomeRequests = 0
    private var holdList = false
    private var holdOutcome = false
    private var listRelease: CheckedContinuation<Void, Never>?
    private var outcomeRelease: CheckedContinuation<Void, Never>?
    private var listWaiter: CheckedContinuation<Void, Never>?
    private var outcomeWaiter: CheckedContinuation<Void, Never>?
    private var marked: [String] = []
    private var registrationRequests: [RegistrationCall] = []
    private var disableRequests: [DisableCall] = []
    private var registerFailuresRemaining = 0
    private var preferencePayload = NotificationPreferencesPayload(
        revision: 1,
        preferences: .defaults
    )
    private var nextPreferenceConflict: NotificationPreferencesPayload?

    init(
        unseen: WorkoutOutcomeListPayload,
        outcomes: [String: WorkoutOutcomePayload] = [:],
        outcomeErrors: [String: WorkoutOutcomeClientError] = [:]
    ) {
        self.unseen = unseen
        self.outcomes = outcomes
        self.outcomeErrors = outcomeErrors
    }

    func holdNextList() { holdList = true }
    func holdNextOutcome() { holdOutcome = true }
    func waitForListRequest() async {
        if listRelease != nil { return }
        await withCheckedContinuation { listWaiter = $0 }
    }
    func waitForOutcomeRequest() async {
        if outcomeRelease != nil { return }
        await withCheckedContinuation { outcomeWaiter = $0 }
    }
    func releaseList() { listRelease?.resume(); listRelease = nil }
    func releaseOutcome() { outcomeRelease?.resume(); outcomeRelease = nil }
    func unseenOutcomes(limit: Int) async -> WorkoutOutcomeListPayload {
        let response = unseen
        if holdList {
            holdList = false
            await withCheckedContinuation { continuation in
                listRelease = continuation
                listWaiter?.resume()
                listWaiter = nil
            }
        }
        return response
    }

    func outcome(eventID: String) async throws -> WorkoutOutcomePayload {
        outcomeRequests += 1
        if holdOutcome {
            holdOutcome = false
            await withCheckedContinuation { continuation in
                outcomeRelease = continuation
                outcomeWaiter?.resume()
                outcomeWaiter = nil
            }
        }
        if let error = outcomeErrors[eventID] { throw error }
        guard let outcome = outcomes[eventID] else {
            throw WorkoutOutcomeClientError.notFound
        }
        return outcome
    }

    func markSeen(eventID: String) throws -> WorkoutOutcomePayload {
        marked.append(eventID)
        guard let outcome = outcomes[eventID] else {
            throw WorkoutOutcomeClientError.notFound
        }
        return phoneOutcomeCopy(
            outcome,
            seenAt: Date(timeIntervalSince1970: 2_000)
        )
    }

    func notificationPreferences() -> NotificationPreferencesPayload {
        preferencePayload
    }

    func replaceNotificationPreferences(
        _ preferences: NotificationPreferenceSet,
        expectedRevision: Int
    ) -> NotificationPreferenceReplacementResult {
        if let conflict = nextPreferenceConflict {
            nextPreferenceConflict = nil
            preferencePayload = conflict
            return .conflict(current: conflict)
        }
        let updated = NotificationPreferencesPayload(
            revision: expectedRevision + 1,
            preferences: preferences
        )
        preferencePayload = updated
        return .updated(updated)
    }

    func registerPush(
        installationID: String,
        platform: NotificationPushPlatform,
        environment: NotificationPushEnvironment,
        token: Data,
        expectedRevision: Int?,
        appVersion: String
    ) throws -> DevicePushRegistrationResult {
        registrationRequests.append(.init(
            token: token,
            expectedRevision: expectedRevision,
            environment: environment
        ))
        if registerFailuresRemaining > 0 {
            registerFailuresRemaining -= 1
            throw WorkoutOutcomeClientError.transport
        }
        return .updated(try phoneRegistrationPayload(
            installationID: installationID,
            platform: platform,
            environment: environment,
            revision: (expectedRevision ?? 0) + 1,
            enabled: true,
            appVersion: appVersion
        ))
    }

    func disablePush(
        installationID: String,
        platform: NotificationPushPlatform,
        token: Data,
        expectedRevision: Int
    ) -> DevicePushDisableResult {
        disableRequests.append(.init(
            token: token,
            expectedRevision: expectedRevision
        ))
        return .disabled
    }

    func setRegisterFailures(_ count: Int) {
        registerFailuresRemaining = count
    }

    func setPreferenceConflict(_ payload: NotificationPreferencesPayload) {
        nextPreferenceConflict = payload
    }

    func outcomeRequestCount() -> Int { outcomeRequests }
    func markedEventIDs() -> [String] { marked }
    func registrationCalls() -> [RegistrationCall] { registrationRequests }
    func disableCalls() -> [DisableCall] { disableRequests }
}

func phoneEventID(_ index: Int) -> String {
    "evt_" + String(format: "%032llx", Int64(index))
}

func phoneOutcomeFixture(
    id: String = phoneEventID(1),
    finalizedAt: Date = Date(timeIntervalSince1970: 109),
    presentation: WorkoutOutcomePresentationPayload = .init(
        contentVersion: 1,
        category: .levelUp,
        categoryIdentifier: .levelUp,
        title: "4 levels gained!",
        body: "Chest 1 → 4 · Triceps 1 → 2 · +497 XP.",
        iconToken: .skill(.chest),
        actionIdentifier: .viewLevels,
        actionTitle: "View levels",
        route: .workoutOutcome
    ),
    seenAt: Date? = nil
) throws -> WorkoutOutcomePayload {
    try WorkoutOutcomePayload(
        id: id,
        source: .hevy,
        sourceWorkoutID: "workout-1",
        workoutID: "workout-1",
        workoutTitle: "Bench Day",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: finalizedAt,
        energyXP: .init(
            status: .applied,
            tier: .freshLegs,
            multiplierNumerator: 11,
            multiplierDenominator: 10
        ),
        totalXP: 497.5621736206198,
        totalLevelBefore: 15,
        totalLevelAfter: 19,
        skillAwards: [
            .init(
                skill: .chest,
                xpAwarded: 374.10689745911264,
                totalXPBefore: 0,
                totalXPAfter: 374.10689745911264,
                levelBefore: 1,
                levelAfter: 4
            ),
            .init(
                skill: .triceps,
                xpAwarded: 123.45527616150717,
                totalXPBefore: 0,
                totalXPAfter: 123.45527616150717,
                levelBefore: 1,
                levelAfter: 2
            )
        ],
        reward: nil,
        presentation: presentation,
        seenAt: seenAt
    ).validated()
}

func phoneOutcomeCopy(
    _ outcome: WorkoutOutcomePayload,
    seenAt: Date?
) -> WorkoutOutcomePayload {
    WorkoutOutcomePayload(
        schemaVersion: outcome.schemaVersion,
        id: outcome.id,
        source: outcome.source,
        sourceWorkoutID: outcome.sourceWorkoutID,
        workoutID: outcome.workoutID,
        workoutTitle: outcome.workoutTitle,
        occurredAt: outcome.occurredAt,
        finalizedAt: outcome.finalizedAt,
        energyXP: outcome.energyXP,
        totalXP: outcome.totalXP,
        totalLevelBefore: outcome.totalLevelBefore,
        totalLevelAfter: outcome.totalLevelAfter,
        skillAwards: outcome.skillAwards,
        reward: outcome.reward,
        presentation: outcome.presentation,
        seenAt: seenAt
    )
}

func phoneOutcomeList(
    _ outcomes: [WorkoutOutcomePayload],
    unseenCount: Int
) throws -> WorkoutOutcomeListPayload {
    struct Wire: Encodable {
        let schemaVersion: Int
        let outcomes: [WorkoutOutcomePayload]
        let unseenCount: Int
        let hasMore: Bool
    }
    return try APIJSONCoding.decode(
        WorkoutOutcomeListPayload.self,
        from: APIJSONCoding.encode(Wire(
            schemaVersion: 1,
            outcomes: outcomes,
            unseenCount: unseenCount,
            hasMore: unseenCount > outcomes.count
        ))
    )
}

func phonePushPayload(
    eventID: String,
    title: String = "Level up!",
    body: String = "Chest reached level 4."
) -> [AnyHashable: Any] {
    [
        "schema_version": 1,
        "event_id": eventID,
        "route": "workout_outcome",
        "aps": ["alert": ["title": title, "body": body]]
    ]
}

private func phoneRegistrationPayload(
    installationID: String,
    platform: NotificationPushPlatform,
    environment: NotificationPushEnvironment,
    revision: Int,
    enabled: Bool,
    appVersion: String
) throws -> DevicePushRegistrationPayload {
    let object: [String: Any] = [
        "schemaVersion": 1,
        "installationID": installationID,
        "platform": platform.rawValue,
        "environment": environment.rawValue,
        "topic": platform.topic,
        "revision": revision,
        "enabled": enabled,
        "appVersion": appVersion
    ]
    return try APIJSONCoding.decode(
        DevicePushRegistrationPayload.self,
        from: JSONSerialization.data(withJSONObject: object)
    )
}
