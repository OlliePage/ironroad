import Foundation
import IronroadCore
import Testing
@testable import Ironroad

private let workout = "ironroad-11111111-1111-4111-8111-111111111111"

/// The result of a workout saved here belongs to its finish: it is given once,
/// by whichever way it comes, and shown nowhere else while the finish is up.
@MainActor
@Suite("The result a finish has claimed")
struct PhoneClaimedResultTests {
    enum Route: CaseIterable, Sendable { case refresh, push, answer }

    private func result(_ index: Int = 1, of workoutID: String = workout, forged: Bool = false, seen: Bool = false, pets: [Skill] = []) throws -> WorkoutOutcomePayload {
        let finalized = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 60).rounded())
        return try phoneOutcomeFixture(id: phoneEventID(index), finalizedAt: finalized, seenAt: seen ? finalized.addingTimeInterval(30) : nil,
                                       kinetics: forged ? Kinetics.forge(xp: 497.562, bankedUnits: 0) : nil, workoutID: workoutID, petWins: pets)
    }

    /// The server as it is before the workout is sent.
    private func server(_ results: WorkoutOutcomePayload...) throws -> PhoneOutcomeAPIFake {
        PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                            outcomes: Dictionary(uniqueKeysWithValues: results.map { ($0.id, $0) }))
    }

    private func archive() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    /// An app that has been open for a while, with the finish up.
    private func finish(_ api: PhoneOutcomeAPIFake) async -> PhoneOutcomeInbox {
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)
        inbox.claimResult(workoutID: workout)
        return inbox
    }

    private func bring(_ result: WorkoutOutcomePayload, by route: Route, to inbox: PhoneOutcomeInbox) async {
        switch route {
        case .refresh: await inbox.refresh()
        case .push: await inbox.handle(userInfo: phonePushPayload(eventID: result.id), origin: .foreground)
        case .answer: #expect(await inbox.fetchClaimedResult(eventID: result.id))
        }
    }

    @Test(arguments: Route.allCases, [nil, .refresh, .push, .answer] as [Route?])
    func everyRouteGivesOneClaimedResult(first: Route, then second: Route?) async throws {
        let result = try result()
        let api = try server(result)
        let inbox = await finish(api)
        await api.setUnseen(try phoneOutcomeList([result], unseenCount: 1))
        for route in [first, second].compactMap({ $0 }) { await bring(result, by: route, to: inbox) }
        #expect(inbox.claimedResult == PhoneClaimedResult(outcome: result, pours: true))
        #expect(inbox.banner == nil && inbox.presentedDetail == nil && !inbox.isShowingInbox)
        #expect(inbox.items.isEmpty && inbox.unseenCount == 0)
    }

    @Test func anotherWorkoutStillHasItsBanner() async throws {
        let mine = try result(), other = try result(2, of: "workout-2")
        let api = try server(mine, other)
        let inbox = await finish(api)
        await api.setUnseen(try phoneOutcomeList([mine, other], unseenCount: 2))
        await inbox.refresh()
        #expect(inbox.banner?.id == other.id && inbox.unseenCount == 1)
        #expect(inbox.claimedResult?.outcome == mine)
    }

    @Test func launchDoesNotOpenAClaimedResult() async throws {
        let result = try result()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([result], unseenCount: 1), outcomes: [result.id: result])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        inbox.claimResult(workoutID: workout)
        await inbox.refresh(evaluateLaunchRule: true)
        #expect(inbox.launchRule == .none && inbox.presentedDetail == nil && inbox.banner == nil)
        #expect(inbox.claimedResult?.pours == true)
    }

    @Test func aTappedNoticeLeavesTheFinishAlone() async throws {
        let result = try result()
        let inbox = await finish(try server(result))
        for _ in 0..<2 {
            await inbox.handle(userInfo: phonePushPayload(eventID: result.id), origin: .response)
            #expect(inbox.presentedDetail == nil && inbox.claimedResult?.outcome == result)
        }
    }

    @Test func renderingTheClaimedResultMarksItSeenOnce() async throws {
        let result = try result()
        let api = try server(result)
        let inbox = await finish(api)
        #expect(await inbox.fetchClaimedResult(eventID: result.id))
        inbox.isOnScreen = { false }
        await inbox.renderCanonicalForTest(result)
        #expect(await api.markedEventIDs().isEmpty)
        inbox.isOnScreen = { true }
        await inbox.acknowledgeShown()
        await inbox.renderCanonicalForTest(result)
        #expect(await api.markedEventIDs() == [result.id])
        #expect(inbox.claimedResult == PhoneClaimedResult(outcome: result, pours: true))
    }

    @Test func aResultSeenOnAnotherDeviceArrivesWithoutAPour() async throws {
        let result = try result(seen: true)
        let api = try server(result)
        let inbox = await finish(api)
        #expect(await inbox.fetchClaimedResult(eventID: result.id))
        #expect(inbox.claimedResult?.pours == false && !inbox.owesPour(result))
        await inbox.renderCanonicalForTest(result)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test func anotherDeviceDoesNotStopAPourUnderWay() async throws {
        let result = try result(forged: true)
        let api = try server(result)
        let inbox = await finish(api)
        await api.setUnseen(try phoneOutcomeList([result], unseenCount: 1))
        await inbox.refresh()
        await api.setOutcome(try self.result(forged: true, seen: true))
        await api.setUnseen(try phoneOutcomeList([], unseenCount: 0))
        await inbox.refresh()
        #expect(await api.outcomeRequestCount() == 1)
        #expect(inbox.claimedResult?.pours == true && inbox.pendingForgeIDs == [result.id])
    }

    @Test(arguments: [false, true])
    func closingBeforeItWasShownGivesTheOrdinaryBanner(itHadCome: Bool) async throws {
        let result = try result()
        let api = try server(result)
        let inbox = await finish(api)
        await api.setUnseen(try phoneOutcomeList([result], unseenCount: 1))
        if itHadCome { await inbox.refresh() }
        inbox.releaseClaim(workoutID: workout)
        #expect(inbox.claimedResult == nil)
        if !itHadCome { await inbox.refresh() }
        #expect(inbox.banner?.id == result.id && inbox.unseenCount == 1)
        #expect(inbox.unreadNotificationCount == 1)
    }

    @Test func closingAfterItWasShownGivesNone() async throws {
        let result = try result()
        let api = try server(result)
        let inbox = await finish(api)
        await api.setUnseen(try phoneOutcomeList([result], unseenCount: 1))
        await inbox.refresh()
        await inbox.renderCanonicalForTest(result)
        inbox.releaseClaim(workoutID: workout)
        await inbox.refresh()
        #expect(inbox.banner == nil && inbox.presentedDetail == nil && inbox.unseenCount == 0)
        // Still in the bell to open again, and not counted there.
        #expect(inbox.notifications.map(\.id) == [result.id] && inbox.unreadNotificationCount == 0)
    }

    // MARK: The feel of a won pet

    @Test func aWonPetIsFeltOnceForItsWorkout() async throws {
        let won = try result(pets: [.chest]), plain = try result(2, of: "workout-2")
        let api = try server(won, plain)
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)
        await api.setUnseen(try phoneOutcomeList([won, plain], unseenCount: 2))
        await inbox.refresh()
        #expect([inbox.celebratesPets(of: won.id), inbox.celebratesPets(of: won.id)] == [true, false])
        #expect(!inbox.celebratesPets(of: plain.id))
        // Read again, it owes nothing more.
        await inbox.refresh()
        #expect(!inbox.celebratesPets(of: won.id))
    }

    /// The forge of Kinetics names no pet, so the result after it still does. A pour names it.
    @Test(arguments: [false, true])
    func onlyAPourSettlesThePet(poured: Bool) async throws {
        let result = try result(forged: true, pets: [.chest])
        let api = try server(result)
        let inbox = await finish(api)
        await api.setUnseen(try phoneOutcomeList([result], unseenCount: 1))
        await inbox.refresh()
        #expect(inbox.pendingForgeIDs == [result.id])
        if poured {
            inbox.finishPour(result.id, identity: inbox.presentationIdentity)
        } else {
            inbox.finishForge(result.id, identity: inbox.presentationIdentity)
        }
        #expect(inbox.pendingForgeIDs.isEmpty)
        #expect(inbox.celebratesPets(of: result.id) == !poured)
    }

    @Test func aPetSeenOnAnotherDeviceIsNotFeltHere() async throws {
        let result = try result(seen: true, pets: [.chest])
        let inbox = await finish(try server(result))
        #expect(await inbox.fetchClaimedResult(eventID: result.id))
        #expect(!inbox.celebratesPets(of: result.id))
    }

    @Test func anotherAccountIsOwedNoPet() async throws {
        let result = try result(pets: [.chest])
        let api = try server(result)
        var identity = PhoneOutcomeConnectionIdentity.isolated
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { identity })
        inbox.claimResult(workoutID: workout)
        #expect(await inbox.fetchClaimedResult(eventID: result.id))
        identity = .init(readScope: "somebody-else", configurationVersion: 1)
        inbox.connectionDidChange(identity)
        #expect(!inbox.celebratesPets(of: result.id))
    }

    @Test func anotherAccountEndsTheClaim() async throws {
        let result = try result()
        let api = try server(result)
        var identity = PhoneOutcomeConnectionIdentity.isolated
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { identity })
        inbox.claimResult(workoutID: workout)
        await api.holdNextOutcome()
        let asking = Task { await inbox.fetchClaimedResult(eventID: result.id) }
        await api.waitForOutcomeRequest()
        identity = .init(readScope: "somebody-else", configurationVersion: 1)
        inbox.connectionDidChange(identity)
        await api.releaseOutcome()
        #expect(await asking.value == false)
        #expect(inbox.claimedResult == nil && inbox.presentedDetail == nil && inbox.banner == nil)
    }

    /// A push the phone could not read the result of puts up a notice of its
    /// own, before anybody knows which workout it is for.
    @Test func aFailedFetchIsQuiet() async throws {
        let result = try result()
        let api = try server(result)
        let inbox = await finish(api)
        await api.setOutcomeError(.transport, eventID: result.id)
        await inbox.handle(userInfo: phonePushPayload(eventID: result.id), origin: .foreground)
        #expect(inbox.banner?.id == result.id)
        #expect(await inbox.fetchClaimedResult(eventID: result.id) == false)
        await inbox.handle(userInfo: phonePushPayload(eventID: result.id), origin: .response)
        #expect(inbox.presentedDetail == nil && inbox.banner == nil && inbox.claimedResult == nil)
        await api.setUnseen(try phoneOutcomeList([result], unseenCount: 1))
        await inbox.refresh()
        #expect(inbox.claimedResult == PhoneClaimedResult(outcome: result, pours: true))
    }

    // MARK: - A pour still owed

    @Test func aPourStillOwedSurvivesARelaunch() async throws {
        let directory = archive()
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try result()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([result], unseenCount: 1), outcomes: [result.id: result])
        func launch() -> PhoneOutcomeInbox { .init(clientProvider: { api }, notificationArchive: .init(directory: directory)) }
        await launch().refresh()
        let second = launch()
        #expect(second.owesPour(result))
        second.finishForge(result.id, identity: second.presentationIdentity)
        #expect(!launch().owesPour(result))
    }

    @Test("Closing after XP was acknowledged still owes the match in the bell", arguments: [false, true])
    func interruptedMatch(hasMatch: Bool) async throws {
        let directory = archive()
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try result(forged: true)
        let api = try server(result)
        func launch() -> PhoneOutcomeInbox { .init(clientProvider: { api }, notificationArchive: .init(directory: directory)) }
        let first = launch()
        first.claimResult(workoutID: workout)
        #expect(await first.fetchClaimedResult(eventID: result.id))
        await first.didRenderFinish(.init(outcome: result, identity: first.presentationIdentity), hasMatch: hasMatch)
        #expect(await api.markedEventIDs() == [result.id])
        first.releaseClaim(workoutID: workout)
        #expect(first.owesPour(result) == hasMatch)

        let second = launch()
        let entry = try #require(second.notifications.first)
        second.openNotification(entry)
        #expect(second.presentedDetail?.id == result.id)
        #expect(second.owesPour(result) == hasMatch)
        second.finishPour(result.id, identity: second.presentationIdentity)
        #expect(!launch().owesPour(result))
    }

    /// The server was never told that it was shown, so it still calls it new.
    @Test func aPourPlayedBeforeTheServerKnewDoesNotPlayAgain() async throws {
        let directory = archive()
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try result()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([result], unseenCount: 1), outcomes: [result.id: result])
        await api.setSeenFailures(10)
        let receipts = MemoryPhoneOutcomeReceiptPersistence()
        func launch() -> PhoneOutcomeInbox {
            .init(clientProvider: { api }, receiptPersistence: receipts, notificationArchive: .init(directory: directory))
        }
        let first = launch()
        first.claimResult(workoutID: workout)
        await first.refresh()
        await first.renderCanonicalForTest(result)
        first.finishForge(result.id, identity: first.presentationIdentity)
        let second = launch()
        await second.refresh()
        #expect(!second.owesPour(result) && second.banner == nil)
    }

    @Test func openedOnTheIPadFirst() async throws {
        let result = try result()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([result], unseenCount: 1), outcomes: [result.id: result])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        #expect(inbox.owesPour(result))
        await api.setOutcome(try self.result(seen: true))
        await api.setUnseen(try phoneOutcomeList([], unseenCount: 0))
        await inbox.refresh()
        #expect(!inbox.owesPour(result))
    }

    @Test func onlyAWorkoutRecordedHereOwesAPour() async throws {
        let run = try result(1, of: "health-1"), another = try result(2, of: "health-2"), hevy = try result(3, of: "workout-1", forged: true)
        let results = [run, another, hevy]
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList(results, unseenCount: 3))
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, recordedRuns: { ["health-1"] })
        await inbox.refresh()
        #expect(results.map { inbox.owesPour($0) } == [true, false, false])
        #expect(inbox.pendingForgeIDs == [run.id, hevy.id])
    }
}
