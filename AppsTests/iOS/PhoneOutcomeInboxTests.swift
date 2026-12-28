import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Phone workout outcome inbox")
struct PhoneOutcomeInboxTests {
    @Test("Workout lookup retains a seen canonical receipt without deriving an ID or making another request")
    func workoutLookupRetainsSeenCanonicalReceipt() async throws {
        let outcome = try phoneOutcomeFixture(seenAt: Date(timeIntervalSince1970: 2_000))
        let workoutID = try #require(outcome.workoutID)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        #expect(inbox.canonicalWorkout(for: workoutID, connection: .isolated) == nil)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        inbox.presentedDetail = nil
        #expect(inbox.items.isEmpty)
        #expect(inbox.canonicalWorkout(for: workoutID, connection: .isolated) == outcome)
        #expect(inbox.canonicalWorkout(for: "absent-workout", connection: .isolated) == nil)
        #expect(inbox.canonicalWorkout(for: workoutID,
            connection: .init(readScope: "different-account", configurationVersion: 0)) == nil)
        inbox.open(outcome, identity: inbox.presentationIdentity)
        #expect(inbox.presentedDetail == .canonical(outcome))
        #expect(await api.outcomeRequestCount() == 1)
        #expect(await api.listRequestCount() == 0)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("A Health result enters the inbox like a Hevy workout")
    func healthResultEntersInbox() async throws {
        let identity = PhoneOutcomeConnectionIdentity(readScope: "health", configurationVersion: 0)
        let derivedID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        let base = try phoneOutcomeFixture()
        let outcome = try WorkoutOutcomePayload(
            schemaVersion: base.schemaVersion,
            id: base.id,
            source: .healthKit,
            sourceWorkoutID: derivedID,
            workoutID: derivedID,
            workoutTitle: "Mindful minutes",
            occurredAt: base.occurredAt,
            finalizedAt: base.finalizedAt,
            energyXP: base.energyXP,
            totalXP: base.totalXP,
            totalLevelBefore: base.totalLevelBefore,
            totalLevelAfter: base.totalLevelAfter,
            skillAwards: base.skillAwards,
            reward: base.reward,
            presentation: base.presentation,
            seenAt: base.seenAt,
            progression: base.progression,
            kinetics: base.kinetics
        ).validated()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { identity })

        await inbox.refresh()

        #expect(inbox.canonicalWorkout(for: derivedID, connection: identity) == outcome)
        #expect(inbox.items.compactMap(\.workoutOutcome) == [outcome])
    }

    @Test("Workout result actions reject replaced scope and generation even before inbox invalidation")
    func workoutResultActionRejectsRetiredIdentity() async throws {
        for changesReadScope in [false, true] {
            let outcome = try phoneOutcomeFixture()
            let workoutID = try #require(outcome.workoutID)
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
            var identity = PhoneOutcomeConnectionIdentity(readScope: "original", configurationVersion: 0)
            let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { identity })
            await inbox.refresh()
            let captured = inbox.presentationIdentity
            let selected = try #require(inbox.canonicalWorkout(for: workoutID, connection: identity))
            identity = .init(readScope: changesReadScope ? "replacement" : "original", configurationVersion: 1)
            // Settings can publish before the inbox's observer runs.
            #expect(inbox.canonicalWorkout(for: workoutID, connection: identity) == nil)
            inbox.open(selected, identity: captured)
            #expect(inbox.presentedDetail == nil)
            inbox.connectionDidChange(identity)
            await inbox.refresh()
            #expect(inbox.canonicalWorkout(for: workoutID, connection: identity) == outcome)
            // Reconfiguration re-arms launch presentation for the current
            // receipt. Close that legitimate presentation before the probe.
            inbox.presentedDetail = nil
            inbox.open(selected, identity: captured)
            #expect(inbox.presentedDetail == nil, "Equal payload bytes cannot revive a retired action.")
            inbox.open(outcome, identity: inbox.presentationIdentity)
            #expect(inbox.presentedDetail == .canonical(outcome))
            #expect(await api.markedEventIDs().isEmpty, "Opening is not the factual render boundary.")
        }
    }

    @Test("A correction cannot stand in for a workout receipt and ambiguous records do not select an arbitrary ID")
    func workoutLookupRequiresUniqueWorkoutKind() async throws {
        let workout = try phoneOutcomeFixture()
        let workoutID = try #require(workout.workoutID)
        let correction = try phoneCorrectionFixture()
        let server = MixedInboxHTTPServer(items: [.correction(correction)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.refresh()
        #expect(inbox.canonicalWorkout(for: correction.sourceWorkoutID ?? workoutID,
            connection: .isolated) == nil)
        // The wire contract orders the mixed page by finalization, then ID.
        await server.setItems([.outcome(workout), .correction(correction)])
        await inbox.refresh()
        #expect(inbox.errorMessage == nil)
        #expect(inbox.canonicalWorkout(for: workoutID, connection: .isolated) == workout)
        let duplicate = try phoneOutcomeFixture(id: phoneEventID(999))
        #expect(duplicate.id != workout.id)
        #expect(try #require(duplicate.workoutID) == workoutID)
        await server.setItems([.outcome(workout), .outcome(duplicate)])
        await inbox.refresh()
        #expect(inbox.errorMessage == nil)
        #expect(inbox.canonicalWorkout(for: workoutID, connection: .isolated) == nil)
        #expect(await server.acknowledgedIDs().isEmpty)
    }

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

    @Test("A later refresh replaces a cancelled list owner before its late success or error")
    func cancelledListOwnerCannotLoseLaterRefresh() async throws {
        for oldFails in [false, true] {
            let old = try phoneOutcomeFixture(id: phoneEventID(1))
            let current = try phoneOutcomeFixture(id: phoneEventID(2))
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([old], unseenCount: 1))
            await api.setListFailures(oldFails ? 1 : 0)
            await api.holdNextList()
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            let first = Task { await inbox.refresh(evaluateLaunchRule: true) }
            await api.waitForListRequest()
            first.cancel()
            await api.setUnseen(try phoneOutcomeList([current], unseenCount: 1))
            await inbox.refresh()
            #expect(await api.listRequestCount() == 2)
            #expect(inbox.outcomes == [current])
            await api.releaseList()
            await first.value
            #expect(inbox.outcomes == [current])
            #expect(inbox.presentedDetail == .canonical(current))
            #expect(inbox.canonicalRevision == 1)
            #expect(inbox.errorMessage == nil)
            #expect(!inbox.isLoading)
        }
    }

    @Test("Cancelled list cleanup cannot clear the replacement request's loading marker")
    func cancelledListCleanupCannotRetireReplacement() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await api.holdNextList()
        let first = Task { await inbox.refresh() }
        await api.waitForListRequest()
        first.cancel()
        let signal = AsyncStream.makeStream(of: Void.self)
        await api.setListStarted { count in
            if count == 2 { signal.continuation.yield(()) }
        }
        await api.holdNextList()
        let replacement = Task {
            await inbox.refresh()
            // The broken coalescing path returns without starting request two;
            // release the test observer in that case too, so red never hangs.
            signal.continuation.yield(())
        }
        var events = signal.stream.makeAsyncIterator()
        await events.next()
        #expect(await api.listRequestCount() == 2)
        await api.releaseList()
        await first.value
        #expect(inbox.isLoading)
        #expect(inbox.errorMessage == nil)
        await api.releaseList()
        await replacement.value
        signal.continuation.finish()
        #expect(inbox.outcomes == [outcome])
        #expect(!inbox.isLoading)
    }

    @Test("A refresh queued before its original caller is cancelled keeps its live intent")
    func joinedListRefreshSurvivesOriginalCancellation() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await api.holdNextList()
        let first = Task { await inbox.refresh(evaluateLaunchRule: true) }
        await api.waitForListRequest()
        await inbox.refresh()
        first.cancel()
        await api.releaseList()
        await first.value
        #expect(await api.listRequestCount() == 2)
        #expect(inbox.outcomes == [outcome])
        #expect(inbox.presentedDetail == .canonical(outcome))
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

    @Test("A cancelled factual render task cannot persist or send a seen receipt")
    func cancelledRenderCannotAcknowledge() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let store = MemoryPhoneOutcomeReceiptPersistence()
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, receiptPersistence: store)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        let rendered = PhoneRenderedOutcome(outcome: outcome, identity: inbox.presentationIdentity)
        let task = Task { await inbox.didRenderCanonical(rendered) }
        task.cancel()
        await task.value
        #expect(await api.markedEventIDs().isEmpty)
        #expect(store.load(scope: "isolated").isEmpty)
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

    @Test("A failed seen receipt retries on refresh without remounting its banner")
    func receiptRetriesWithoutRemount() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([outcome], unseenCount: 1), outcomes: [outcome.id: outcome]
        )
        await api.setSeenFailures(1)
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        await inbox.renderCanonicalForTest(outcome)
        inbox.dismissBanner(eventID: outcome.id)
        await inbox.refresh()
        #expect(await api.markedEventIDs() == [outcome.id, outcome.id])
        #expect(inbox.outcomes.isEmpty)
        #expect(inbox.banner == nil)
    }

    @Test("A missing client at render does not poison later acknowledgement")
    func missingClientRemainsRetryable() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([outcome], unseenCount: 1), outcomes: [outcome.id: outcome]
        )
        var connected = true
        let inbox = PhoneOutcomeInbox(clientProvider: { connected ? api : nil })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        connected = false
        await inbox.renderCanonicalForTest(outcome)
        inbox.dismissBanner(eventID: outcome.id)
        connected = true
        await inbox.refresh()
        #expect(await api.markedEventIDs() == [outcome.id])
        #expect(inbox.outcomes.isEmpty)
    }

    @Test("A list read started before render cannot resurrect the seen row")
    func staleListCannotResurrectRenderedEvent() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([outcome], unseenCount: 1), outcomes: [outcome.id: outcome]
        )
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        await api.holdNextList()
        let pending = Task { await inbox.refresh() }
        await api.waitForListRequest()
        await inbox.renderCanonicalForTest(outcome)
        await api.releaseList()
        await pending.value
        #expect(inbox.outcomes.isEmpty)
        #expect(inbox.unseenCount == 0)
    }

    @Test("Two foreground arrivals retain the first banner until it is dismissed")
    func twoArrivalsQueueWithoutOverwriting() async throws {
        let first = try phoneOutcomeFixture(id: phoneEventID(1))
        let second = try phoneOutcomeFixture(id: phoneEventID(2), finalizedAt: Date(timeIntervalSince1970: 110))
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomes: [first.id: first, second.id: second]
        )
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
        await inbox.handle(userInfo: phonePushPayload(eventID: second.id), origin: .foreground)
        #expect(inbox.banner == .canonical(first))
        #expect(await api.markedEventIDs().isEmpty)
        inbox.dismissBanner(eventID: first.id)
        #expect(inbox.banner == .canonical(second))
    }

    @Test("A foreground refresh discovers a missed push and displays its stored result")
    func refreshDiscoversForegroundOutcome() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)
        await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
        await inbox.refresh()
        #expect(inbox.banner == .canonical(outcome))
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("An Apple Health result that arrives a day late waits unread in the inbox, without a banner")
    func lateHealthResultWaitsWithoutABanner() async throws {
        func result(_ index: Int, secondsLate: TimeInterval, source: WorkoutOutcomeSource = .healthKit) throws -> WorkoutOutcomePayload {
            let result = try phoneOutcomeFixture(id: phoneEventID(index),
                finalizedAt: Date(timeIntervalSince1970: 100 + secondsLate), source: source)
            #expect(result.finalizedAt.timeIntervalSince(result.occurredAt) == secondsLate)
            return result
        }
        let late = try [result(1, secondsLate: 86_400), result(2, secondsLate: 6_912_000)]
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)
        await api.setUnseen(try phoneOutcomeList(late, unseenCount: 2))
        await inbox.refresh()
        #expect(inbox.banner == nil)
        #expect(inbox.outcomes == late)
        #expect(inbox.unreadNotificationCount == 2)

        // One that comes the same day is announced, and so is any Hevy workout.
        let prompt = try result(3, secondsLate: 86_399), hevy = try result(4, secondsLate: 6_912_001, source: .hevy)
        await api.setUnseen(try phoneOutcomeList([prompt] + late + [hevy], unseenCount: 4))
        await inbox.refresh()
        #expect(inbox.banner == .canonical(prompt))
        inbox.dismissBanner(eventID: prompt.id)
        #expect(inbox.banner == .canonical(hevy))
        inbox.dismissBanner(eventID: hevy.id)
        #expect(inbox.banner == nil)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("Old results waiting at launch do not silence today's")
    func lateBacklogDoesNotSilenceTodaysResult() async throws {
        let late = try (1...4).map {
            try phoneOutcomeFixture(id: phoneEventID($0), finalizedAt: Date(timeIntervalSince1970: 6_912_100 + Double($0)),
                                    source: .healthKit)
        }
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList(late, unseenCount: 4))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)
        #expect(inbox.launchRule == .openInbox(count: 4))
        inbox.isShowingInbox = false
        #expect(inbox.banner == nil)

        let today = try phoneOutcomeFixture(id: phoneEventID(5), finalizedAt: Date(timeIntervalSince1970: 6_912_200))
        await api.setUnseen(try phoneOutcomeList(late + [today], unseenCount: 5))
        await inbox.refresh()
        #expect(inbox.banner == .canonical(today))
        #expect(inbox.outcomes == late + [today])
    }

    @Test("Launch intent survives a failed first read and a plain retry")
    func launchRulesSurviveInitialFailure() async throws {
        for count in [0, 1, 2, 3, 4] {
            let entries = try (0..<count).map { try phoneOutcomeFixture(id: phoneEventID($0 + 1)) }
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList(entries, unseenCount: count))
            await api.setListFailures(1)
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            await inbox.refresh(evaluateLaunchRule: true)
            #expect(inbox.presentedDetail == nil)
            await inbox.refresh()
            if count == 1 {
                #expect(inbox.presentedDetail?.id == entries[0].id)
            } else {
                #expect(inbox.launchRule == PhoneOutcomeInbox.launchRule(for: count))
                #expect(inbox.isShowingInbox == (count >= 4))
            }
        }
    }

    @Test("A connection change leaves an existing result waiting rather than opening it")
    func scopeResetRearmsLaunchWithoutRootFlag() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        var identity = PhoneOutcomeConnectionIdentity(readScope: "before", configurationVersion: 0)
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { identity })
        await inbox.refresh(evaluateLaunchRule: true)
        await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
        identity = .init(readScope: "after", configurationVersion: 1)
        inbox.connectionDidChange(identity)
        await inbox.refresh()
        #expect(inbox.presentedDetail == nil)
        #expect(inbox.launchRule == .waiting(count: 1))
        #expect(!inbox.isShowingInbox)
    }

    @Test("Connecting with twenty unseen results shows a waiting count without opening the inbox")
    func connectionBacklogWaitsForThePlayer() async throws {
        let entries = try (1...20).map { try phoneOutcomeFixture(id: phoneEventID($0)) }
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        var identity = PhoneOutcomeConnectionIdentity(readScope: "before", configurationVersion: 0)
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { identity })
        await inbox.refresh(evaluateLaunchRule: true)
        await api.setUnseen(try phoneOutcomeList(entries, unseenCount: 20))
        identity = .init(readScope: "after", configurationVersion: 1)
        inbox.connectionDidChange(identity)
        await inbox.refresh(evaluateLaunchRule: true)

        #expect(inbox.launchRule == .waiting(count: 20))
        #expect(!inbox.isShowingInbox)
        #expect(inbox.presentedDetail == nil)
        #expect(inbox.banner == nil)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("Push and poll share a canonical identity in either completion order")
    func pushAndPollShareEventIdentity() async throws {
        for pushFirst in [true, false] {
            let outcome = try phoneOutcomeFixture()
            let api = PhoneOutcomeAPIFake(
                unseen: try phoneOutcomeList([outcome], unseenCount: 1), outcomes: [outcome.id: outcome]
            )
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            if pushFirst {
                await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
                await inbox.refresh()
            } else {
                await inbox.refresh()
                await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
            }
            #expect(inbox.canonicalRevision == 1)
            #expect(inbox.banner == .canonical(outcome))
            inbox.dismissBanner(eventID: outcome.id)
            #expect(inbox.banner == nil)
            await inbox.refresh()
            #expect(inbox.banner == nil)
            #expect(inbox.canonicalRevision == 1)
        }
    }

    @Test("A response joins an in-flight foreground fetch and opens its exact result")
    func responseIntentSurvivesInFlightForegroundFetch() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 0), outcomes: [outcome.id: outcome]
        )
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await api.holdNextOutcome()
        let first = Task {
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        }
        await api.waitForOutcomeRequest()
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        await api.releaseOutcome()
        await first.value
        #expect(await api.outcomeRequestCount() == 1)
        #expect(inbox.presentedDetail == .canonical(outcome))
        #expect(inbox.banner == nil)
    }

    @Test("Canonical arrivals wait behind both detail and inbox presentations")
    func arrivalsWaitBehindDetailAndInbox() async throws {
        for showsInbox in [true, false] {
            let first = try phoneOutcomeFixture(id: phoneEventID(1))
            let second = try phoneOutcomeFixture(id: phoneEventID(2))
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                         outcomes: [first.id: first, second.id: second])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
            if showsInbox { inbox.openInbox() } else { inbox.selectBanner() }
            await inbox.handle(userInfo: phonePushPayload(eventID: second.id), origin: .foreground)
            #expect(inbox.banner == nil)
            #expect(await api.markedEventIDs().isEmpty)
            if showsInbox { inbox.isShowingInbox = false } else { inbox.presentedDetail = nil }
            #expect(inbox.banner?.id == (showsInbox ? first.id : second.id))
        }
    }

    @Test("Failed foreground envelopes can recover through the next canonical read")
    func fallbackRemainsNonAuthoritativeAndRetryable() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome], outcomeErrors: [outcome.id: .transport])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        #expect(inbox.canonicalRevision == 0)
        #expect(await api.markedEventIDs().isEmpty)
        await api.setOutcomeError(nil, eventID: outcome.id)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        #expect(inbox.banner == .canonical(outcome))
        #expect(inbox.canonicalRevision == 1)
        #expect(await api.outcomeRequestCount() == 2)
    }

    @Test("Missing-client exact deliveries retain only their envelope and can recover")
    func missingClientExactDeliveryRemainsUnseenAndRetryable() async throws {
        for origin in [PhoneOutcomeDeliveryOrigin.foreground, .response] {
            let outcome = try phoneOutcomeFixture()
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                         outcomes: [outcome.id: outcome])
            let store = MemoryPhoneOutcomeReceiptPersistence()
            var connected = false
            let inbox = PhoneOutcomeInbox(clientProvider: { connected ? api : nil }, receiptPersistence: store)
            let payload = phonePushPayload(eventID: outcome.id, title: "Delivered title", body: "Delivered body")
            await inbox.handle(userInfo: payload, origin: origin)
            if origin == .foreground {
                guard case .connectionRequired(let eventID, let envelope)? = inbox.banner else {
                    Issue.record("Expected the bounded foreground envelope")
                    continue
                }
                #expect(eventID == outcome.id)
                #expect(envelope.title == "Delivered title" && envelope.body == "Delivered body")
            } else {
                guard case .connectionRequired(let eventID, let envelope)? = inbox.presentedDetail else {
                    Issue.record("Expected the noncanonical response detail")
                    continue
                }
                #expect(eventID == outcome.id)
                #expect(envelope?.title == "Delivered title" && envelope?.body == "Delivered body")
            }
            #expect(inbox.canonicalRevision == 0)
            #expect(inbox.outcomes.isEmpty)
            #expect(store.load(scope: "isolated").isEmpty)
            #expect(await api.outcomeRequestCount() == 0)
            #expect(await api.markedEventIDs().isEmpty)

            connected = true
            await inbox.handle(userInfo: payload, origin: origin)
            #expect(inbox.canonicalRevision == 1)
            #expect(origin == .foreground ? inbox.banner == .canonical(outcome)
                : inbox.presentedDetail == .canonical(outcome))
            #expect(await api.outcomeRequestCount() == 1)
            #expect(await api.markedEventIDs().isEmpty)
            await inbox.renderCanonicalForTest(outcome)
            #expect(await api.markedEventIDs() == [outcome.id])
        }
    }

    @Test("A silent quiet-hours wake-up that fails to fetch never opens a full-screen detail, unlike an alert delivery")
    func silentPushFetchFailureNeverOpensDetail() async throws {
        // Nit (review, 25 Sep): a `.silentBackground` delivery has no
        // `aps.alert`, so `PhoneNotificationMetadata.alertEnvelope` never
        // captures one for it, and its origin is always `.foreground` — a
        // `UNNotificationResponse` (`.response`) requires an actual tap,
        // which a silent push can never produce. Before the fix this fell
        // into the same "no envelope, nothing already presented" branch an
        // ordinary foreground alert failure reaches only when its own
        // envelope failed to capture, and surfaced a full "connection
        // required" screen the user never asked to open.
        let outcome = try phoneOutcomeFixture()
        let inbox = PhoneOutcomeInbox(clientProvider: { nil }, receiptPersistence: MemoryPhoneOutcomeReceiptPersistence())
        let silentPayload: [AnyHashable: Any] = [
            "schema_version": 1,
            "event_id": outcome.id,
            "route": "workout_outcome",
            "aps": ["category": "IRONROAD_LEVEL_UP_V1", "content-available": 1]
        ]

        await inbox.handle(userInfo: silentPayload, origin: .foreground)

        #expect(inbox.banner == nil)
        #expect(inbox.presentedDetail == nil)

        // An ordinary alert failing under the exact same conditions (no
        // client, nothing already presented) is unaffected and still opens
        // its detail screen — this nit narrows one specific gap, not the
        // general no-connection behaviour a real alert relies on.
        let alertPayload = phonePushPayload(eventID: outcome.id, title: "Delivered title", body: "Delivered body")
        let alertInbox = PhoneOutcomeInbox(clientProvider: { nil }, receiptPersistence: MemoryPhoneOutcomeReceiptPersistence())
        await alertInbox.handle(userInfo: alertPayload, origin: .response)
        guard case .connectionRequired? = alertInbox.presentedDetail else {
            Issue.record("Expected a tap on an undelivered alert to still open its detail")
            return
        }
    }

    @Test("Receipt intent exists durably before its request begins")
    func renderPersistsBeforeSeenRequest() async throws {
        let outcome = try phoneOutcomeFixture()
        let store = MemoryPhoneOutcomeReceiptPersistence()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, receiptPersistence: store)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        await api.holdNextSeen()
        let rendering = Task { await inbox.renderCanonicalForTest(outcome) }
        await api.waitForSeenRequest()
        #expect(store.load(scope: "isolated") == [outcome.id])
        await api.releaseSeen()
        await rendering.value
        #expect(store.load(scope: "isolated").isEmpty)
    }

    @Test("A receipt retries after process reconstruction without another render")
    func receiptRetriesWithoutRemountAndAcrossRestart() async throws {
        let outcome = try phoneOutcomeFixture()
        let store = MemoryPhoneOutcomeReceiptPersistence()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                                     outcomes: [outcome.id: outcome])
        await api.setSeenFailures(1)
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, receiptPersistence: store)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        await inbox.renderCanonicalForTest(outcome)
        let restored = PhoneOutcomeInbox(clientProvider: { api }, receiptPersistence: store)
        await restored.refresh(evaluateLaunchRule: true)
        #expect(await api.markedEventIDs() == [outcome.id, outcome.id])
        #expect(restored.banner == nil)
        #expect(restored.presentedDetail == nil)
        #expect(restored.receiptSyncMessage == nil)
        #expect(store.load(scope: "isolated").isEmpty)
    }

    @Test("Storage failures retain intent, avoid POST, and recover without remount")
    func missingClientOrStorageRemainsRetryable() async throws {
        for failsLoad in [false, true] {
            let outcome = try phoneOutcomeFixture()
            let store = FailingPhoneOutcomeReceiptPersistence()
            store.loadFails = failsLoad
            store.saveFails = !failsLoad
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                                         outcomes: [outcome.id: outcome])
            let inbox = PhoneOutcomeInbox(clientProvider: { api }, receiptPersistence: store)
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
            await inbox.renderCanonicalForTest(outcome)
            #expect(await api.markedEventIDs().isEmpty)
            #expect(inbox.receiptSyncMessage != nil)
            store.loadFails = false
            store.saveFails = false
            inbox.dismissBanner(eventID: outcome.id)
            await inbox.refresh()
            #expect(await api.markedEventIDs() == [outcome.id])
            #expect(inbox.receiptSyncMessage == nil)
        }
    }

    @Test("Lost responses and failed local retirement keep the same receipt retry key")
    func lostResponseAndRetirementFailureRetryIdempotently() async throws {
        for losesResponse in [true, false] {
            let outcome = try phoneOutcomeFixture()
            let store = FailingPhoneOutcomeReceiptPersistence()
            store.failRetirement = !losesResponse
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                                         outcomes: [outcome.id: outcome])
            await api.loseNextSeenResponse(losesResponse)
            let inbox = PhoneOutcomeInbox(clientProvider: { api }, receiptPersistence: store)
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
            await inbox.renderCanonicalForTest(outcome)
            #expect(store.documents["isolated"] == [outcome.id])
            #expect(inbox.receiptSyncMessage != nil)
            store.failRetirement = false
            await inbox.refresh()
            #expect(await api.markedEventIDs() == [outcome.id, outcome.id])
            #expect(store.documents["isolated"] == [])
            #expect(inbox.receiptSyncMessage == nil)
        }
    }

    @Test("Read success does not hide failed seen receipts")
    func receiptErrorsNeverPretendAcknowledged() async throws {
        for error in [WorkoutOutcomeClientError.unauthorised, .notFound, .transport, .malformedResponse] {
            let outcome = try phoneOutcomeFixture()
            let store = MemoryPhoneOutcomeReceiptPersistence()
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                                         outcomes: [outcome.id: outcome])
            await api.setSeenError(error)
            let inbox = PhoneOutcomeInbox(clientProvider: { api }, receiptPersistence: store)
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
            await inbox.renderCanonicalForTest(outcome)
            await inbox.refresh()
            #expect(inbox.errorMessage == nil)
            #expect(inbox.receiptSyncMessage != nil)
            #expect(store.load(scope: "isolated") == [outcome.id])
            #expect(inbox.outcomes.isEmpty)
        }
    }

    @Test("Old receipt completion never retires a different read scope's work")
    func scopeChangeRejectsLateReceiptCompletion() async throws {
        let outcome = try phoneOutcomeFixture()
        let store = MemoryPhoneOutcomeReceiptPersistence()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                                     outcomes: [outcome.id: outcome])
        var identity = PhoneOutcomeConnectionIdentity(readScope: "old", configurationVersion: 0)
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { identity }, receiptPersistence: store)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        await api.holdNextSeen()
        let render = Task { await inbox.renderCanonicalForTest(outcome) }
        await api.waitForSeenRequest()
        identity = .init(readScope: "new", configurationVersion: 1)
        inbox.connectionDidChange(identity)
        await api.releaseSeen()
        await render.value
        #expect(store.load(scope: "old") == [outcome.id])
        #expect(store.load(scope: "new").isEmpty)
        #expect(inbox.receiptSyncMessage == nil)
        #expect(inbox.presentedDetail == nil)
    }

    @Test("Notification-key rotation retains same-scope receipt work")
    func notificationKeyRotationPreservesPendingReceipts() async throws {
        let outcome = try phoneOutcomeFixture()
        let store = MemoryPhoneOutcomeReceiptPersistence()
        let old = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0), outcomes: [outcome.id: outcome])
        let new = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1), outcomes: [outcome.id: outcome])
        await old.setSeenError(.unauthorised)
        var identity = PhoneOutcomeConnectionIdentity(readScope: "same", configurationVersion: 0)
        let inbox = PhoneOutcomeInbox(clientProvider: { identity.configurationVersion == 0 ? old : new },
                                     identityProvider: { identity }, receiptPersistence: store)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        await inbox.renderCanonicalForTest(outcome)
        identity = .init(readScope: "same", configurationVersion: 1)
        inbox.connectionDidChange(identity)
        await inbox.refresh()
        #expect(await old.markedEventIDs() == [outcome.id])
        #expect(await new.markedEventIDs() == [outcome.id])
        #expect(store.load(scope: "same").isEmpty)
        #expect(inbox.presentedDetail == nil)
    }

    @Test("A held receipt from an old notification key cannot retire the current key's retry")
    func notificationKeyRotationRejectsHeldOldReceiptCompletion() async throws {
        let outcome = try phoneOutcomeFixture()
        let store = MemoryPhoneOutcomeReceiptPersistence()
        let old = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let current = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                                         outcomes: [outcome.id: outcome])
        var identity = PhoneOutcomeConnectionIdentity(readScope: "same", configurationVersion: 0)
        let inbox = PhoneOutcomeInbox(clientProvider: { identity.configurationVersion == 0 ? old : current },
            identityProvider: { identity }, receiptPersistence: store)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        await old.holdNextSeen()
        let oldRender = Task { await inbox.renderCanonicalForTest(outcome) }
        await old.waitForSeenRequest()
        #expect(store.load(scope: "same") == [outcome.id])

        identity = .init(readScope: "same", configurationVersion: 1)
        inbox.connectionDidChange(identity)
        await current.setSeenError(.unauthorised)
        await inbox.refresh()
        let currentError = inbox.receiptSyncMessage
        #expect(currentError != nil)
        #expect(await current.markedEventIDs() == [outcome.id])
        await old.releaseSeen()
        await oldRender.value
        #expect(store.load(scope: "same") == [outcome.id])
        #expect(inbox.receiptSyncMessage == currentError)
        #expect(inbox.banner == nil && inbox.presentedDetail == nil)

        await current.setSeenError(nil)
        await inbox.refresh()
        #expect(await old.markedEventIDs() == [outcome.id])
        #expect(await current.markedEventIDs() == [outcome.id, outcome.id])
        #expect(store.load(scope: "same").isEmpty)
        #expect(inbox.receiptSyncMessage == nil)
    }

    @Test("Acknowledgement refills the existing capped page")
    func acknowledgementRefillsCappedBacklog() async throws {
        let entries = try (1...21).map { try phoneOutcomeFixture(id: phoneEventID($0)) }
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList(Array(entries.prefix(20)), unseenCount: 21),
            outcomes: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        )
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)
        await api.setPageAfterNextSeen(try phoneOutcomeList(Array(entries.dropFirst()), unseenCount: 20))
        inbox.open(entries[0])
        await inbox.renderCanonicalForTest(entries[0])
        #expect(await api.listRequestCount() == 2)
        #expect(inbox.outcomes.contains { $0.id == entries[20].id })
        #expect(!inbox.outcomes.contains { $0.id == entries[0].id })
        #expect(inbox.unseenCount == 20)
        #expect(!inbox.hasMore)
        #expect(inbox.banner == nil)
    }

    @Test("A full page of failed receipts does not spin or hide the remaining backlog")
    func failedReceiptsDoNotSpinOnFullPage() async throws {
        let entries = try (1...20).map { try phoneOutcomeFixture(id: phoneEventID($0)) }
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList(entries, unseenCount: 21),
                                     outcomes: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) }))
        await api.setSeenError(.transport)
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)
        for outcome in entries { inbox.open(outcome); await inbox.renderCanonicalForTest(outcome) }
        await inbox.refresh()
        #expect(await api.listRequestCount() == 2)
        #expect(await api.markedEventIDs().count == 40)
        #expect(inbox.unseenCount == 1)
        #expect(inbox.hasMore)
        #expect(inbox.outcomes.isEmpty)
        #expect(inbox.receiptSyncMessage != nil)
    }

    @Test("A cancelled old fetch cannot consume a retry or clear its newer marker")
    func cancelledFetchCannotConsumeNewRequest() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await api.holdNextOutcome()
        let first = Task {
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        }
        await api.waitForOutcomeRequest()
        first.cancel()
        let signal = AsyncStream<Void>.makeStream()
        await api.setOutcomeStarted { count in if count == 2 { signal.continuation.yield(()) } }
        await api.holdNextOutcome()
        let second = Task {
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
            signal.continuation.yield(())
        }
        var iterator = signal.stream.makeAsyncIterator()
        _ = await iterator.next() // second fetch starts, or the broken old coalescing returns
        #expect(await api.outcomeRequestCount() == 2)
        await api.disableNextOutcomeHold()
        await api.releaseOutcome()
        await first.value
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        #expect(await api.outcomeRequestCount() == 2)
        await api.releaseOutcome()
        await second.value
        signal.continuation.finish()
        #expect(inbox.presentedDetail == .canonical(outcome))
        #expect(inbox.canonicalRevision == 1)
    }

    @Test("An active push presentation cannot consume pending launch evaluation")
    func activePushDefersLaunchEvaluation() async throws {
        let first = try phoneOutcomeFixture(id: phoneEventID(1))
        let second = try phoneOutcomeFixture(id: phoneEventID(2))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([first, second], unseenCount: 2),
                                     outcomes: [first.id: first, second.id: second])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
        await inbox.refresh(evaluateLaunchRule: true)
        #expect(inbox.banner == .canonical(first))
        inbox.dismissBanner(eventID: first.id)
        await inbox.refresh()
        #expect(inbox.launchRule == .waiting(count: 2))
    }

    @Test("A queued fallback upgrades when launch discovery recovers its canonical event")
    func queuedFallbackUpgradesDuringLaunchDiscovery() async throws {
        let first = try phoneOutcomeFixture(id: phoneEventID(1))
        let second = try phoneOutcomeFixture(id: phoneEventID(2))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([first, second], unseenCount: 2),
                                     outcomes: [first.id: first, second.id: second],
                                     outcomeErrors: [second.id: .transport])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
        await inbox.handle(userInfo: phonePushPayload(eventID: second.id), origin: .foreground)
        await inbox.refresh(evaluateLaunchRule: true)
        inbox.dismissBanner(eventID: first.id)
        #expect(inbox.banner == .canonical(second))
        #expect(inbox.canonicalRevision == 2)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("Canonical recovery reorders queued fallbacks by the stored finalization time")
    func queuedFallbackRecoveryReordersOtherWaitingEvents() async throws {
        let active = try phoneOutcomeFixture(id: phoneEventID(1), finalizedAt: Date(timeIntervalSince1970: 100))
        let recovered = try phoneOutcomeFixture(id: phoneEventID(2), finalizedAt: Date(timeIntervalSince1970: 110))
        let waiting = try phoneOutcomeFixture(id: phoneEventID(3), finalizedAt: Date(timeIntervalSince1970: 120))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([active, recovered, waiting], unseenCount: 3),
            outcomes: [active.id: active, waiting.id: waiting], outcomeErrors: [recovered.id: .transport])
        let inbox = PhoneOutcomeInbox(clientProvider: { api },
            envelopeStore: CachedNotificationEnvelopeStore(now: { Date(timeIntervalSince1970: 130) }))
        await inbox.handle(userInfo: phonePushPayload(eventID: active.id), origin: .foreground)
        await inbox.handle(userInfo: phonePushPayload(eventID: waiting.id), origin: .foreground)
        await inbox.handle(userInfo: phonePushPayload(eventID: recovered.id), origin: .foreground,
                           receivedAt: Date(timeIntervalSince1970: 130))
        await inbox.refresh(evaluateLaunchRule: true)
        inbox.dismissBanner(eventID: active.id)
        #expect(inbox.banner == .canonical(recovered))
        inbox.dismissBanner(eventID: recovered.id)
        #expect(inbox.banner == .canonical(waiting))
    }

    @Test("An explicit joined response survives cancellation of the original foreground caller")
    func joinedResponseSurvivesOriginalCallerCancellation() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await api.holdNextOutcome()
        let foreground = Task {
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        }
        await api.waitForOutcomeRequest()
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        foreground.cancel()
        await api.releaseOutcome()
        await foreground.value
        #expect(inbox.presentedDetail == .canonical(outcome))
        #expect(await api.outcomeRequestCount() == 1)
    }

    @Test("Revealing immediately exposes the final factual phase")
    func immediateRevealPolicy() {
        #expect(PhoneOutcomeRevealPolicy.displayedPhase(
            storedPhase: 0,
            revealImmediately: true
        ) == PhoneOutcomeRevealPolicy.finalPhase)
        #expect(PhoneOutcomeRevealPolicy.displayedPhase(
            storedPhase: 2,
            revealImmediately: false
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

        await inbox.renderCanonicalForTest(rendered)
        await inbox.renderCanonicalForTest(rendered)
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

    @Test("Fallback art retains only a strict original notification preview")
    func fallbackArtRequiresStrictOriginalMetadata() throws {
        let receivedAt = Date(timeIntervalSince1970: 500)
        let payload = try phoneLevelUpPreviewPayload(skill: .chest)
        let valid = try #require(PhoneNotificationMetadata.alertEnvelope(from: payload, receivedAt: receivedAt))
        #expect(valid.levelUpPreview == (try LevelUpNotificationContent.make(eventID: valid.id, skill: .chest, finalLevel: 30)))
        #expect(valid.title == valid.levelUpPreview?.title)
        #expect(valid.body == valid.levelUpPreview?.body)
        #expect(valid.receivedAt == receivedAt)

        let invalidFields: [(String, Any)] = [
            ("schema_version", true), ("level_up_version", true),
            ("final_level", true), ("final_level", 100),
            ("icon_token", "skill.unknown"), ("route", "other"),
            ("notification_id", valid.id + ".level.triceps")
        ]
        for (field, value) in invalidFields {
            var invalid = payload
            invalid[field] = value
            let envelope = try #require(PhoneNotificationMetadata.alertEnvelope(from: invalid, receivedAt: receivedAt))
            #expect(envelope.levelUpPreview == nil)
        }
        var legacy = payload
        legacy.removeValue(forKey: "level_up_version")
        #expect(PhoneNotificationMetadata.alertEnvelope(from: legacy, receivedAt: receivedAt)?.levelUpPreview == nil)

        for category in ["", WorkoutOutcomeCategoryIdentifier.workoutSummary.rawValue] {
            var invalid = payload
            var aps = try #require(invalid["aps"] as? [String: Any])
            aps["category"] = category
            invalid["aps"] = aps
            #expect(PhoneNotificationMetadata.alertEnvelope(from: invalid, receivedAt: receivedAt)?.levelUpPreview == nil)
        }

        var oversized = payload
        var aps = try #require(oversized["aps"] as? [String: Any])
        aps["alert"] = ["title": String(repeating: "T", count: 129), "body": valid.body]
        oversized["aps"] = aps
        let bounded = try #require(PhoneNotificationMetadata.alertEnvelope(from: oversized, receivedAt: receivedAt))
        #expect(bounded.title.utf8.count == 128)
        #expect(bounded.levelUpPreview == nil, "Bounding fallback text cannot make invalid original metadata valid.")
    }

    @Test("Distinct native taps replace fallback art in memory without becoming canonical")
    func sameWorkoutFallbackUsesTheLatestTappedSkillAndClearsWithScope() async throws {
        let now = Date(timeIntervalSince1970: 500)
        let store = CachedNotificationEnvelopeStore(now: { now })
        let inbox = PhoneOutcomeInbox(clientProvider: { nil }, envelopeStore: store)
        for skill in [Skill.chest, .triceps] {
            let payload = try phoneLevelUpPreviewPayload(skill: skill, finalLevel: skill == .chest ? 30 : 2)
            await inbox.handle(userInfo: payload, origin: .response, receivedAt: now)
            guard case .connectionRequired(let eventID, let envelope)? = inbox.presentedDetail else {
                Issue.record("Expected the same noncanonical connection fallback")
                return
            }
            #expect(envelope?.levelUpPreview?.subject == .skill(skill))
            #expect(envelope?.levelUpPreview?.eventID == eventID)
            #expect(store.envelope(for: eventID)?.levelUpPreview?.subject == .skill(skill))
            #expect(inbox.presentedDetail?.item == nil)
            #expect(inbox.outcomes.isEmpty)
            #expect(inbox.unseenCount == 0)
        }
        #expect(CachedNotificationEnvelopeStore(now: { now }).count == 0)
        inbox.configure(clientProvider: { nil })
        #expect(store.count == 0)
        #expect(inbox.presentedDetail == nil)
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
        await inbox.renderCanonicalForTest(seen)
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

    struct TimeZoneCall: Sendable, Equatable {
        let installationID: String
        let platform: NotificationPushPlatform
        let timeZone: String
    }

    private var unseen: WorkoutOutcomeListPayload
    private var outcomes: [String: WorkoutOutcomePayload]
    private var outcomeErrors: [String: WorkoutOutcomeClientError]
    private var outcomeRequests = 0
    private var holdList = false
    private var holdOutcome = false
    private var listReleases: [CheckedContinuation<Void, Never>] = []
    private var outcomeReleases: [CheckedContinuation<Void, Never>] = []
    private var outcomeStarted: (@Sendable (Int) -> Void)?
    private var listStarted: (@Sendable (Int) -> Void)?
    private var listWaiter: CheckedContinuation<Void, Never>?
    private var outcomeWaiter: CheckedContinuation<Void, Never>?
    private var marked: [String] = []
    private var seenFailuresRemaining = 0
    private var listFailuresRemaining = 0
    private var listRequests = 0
    private var seenError: WorkoutOutcomeClientError?
    private var losesSeenResponse = false
    private var pageAfterSeen: WorkoutOutcomeListPayload?
    private var holdSeen = false
    private var seenRelease: CheckedContinuation<Void, Never>?
    private var seenWaiter: CheckedContinuation<Void, Never>?
    private var registrationRequests: [RegistrationCall] = []
    private var disableRequests: [DisableCall] = []
    private var timeZoneRequests: [TimeZoneCall] = []
    private var timeZoneFailuresRemaining = 0
    private var timeZoneNotFoundRemaining = 0
    private var holdTimeZone = false
    private var heldTimeZone: CheckedContinuation<Void, Never>?
    private var timeZoneWaiters: [CheckedContinuation<Void, Never>] = []
    private var registerFailuresRemaining = 0
    private var registerNotFoundRemaining = 0
    private var serverRegistration: PushServerRegistration<NotificationPushEnvironment>?
    private var registrationReads = 0
    private var registrationReadFailuresRemaining = 0
    private var holdRegistrationRead = false
    private var heldRegistrationRead: CheckedContinuation<Void, Never>?
    private var registrationReadWaiters: [CheckedContinuation<Void, Never>] = []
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
    func disableNextOutcomeHold() { holdOutcome = false }
    func setOutcomeStarted(_ callback: @escaping @Sendable (Int) -> Void) { outcomeStarted = callback }
    func setListStarted(_ callback: @escaping @Sendable (Int) -> Void) { listStarted = callback }
    func waitForListRequest() async {
        if !listReleases.isEmpty { return }
        await withCheckedContinuation { listWaiter = $0 }
    }
    func waitForOutcomeRequest() async {
        if !outcomeReleases.isEmpty { return }
        await withCheckedContinuation { outcomeWaiter = $0 }
    }
    func releaseList() {
        if !listReleases.isEmpty { listReleases.removeFirst().resume() }
    }
    func releaseOutcome() {
        if !outcomeReleases.isEmpty { outcomeReleases.removeFirst().resume() }
    }
    func unseenOutcomes(limit: Int) async throws -> WorkoutOutcomeListPayload {
        listRequests += 1
        listStarted?(listRequests)
        let fails = listFailuresRemaining > 0
        if fails { listFailuresRemaining -= 1 }
        let response = unseen
        if holdList {
            holdList = false
            await withCheckedContinuation { continuation in
                listReleases.append(continuation)
                listWaiter?.resume()
                listWaiter = nil
            }
        }
        if fails { throw WorkoutOutcomeClientError.transport }
        return response
    }

    func outcome(eventID: String) async throws -> WorkoutOutcomePayload {
        outcomeRequests += 1
        outcomeStarted?(outcomeRequests)
        if holdOutcome {
            holdOutcome = false
            await withCheckedContinuation { continuation in
                outcomeReleases.append(continuation)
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

    func setUnseen(_ page: WorkoutOutcomeListPayload) { unseen = page }
    func setOutcome(_ outcome: WorkoutOutcomePayload) { outcomes[outcome.id] = outcome }
    func setListFailures(_ count: Int) { listFailuresRemaining = count }
    func listRequestCount() -> Int { listRequests }
    func setOutcomeError(_ error: WorkoutOutcomeClientError?, eventID: String) { outcomeErrors[eventID] = error }
    func setSeenError(_ error: WorkoutOutcomeClientError?) { seenError = error }
    func loseNextSeenResponse(_ value: Bool) { losesSeenResponse = value }
    func setPageAfterNextSeen(_ page: WorkoutOutcomeListPayload) { pageAfterSeen = page }
    func holdNextSeen() { holdSeen = true }
    func waitForSeenRequest() async {
        if seenRelease != nil { return }
        await withCheckedContinuation { seenWaiter = $0 }
    }
    func releaseSeen() { seenRelease?.resume(); seenRelease = nil }
    func setSeenFailures(_ count: Int) { seenFailuresRemaining = count }

    func markSeen(eventID: String) async throws -> WorkoutOutcomePayload {
        marked.append(eventID)
        let response = outcomes[eventID]
        if holdSeen {
            holdSeen = false
            await withCheckedContinuation { continuation in
                seenRelease = continuation
                seenWaiter?.resume()
                seenWaiter = nil
            }
        }
        if let seenError { throw seenError }
        if seenFailuresRemaining > 0 {
            seenFailuresRemaining -= 1
            throw WorkoutOutcomeClientError.transport
        }
        guard let outcome = response else {
            throw WorkoutOutcomeClientError.notFound
        }
        if unseen.outcomes.contains(where: { $0.id == eventID }) {
            unseen = try phoneOutcomeList(
                unseen.outcomes.filter { $0.id != eventID }, unseenCount: max(0, unseen.unseenCount - 1)
            )
        }
        if let pageAfterSeen { unseen = pageAfterSeen; self.pageAfterSeen = nil }
        if losesSeenResponse { losesSeenResponse = false; throw WorkoutOutcomeClientError.transport }
        // No result is seen before it is finished, and a saved copy that says so is refused.
        return phoneOutcomeCopy(outcome, seenAt: max(outcome.finalizedAt, Date(timeIntervalSince1970: 2_000)))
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
        if registerNotFoundRemaining > 0 {
            registerNotFoundRemaining -= 1
            return .notFound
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

    func updateTimeZone(
        installationID: String,
        platform: NotificationPushPlatform,
        timeZone: String
    ) async throws -> Bool {
        timeZoneRequests.append(.init(
            installationID: installationID,
            platform: platform,
            timeZone: timeZone
        ))
        if holdTimeZone {
            holdTimeZone = false
            await withCheckedContinuation { continuation in
                heldTimeZone = continuation
                timeZoneWaiters.forEach { $0.resume() }
                timeZoneWaiters.removeAll()
            }
        }
        if timeZoneFailuresRemaining > 0 {
            timeZoneFailuresRemaining -= 1
            throw WorkoutOutcomeClientError.transport
        }
        if timeZoneNotFoundRemaining > 0 {
            timeZoneNotFoundRemaining -= 1
            return false
        }
        return true
    }

    /// Until a test says what it holds, this is a server without the route.
    func pushRegistration(
        installationID: String,
        platform: NotificationPushPlatform
    ) async throws -> PushServerRegistration<NotificationPushEnvironment> {
        registrationReads += 1
        let held = serverRegistration
        if holdRegistrationRead {
            holdRegistrationRead = false
            await withCheckedContinuation { continuation in
                heldRegistrationRead = continuation
                registrationReadWaiters.forEach { $0.resume() }
                registrationReadWaiters.removeAll()
            }
        }
        if registrationReadFailuresRemaining > 0 {
            registrationReadFailuresRemaining -= 1
            throw WorkoutOutcomeClientError.transport
        }
        guard let held else { throw WorkoutOutcomeClientError.notFound }
        return held
    }

    func setServerRegistration(_ registration: PushServerRegistration<NotificationPushEnvironment>) {
        serverRegistration = registration
    }
    func registrationReadCount() -> Int { registrationReads }
    func setRegistrationReadFailures(_ count: Int) { registrationReadFailuresRemaining = count }
    func holdNextRegistrationRead() { holdRegistrationRead = true }
    func waitUntilRegistrationReadHeld() async {
        if heldRegistrationRead != nil { return }
        await withCheckedContinuation { registrationReadWaiters.append($0) }
    }
    func releaseRegistrationRead() {
        heldRegistrationRead?.resume()
        heldRegistrationRead = nil
    }

    func setTimeZoneNotFound(_ count: Int) {
        timeZoneNotFoundRemaining = count
    }

    func setRegisterFailures(_ count: Int) {
        registerFailuresRemaining = count
    }

    /// The server's own "no registration" to the next `count` uploads.
    func setRegisterNotFound(_ count: Int) {
        registerNotFoundRemaining = count
    }

    func setTimeZoneFailures(_ count: Int) {
        timeZoneFailuresRemaining = count
    }

    // Mirrors `holdOutcome`/`waitUntilOutcomeHeld`/`releaseOutcome` above:
    // suspends the in-flight `updateTimeZone` call so a test can drive a
    // concurrent event (such as a token finishing registration) while the
    // report is still awaiting its response, then let it complete.
    func holdNextTimeZone() { holdTimeZone = true }
    func waitUntilTimeZoneHeld() async {
        if heldTimeZone != nil { return }
        await withCheckedContinuation { timeZoneWaiters.append($0) }
    }
    func releaseTimeZone() {
        heldTimeZone?.resume()
        heldTimeZone = nil
    }

    func setPreferenceConflict(_ payload: NotificationPreferencesPayload) {
        nextPreferenceConflict = payload
    }

    func outcomeRequestCount() -> Int { outcomeRequests }
    func markedEventIDs() -> [String] { marked }
    func registrationCalls() -> [RegistrationCall] { registrationRequests }
    func disableCalls() -> [DisableCall] { disableRequests }
    func timeZoneCalls() -> [TimeZoneCall] { timeZoneRequests }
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
    seenAt: Date? = nil,
    kinetics: KineticsForgeReceipt? = nil,
    source: WorkoutOutcomeSource = .hevy,
    workoutID: String = "workout-1",
    reward: WorkoutOutcomeReward? = nil
) throws -> WorkoutOutcomePayload {
    try WorkoutOutcomePayload(
        id: id,
        source: source,
        sourceWorkoutID: workoutID,
        workoutID: workoutID,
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
        reward: reward,
        presentation: presentation,
        seenAt: seenAt, kinetics: kinetics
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
        seenAt: seenAt,
        progression: outcome.progression, kinetics: outcome.kinetics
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

@MainActor
extension PhoneOutcomeInbox {
    /// Test-only simulation of a currently mounted canonical presentation.
    func renderCanonicalForTest(_ outcome: WorkoutOutcomePayload) async {
        await didRenderCanonical(.init(outcome: outcome, identity: presentationIdentity))
    }
}


@MainActor
extension PhoneOutcomeInboxTests {
    @Test("A new active foreground XP summary preserves frozen award copy and waits for render")
    func smallXPForegroundRequiresCanonicalRender() async throws {
        let outcome = try smallXPOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
            outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        inbox.setSmallXPActive(true)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id,
            body: "Untrusted delivered body"), origin: .foreground)
        let content = try #require(inbox.banner)
        let identity = inbox.presentationIdentity
        let notice = try #require(inbox.smallXPNotice(for: content, identity: identity))
        #expect(notice.id == "workout-xp:\(outcome.id)")
        #expect(notice.text == "+1 XP from A.")
        #expect(notice.icon == .asset("NavLog"))
        #expect(await api.markedEventIDs().isEmpty)
        #expect(inbox.beginSmallXPRender(eventID: outcome.id, identity: identity))
        #expect(!inbox.beginSmallXPRender(eventID: outcome.id, identity: identity))
        // Beginning decoration is not acknowledgement. Only the existing
        // canonical render owner may create/send a seen receipt.
        #expect(await api.markedEventIDs().isEmpty)
        await inbox.didRenderCanonical(.init(outcome: outcome, identity: identity))
        #expect(await api.markedEventIDs() == [outcome.id])
        #expect(inbox.smallXPNotice(for: content, identity: identity)?.text == "+1 XP from A.")
        inbox.expireSmallXP(eventID: outcome.id, identity: identity)
        #expect(inbox.banner == nil)
    }

    @Test("Foreground push and poll deduplicate the same XP event in either completion order")
    func smallXPPushAndPollShareAdmission() async throws {
        for pollFirst in [true, false] {
            let outcome = try smallXPOutcomeFixture()
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                outcomes: [outcome.id: outcome])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            inbox.setSmallXPActive(true)
            if pollFirst {
                await inbox.refresh()
                await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
            } else {
                await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
                await inbox.refresh()
            }
            let content = try #require(inbox.banner)
            #expect(inbox.smallXPNotice(for: content, identity: inbox.presentationIdentity) != nil)
            #expect(inbox.beginSmallXPRender(eventID: outcome.id, identity: inbox.presentationIdentity))
            await inbox.didRenderCanonical(.init(outcome: outcome, identity: inbox.presentationIdentity))
            inbox.expireSmallXP(eventID: outcome.id, identity: inbox.presentationIdentity)
            await inbox.refresh()
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
            #expect(inbox.banner == nil)
            #expect(await api.markedEventIDs() == [outcome.id])
        }
    }

    @Test("Equal XP from distinct workouts keeps both causal identities and stale expiry cannot clear the next")
    func smallXPQueueAndExpiryUseEventIdentity() async throws {
        let first = try smallXPOutcomeFixture(id: phoneEventID(50))
        let second = try smallXPOutcomeFixture(id: phoneEventID(51), workoutID: "workout-second")
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([first, second], unseenCount: 2),
            outcomes: [first.id: first, second.id: second])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        inbox.setSmallXPActive(true)
        await inbox.refresh()
        let identity = inbox.presentationIdentity
        #expect(inbox.banner?.id == first.id)
        #expect(inbox.beginSmallXPRender(eventID: first.id, identity: identity))
        await inbox.didRenderCanonical(.init(outcome: first, identity: identity))
        inbox.expireSmallXP(eventID: first.id, identity: identity)
        let secondContent = try #require(inbox.banner)
        #expect(secondContent.id == second.id)
        #expect(inbox.smallXPNotice(for: secondContent, identity: identity)?.id == "workout-xp:\(second.id)")
        inbox.expireSmallXP(eventID: first.id, identity: identity)
        #expect(inbox.banner?.id == second.id)
        #expect(await api.markedEventIDs() == [first.id])
    }

    @Test("Launch backlog, explicit taps and fallback recovery never become new XP toasts")
    func smallXPRejectsNonArrivalPresentation() async throws {
        let outcome = try smallXPOutcomeFixture()
        // Launch keeps its existing sole-result detail behaviour.
        do {
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                outcomes: [outcome.id: outcome])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            inbox.setSmallXPActive(true)
            await inbox.refresh(evaluateLaunchRule: true)
            #expect(inbox.presentedDetail == .canonical(outcome))
            #expect(!inbox.beginSmallXPRender(eventID: outcome.id, identity: inbox.presentationIdentity))
            #expect(await api.markedEventIDs().isEmpty)
        }
        // An explicit tap opens detail. The existing held-join regression
        // remains the synchronization authority for response/foreground joins.
        do {
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                outcomes: [outcome.id: outcome])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            inbox.setSmallXPActive(true)
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
            #expect(inbox.presentedDetail == .canonical(outcome))
            #expect(!inbox.beginSmallXPRender(eventID: outcome.id, identity: inbox.presentationIdentity))
            #expect(await api.markedEventIDs().isEmpty)
        }
        // A connection-required banner upgrading later is recovery, not a
        // newly observed accepted award.
        do {
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                outcomes: [outcome.id: outcome], outcomeErrors: [outcome.id: .transport])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            inbox.setSmallXPActive(true)
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
            await api.setOutcomeError(nil, eventID: outcome.id)
            await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
            await inbox.refresh()
            let content = try #require(inbox.banner)
            #expect(content == .canonical(outcome))
            #expect(inbox.smallXPNotice(for: content, identity: inbox.presentationIdentity) == nil)
            #expect(await api.markedEventIDs().isEmpty)
        }
    }

    @Test("Inactive fetches and an active-background-active request cannot announce XP on return")
    func smallXPRequiresUninterruptedActiveAdmission() async throws {
        let outcome = try smallXPOutcomeFixture()
        for beganActive in [false, true] {
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            inbox.setSmallXPActive(beganActive)
            await api.holdNextList()
            let read = Task { await inbox.refresh() }
            await api.waitForListRequest()
            inbox.setSmallXPActive(false)
            inbox.setSmallXPActive(true)
            await api.releaseList()
            await read.value
            let content = try #require(inbox.banner)
            #expect(inbox.smallXPNotice(for: content, identity: inbox.presentationIdentity) == nil)
            #expect(!inbox.beginSmallXPRender(eventID: outcome.id, identity: inbox.presentationIdentity))
            #expect(await api.markedEventIDs().isEmpty)
        }
    }

    @Test("Background cancels decoration without acknowledging or rearming the current XP event")
    func smallXPBackgroundDoesNotConsumeAnUnrenderedAward() async throws {
        let outcome = try smallXPOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        inbox.setSmallXPActive(true)
        await inbox.refresh()
        let content = try #require(inbox.banner)
        #expect(inbox.smallXPNotice(for: content, identity: inbox.presentationIdentity) != nil)
        inbox.setSmallXPActive(false)
        inbox.setSmallXPActive(true)
        #expect(inbox.banner == .canonical(outcome), "Cancellation retains the existing unrendered inbox entry.")
        #expect(inbox.smallXPNotice(for: content, identity: inbox.presentationIdentity) == nil)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("Raw URL/read/app-write/receipt-key drafts invalidate small feedback before the saved-version observer")
    func smallXPRawCredentialRacesAreScoped() async throws {
        let edits: [(String, (ConnectionSettings) -> Void)] = [
            ("raw-read-whitespace", { $0.readKey += " " }),
            ("raw-app-write", { $0.appWriteKey += "-changed" }),
            ("raw-receipt-write", { $0.notificationWriteKey += "-changed" }),
            ("raw-url", { $0.serverURLString += "/changed" })
        ]
        for (name, edit) in edits {
            let settings = ConnectionSettings.preview()
            settings.serverURLString = "https://xp-toast.invalid"
            settings.readKey = "read-fixture"
            settings.appWriteKey = "app-write-fixture"
            settings.notificationWriteKey = "receipt-write-fixture"
            let version = settings.configurationVersion
            let outcome = try smallXPOutcomeFixture()
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            inbox.configureSmallXP(credentialsProvider: { .current(settings) })
            inbox.setSmallXPActive(true)
            await inbox.refresh()
            let identity = inbox.presentationIdentity
            let content = try #require(inbox.banner)
            #expect(inbox.smallXPNotice(for: content, identity: identity) != nil)
            edit(settings)
            #expect(settings.configurationVersion == version)
            #expect(inbox.smallXPNotice(for: content, identity: identity) == nil, "\(name)")
            #expect(!inbox.beginSmallXPRender(eventID: outcome.id, identity: identity), "\(name)")
            inbox.expireSmallXP(eventID: outcome.id, identity: identity)
            #expect(inbox.banner == .canonical(outcome), "A retired decoration timer cannot dismiss another configuration's current inbox. \(name)")
            #expect(await api.markedEventIDs().isEmpty)
        }
    }

    @Test("A held accepted read cannot publish a small candidate after raw-key replacement")
    func smallXPHeldReadRejectsRawReadAndWriteChanges() async throws {
        for editRead in [true, false] {
            let settings = ConnectionSettings.preview()
            settings.serverURLString = "https://xp-toast.invalid"
            settings.readKey = "read-fixture"
            settings.appWriteKey = "app-write-fixture"
            let outcome = try smallXPOutcomeFixture()
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            inbox.configureSmallXP(credentialsProvider: { .current(settings) })
            inbox.setSmallXPActive(true)
            await api.holdNextList()
            let read = Task { await inbox.refresh() }
            await api.waitForListRequest()
            if editRead { settings.readKey += " " } else { settings.appWriteKey += "-changed" }
            await api.releaseList()
            await read.value
            let content = try #require(inbox.banner)
            #expect(inbox.smallXPNotice(for: content, identity: inbox.presentationIdentity) == nil)
            #expect(await api.markedEventIDs().isEmpty)
        }
    }

    @Test("Retired account expiry cannot close the same event ID admitted under a new account")
    func smallXPSameEventIDIsScopedByAccountAndGeneration() async throws {
        let outcome = try smallXPOutcomeFixture()
        let oldAPI = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
            outcomes: [outcome.id: outcome])
        let newAPI = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomes: [outcome.id: outcome])
        var connection = PhoneOutcomeConnectionIdentity(readScope: "old-account", configurationVersion: 0)
        let inbox = PhoneOutcomeInbox(clientProvider: { oldAPI }, identityProvider: { connection })
        inbox.setSmallXPActive(true)
        await inbox.refresh()
        let oldIdentity = inbox.presentationIdentity
        #expect(inbox.beginSmallXPRender(eventID: outcome.id, identity: oldIdentity))
        connection = .init(readScope: "new-account", configurationVersion: 1)
        inbox.configure(clientProvider: { newAPI }, identityProvider: { connection })
        inbox.setSmallXPActive(true)
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        let current = try #require(inbox.banner)
        #expect(inbox.smallXPNotice(for: current, identity: inbox.presentationIdentity) != nil)
        #expect(inbox.smallXPNotice(for: current, identity: oldIdentity) == nil)
        inbox.expireSmallXP(eventID: outcome.id, identity: oldIdentity)
        #expect(inbox.banner == .canonical(outcome))
        #expect(await oldAPI.markedEventIDs().isEmpty)
        #expect(await newAPI.markedEventIDs().isEmpty)
    }

    @Test("Failed receipt retries retain intent and never replay the already rendered XP decoration")
    func smallXPReceiptFailureAndReconstructionDoNotReplay() async throws {
        let outcome = try smallXPOutcomeFixture()
        let store = FailingPhoneOutcomeReceiptPersistence()
        store.failRetirement = true
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
            outcomes: [outcome.id: outcome])
        await api.loseNextSeenResponse(true)
        let first = PhoneOutcomeInbox(clientProvider: { api }, receiptPersistence: store)
        first.setSmallXPActive(true)
        await first.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        let identity = first.presentationIdentity
        #expect(first.beginSmallXPRender(eventID: outcome.id, identity: identity))
        await first.didRenderCanonical(.init(outcome: outcome, identity: identity))
        #expect(store.documents["isolated"] == [outcome.id])
        #expect(!first.beginSmallXPRender(eventID: outcome.id, identity: identity))
        first.expireSmallXP(eventID: outcome.id, identity: identity)
        let restored = PhoneOutcomeInbox(clientProvider: { api }, receiptPersistence: store)
        restored.setSmallXPActive(true)
        store.failRetirement = false
        await restored.refresh()
        #expect(restored.banner == nil)
        #expect(!restored.beginSmallXPRender(eventID: outcome.id, identity: restored.presentationIdentity))
        #expect(await api.markedEventIDs() == [outcome.id, outcome.id])
        #expect(store.documents["isolated"] == [])
    }
}

// Actual validated canonical payload; no production preview or mutable Stats
// source participates. Its sentence is one stored before December, when the
// provider rounded 1.75 XP down: the app shows what was stored (1 XP), not
// what XPFormat.whole(Double) or today's provider makes of the award (2 XP).
func smallXPOutcomeFixture(id: String = phoneEventID(40), workoutID: String = "workout-xp",
    source: WorkoutOutcomeSource = .hevy, schemaVersion: Int = 1,
    title: String = "A", seenAt: Date? = nil) throws -> WorkoutOutcomePayload {
    let finalized = Date(timeIntervalSince1970: 109)
    let award = WorkoutOutcomeSkillAward(skill: .chest, xpAwarded: 1.75,
        totalXPBefore: schemaVersion == 2 ? 50 : 0,
        totalXPAfter: schemaVersion == 2 ? 25 : 1.75, levelBefore: 1, levelAfter: 1)
    let progression: WorkoutOutcomeProgressionSnapshot? = schemaVersion == 2
        ? .init(asOf: finalized, skills: Skill.allCases.map { skill in
            .init(skill: skill, totalXPBefore: skill == .chest ? 50 : 0,
                totalXPAfter: skill == .chest ? 25 : 0, levelBefore: 1, levelAfter: 1)
        }) : nil
    let facts = WorkoutOutcomePresentationFacts(workoutTitle: title, totalXP: 1.75,
        skillAwards: [award], reward: nil, progression: progression)
    let content: any WorkoutOutcomeContentProviding = schemaVersion == 2
        ? EnglishWorkoutOutcomeContentV2() : EnglishWorkoutOutcomeContentV1()
    let today = try WorkoutOutcomePresenter.make(facts: facts,
        preferences: .defaults, content: content).presentation
    #expect(today.body.contains("2 XP"))
    let presentation = WorkoutOutcomePresentationPayload(contentVersion: today.contentVersion,
        category: today.category, categoryIdentifier: today.categoryIdentifier, title: today.title,
        body: today.body.replacingOccurrences(of: "2 XP", with: "1 XP"), iconToken: today.iconToken,
        actionIdentifier: today.actionIdentifier, actionTitle: today.actionTitle, route: today.route)
    return try WorkoutOutcomePayload(schemaVersion: schemaVersion, id: id,
        source: source, sourceWorkoutID: workoutID, workoutID: workoutID,
        workoutTitle: title, occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: finalized,
        energyXP: .init(status: .neutralUnavailable, tier: nil,
            multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: 1.75, totalLevelBefore: Skill.allCases.count, totalLevelAfter: Skill.allCases.count,
        skillAwards: [award], reward: nil, presentation: presentation, seenAt: seenAt,
        progression: progression).validated()
}


@MainActor
extension PhoneOutcomeInboxTests {
    @Test("Overlapping foreground push and list completions preserve one small admission in either order")
    func smallXPOverlappingPushAndPollPreserveOneAdmission() async throws {
        for pollFinishesFirst in [true, false] {
            let outcome = try smallXPOutcomeFixture()
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                outcomes: [outcome.id: outcome])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            inbox.setSmallXPActive(true)
            await api.holdNextList()
            await api.holdNextOutcome()
            let poll = Task { await inbox.refresh() }
            await api.waitForListRequest()
            let push = Task {
                await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
            }
            await api.waitForOutcomeRequest()
            if pollFinishesFirst {
                await api.releaseList()
                await poll.value
                await api.releaseOutcome()
                await push.value
            } else {
                await api.releaseOutcome()
                await push.value
                await api.releaseList()
                await poll.value
            }
            let content = try #require(inbox.banner)
            let identity = inbox.presentationIdentity
            #expect(content == .canonical(outcome))
            #expect(inbox.smallXPNotice(for: content, identity: identity)?.text == outcome.presentation.body)
            #expect(await api.markedEventIDs().isEmpty)
            #expect(inbox.beginSmallXPRender(eventID: outcome.id, identity: identity))
            #expect(!inbox.beginSmallXPRender(eventID: outcome.id, identity: identity))
            await inbox.didRenderCanonical(.init(outcome: outcome, identity: identity))
            inbox.expireSmallXP(eventID: outcome.id, identity: identity)
            #expect(inbox.banner == nil)
            #expect(await api.markedEventIDs() == [outcome.id])
            #expect(await api.listRequestCount() == 1)
            #expect(await api.outcomeRequestCount() == 1)
        }
    }

    @Test("A response joining a held foreground fetch owns detail and never admits its XP decoration")
    func smallXPJoinedResponseRetiresForegroundAdmission() async throws {
        let outcome = try smallXPOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        inbox.setSmallXPActive(true)
        await api.holdNextOutcome()
        let foreground = Task {
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        }
        await api.waitForOutcomeRequest()
        // Existing handle joins synchronously, marks opensDetail, and returns
        // without waiting for the held fetch. No scheduling sleep is needed.
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        await api.releaseOutcome()
        await foreground.value
        #expect(inbox.presentedDetail == .canonical(outcome))
        #expect(inbox.banner == nil)
        #expect(inbox.smallXPNotice(for: .canonical(outcome), identity: inbox.presentationIdentity) == nil)
        #expect(!inbox.beginSmallXPRender(eventID: outcome.id, identity: inbox.presentationIdentity))
        #expect(await api.outcomeRequestCount() == 1)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("A real later foreground poll remains eligible after an empty launch evaluation")
    func smallXPNewPollAfterLaunchIsAnArrival() async throws {
        let outcome = try smallXPOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        inbox.setSmallXPActive(true)
        await inbox.refresh(evaluateLaunchRule: true)
        #expect(inbox.banner == nil && inbox.presentedDetail == nil)
        await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
        await inbox.refresh()
        let content = try #require(inbox.banner)
        #expect(inbox.smallXPNotice(for: content, identity: inbox.presentationIdentity)?.text == outcome.presentation.body)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("Held exact foreground reads retain canonical delivery but reject changed scene or raw credentials")
    func smallXPHeldExactFetchRequiresOriginalContext() async throws {
        for change in ["initially-inactive", "background-cycle", "raw-read", "raw-app-write", "raw-receipt-write", "raw-url"] {
            let settings = ConnectionSettings.preview()
            settings.serverURLString = "https://xp-toast.invalid"
            settings.readKey = "read-fixture"
            settings.appWriteKey = "app-write-fixture"
            settings.notificationWriteKey = "receipt-write-fixture"
            let version = settings.configurationVersion
            let outcome = try smallXPOutcomeFixture()
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                outcomes: [outcome.id: outcome])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            inbox.configureSmallXP(credentialsProvider: { .current(settings) })
            inbox.setSmallXPActive(change != "initially-inactive")
            await api.holdNextOutcome()
            let read = Task {
                await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
            }
            await api.waitForOutcomeRequest()
            switch change {
            case "initially-inactive": inbox.setSmallXPActive(true)
            case "background-cycle": inbox.setSmallXPActive(false); inbox.setSmallXPActive(true)
            case "raw-read": settings.readKey += " "
            case "raw-app-write": settings.appWriteKey += "-changed"
            case "raw-receipt-write": settings.notificationWriteKey += "-changed"
            default: settings.serverURLString += "/changed"
            }
            #expect(settings.configurationVersion == version)
            await api.releaseOutcome()
            await read.value
            let content = try #require(inbox.banner)
            #expect(content == .canonical(outcome), "The small guard cannot change canonical delivery. \(change)")
            #expect(inbox.smallXPNotice(for: content, identity: inbox.presentationIdentity) == nil, "\(change)")
            #expect(!inbox.beginSmallXPRender(eventID: outcome.id, identity: inbox.presentationIdentity), "\(change)")
            inbox.expireSmallXP(eventID: outcome.id, identity: inbox.presentationIdentity)
            #expect(inbox.banner == .canonical(outcome))
            #expect(await api.markedEventIDs().isEmpty)
        }
    }

    @Test("Archive or intent persistence failure after small begin cannot rearm decoration or send early POST")
    func smallXPFailedFactualRenderCannotRepeatDecoration() async throws {
        for blocksArchive in [false, true] {
            let outcome = try smallXPOutcomeFixture()
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                outcomes: [outcome.id: outcome])
            let store = FailingPhoneOutcomeReceiptPersistence()
            store.saveFails = !blocksArchive
            // An owned file at the archive-directory path makes persistence
            // fail before renderedEventIDs insertion, using the real archive.
            let blocker = FileManager.default.temporaryDirectory
                .appendingPathComponent("xp-route-archive-" + UUID().uuidString)
            if blocksArchive { try Data("block directory".utf8).write(to: blocker) }
            defer { if blocksArchive { try? FileManager.default.removeItem(at: blocker) } }
            let archive: PhoneNotificationArchive = blocksArchive ? .init(directory: blocker) : .init()
            let inbox = PhoneOutcomeInbox(clientProvider: { api }, receiptPersistence: store,
                notificationArchive: archive)
            inbox.setSmallXPActive(true)
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
            let identity = inbox.presentationIdentity
            #expect(inbox.beginSmallXPRender(eventID: outcome.id, identity: identity))
            await inbox.didRenderCanonical(.init(outcome: outcome, identity: identity))
            #expect(await api.markedEventIDs().isEmpty)
            #expect(inbox.receiptSyncMessage != nil)
            #expect(!inbox.beginSmallXPRender(eventID: outcome.id, identity: identity))
            if blocksArchive {
                try FileManager.default.removeItem(at: blocker)
                try FileManager.default.createDirectory(at: blocker, withIntermediateDirectories: true)
                // A new factual render may recover canonical history; it may
                // not make already-consumed small feedback new again.
                await inbox.didRenderCanonical(.init(outcome: outcome, identity: identity))
            } else {
                store.saveFails = false
                await inbox.refresh()
            }
            #expect(await api.markedEventIDs() == [outcome.id])
            #expect(!inbox.beginSmallXPRender(eventID: outcome.id, identity: identity))
            inbox.expireSmallXP(eventID: outcome.id, identity: identity)
            #expect(inbox.banner == nil)
        }
    }
}

/// A workout on screen is left alone, and its own result is shown by the
/// screen that saved it.
@MainActor
extension PhoneOutcomeInboxTests {
    @Test("Held by a workout, a new result queues without a banner, and shows once when it is let go")
    func heldResultQueues() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)
        inbox.isHeldByWorkout = true
        await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
        await inbox.refresh()
        #expect(inbox.banner == nil && inbox.unseenCount == 1)
        inbox.isHeldByWorkout = false
        #expect(inbox.banner == .canonical(outcome))
        inbox.dismissBanner(eventID: outcome.id)
        await inbox.refresh()
        #expect(inbox.banner == nil)
    }

    @Test("A banner already up goes when a workout comes in front, and is not lost")
    func bannerWaitsBehindWorkout() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)
        await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
        await inbox.refresh()
        inbox.isHeldByWorkout = true
        #expect(inbox.banner == nil)
        inbox.isHeldByWorkout = false
        #expect(inbox.banner == .canonical(outcome))
    }

    @Test("Held by a workout, what opening the app would show waits, and then happens once")
    func heldLaunchRuleWaits() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        inbox.isHeldByWorkout = true
        await inbox.refresh(evaluateLaunchRule: true)
        #expect(inbox.presentedDetail == nil && inbox.banner == nil)
        inbox.isHeldByWorkout = false
        #expect(inbox.presentedDetail == .canonical(outcome))
        inbox.presentedDetail = nil
        await inbox.refresh()
        #expect(inbox.presentedDetail == nil)
    }

    @Test("A notification that is no result opens the bell when it is tapped, and not by itself over a workout")
    func diaryPushLeavesTheWorkout() async throws {
        let inbox = PhoneOutcomeInbox(clientProvider: { nil })
        let push: [AnyHashable: Any] = ["schema_version": 1, "route": "diary_tier",
                                        "aps": ["alert": ["title": "Achievement", "body": "Done"]]]
        inbox.isHeldByWorkout = true
        await inbox.handle(userInfo: push, origin: .foreground)
        #expect(!inbox.isShowingInbox)
        await inbox.handle(userInfo: push, origin: .response)
        #expect(inbox.isShowingInbox)
    }

    @Test("A result asked for by its name opens once, though a refresh brings the same one")
    func openResultOpensOnce() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
                                      outcomes: [outcome.id: outcome])
        await api.holdNextOutcome()
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        let opening = Task { await inbox.openResult(id: outcome.id) }
        await api.waitForOutcomeRequest()
        await inbox.refresh()
        await api.releaseOutcome()
        #expect(await opening.value)
        #expect(inbox.presentedDetail == .canonical(outcome))
        #expect(inbox.banner == nil)
        inbox.presentedDetail = nil
        #expect(inbox.banner == nil)
    }

    @Test("Asking for a result joins a read that is under way, and no banner comes up first")
    func openResultJoinsAFetch() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0), outcomes: [outcome.id: outcome])
        await api.holdNextOutcome()
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        let push = Task { await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground) }
        await api.waitForOutcomeRequest()
        let opening = Task { await inbox.openResult(id: outcome.id) }
        await Task.yield()
        await api.releaseOutcome()
        #expect(await opening.value)
        await push.value
        #expect(await api.outcomeRequestCount() == 1)
        #expect(inbox.presentedDetail == .canonical(outcome))
    }

    @Test("A result that cannot be read says so to whoever asked, and shows nothing")
    func openResultFailsQuietly() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        await api.setOutcomeError(.transport, eventID: outcome.id)
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        #expect(await inbox.openResult(id: outcome.id) == false)
        #expect(inbox.presentedDetail == nil && inbox.banner == nil)
        let offline = PhoneOutcomeInbox(clientProvider: { nil })
        #expect(await offline.openResult(id: outcome.id) == false)
        #expect(offline.presentedDetail == nil && offline.banner == nil)
    }

    @Test("The result of a workout just saved opens by itself, whenever the server has it")
    func savedResultOpens() async throws {
        let outcome = try phoneOutcomeFixture(), workoutID = try #require(outcome.workoutID)
        func saved(_ inbox: PhoneOutcomeInbox, refresh: @escaping () async -> Void = {}, isAwaited: @escaping () -> Bool = { true }) -> SavedResult {
            SavedResult(inbox: inbox, connection: { .isolated }, refresh: refresh, isAwaited: isAwaited, pause: .milliseconds(1))
        }
        // Paid at once, and the server said which result it is.
        let named = PhoneOutcomeInbox(clientProvider: { [api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                                                                  outcomes: [outcome.id: outcome])] in api })
        await saved(named).open(.scored(workoutID: workoutID, resultID: outcome.id))
        #expect(named.presentedDetail == .canonical(outcome))

        // Paid later: it is there on the third time of asking.
        for answer in [.pending(workoutID: workoutID), .scored(workoutID: workoutID, resultID: nil)] as [WorkoutOutbox.Saved] {
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0), outcomes: [outcome.id: outcome])
            let inbox = PhoneOutcomeInbox(clientProvider: { api }), late = try phoneOutcomeList([outcome], unseenCount: 1)
            var asked = 0
            await saved(inbox, refresh: {
                asked += 1
                if asked == 3 { await api.setUnseen(late) }
                await inbox.refresh()
            }).open(answer)
            #expect(asked == 3)
            #expect(inbox.presentedDetail == .canonical(outcome))
        }
    }

    @Test("It opens nothing over a player who has gone on, nor for a workout that was not sent")
    func savedResultStaysAway() async throws {
        let outcome = try phoneOutcomeFixture(), workoutID = try #require(outcome.workoutID), list = try phoneOutcomeList([outcome], unseenCount: 1)
        let api = PhoneOutcomeAPIFake(unseen: list, outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        var isOpen = true
        let saved = SavedResult(inbox: inbox, connection: { .isolated }, refresh: {
            await inbox.refresh()
            isOpen = false
        }, isAwaited: { isOpen }, pause: .milliseconds(1))
        await saved.open(.waitingForSignal)
        await saved.open(.setAside(UnsentWorkout.invalid))
        #expect(isOpen)
        await saved.open(.pending(workoutID: workoutID))
        #expect(!isOpen && inbox.presentedDetail == nil)
    }

    @Test("A result another screen shows raises no banner and opens nothing, and that screen may mark it seen")
    func shownElsewhere() async throws {
        let outcome = try phoneOutcomeFixture()
        for launches in [false, true] {
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0), outcomes: [outcome.id: outcome])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            if !launches { await inbox.refresh(evaluateLaunchRule: true) }
            inbox.shownElsewhere = outcome.id
            await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
            await inbox.refresh(evaluateLaunchRule: launches)
            #expect(inbox.banner == nil && inbox.presentedDetail == nil && !inbox.isShowingInbox)
            #expect(inbox.launchRule == .none)
            await inbox.renderCanonicalForTest(outcome)
            #expect(await api.markedEventIDs() == [outcome.id])
            #expect(inbox.unseenCount == 0)
        }
    }

    @Test("A banner that is up goes when another screen takes its result over")
    func shownElsewhereTakesTheBanner() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0), outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        #expect(inbox.banner == .canonical(outcome))
        inbox.shownElsewhere = outcome.id
        #expect(inbox.banner == nil)
    }
}
