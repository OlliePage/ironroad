import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// A result is new until one of the player's devices has shown it.
@MainActor
@Suite("Workout results on two devices")
struct PhoneResultsOnTwoDevicesTests {
    private func result(_ index: Int = 1, forged: Bool = true) throws -> WorkoutOutcomePayload {
        try phoneOutcomeFixture(id: phoneEventID(index), finalizedAt: Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 60).rounded()),
                                kinetics: forged ? Kinetics.forge(xp: 497.562, bankedUnits: 0) : nil, workoutID: "workout-\(index)")
    }
    /// After every result here was made, whatever day the test runs on.
    private let opened = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded())

    /// A device that has read these results as new, with the server that holds them.
    private func device(_ results: [WorkoutOutcomePayload], archive: URL? = nil) async throws -> (PhoneOutcomeInbox, PhoneOutcomeAPIFake) {
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList(results, unseenCount: results.count),
                                      outcomes: Dictionary(uniqueKeysWithValues: results.map { ($0.id, $0) }))
        let inbox = archive.map { PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: $0)) }
            ?? PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        return (inbox, api)
    }

    @Test func aResultOpenedOnAnotherDeviceStopsBeingNewHere() async throws {
        let result = try result()
        let (inbox, api) = try await device([result])
        #expect(inbox.pendingForgeIDs == [result.id] && inbox.unreadNotificationCount == 1)
        await api.setOutcome(phoneOutcomeCopy(result, seenAt: opened))
        await api.setUnseen(try phoneOutcomeList([], unseenCount: 0))
        await inbox.refresh()
        #expect(inbox.pendingForgeIDs.isEmpty && inbox.unreadNotificationCount == 0)
        #expect(await api.markedEventIDs().isEmpty)
        await inbox.refresh()
        #expect(await api.outcomeRequestCount() == 1)
    }

    @Test func aTappedNotificationForASeenResultDoesNotForge() async throws {
        let result = try result()
        let (inbox, api) = try await device([result])
        await api.setOutcome(phoneOutcomeCopy(result, seenAt: opened))
        await inbox.handle(userInfo: phonePushPayload(eventID: result.id), origin: .response)
        #expect(inbox.pendingForgeIDs.isEmpty)
        #expect(inbox.presentedDetail?.item?.seenAt == opened)
    }

    @Test func aLongerListProvesNothing() async throws {
        let (inbox, api) = try await device([try result()])
        await api.setUnseen(try phoneOutcomeList([try result(2)], unseenCount: 30))
        await inbox.refresh()
        #expect(await api.outcomeRequestCount() == 0)
    }

    @Test func aDeletedResultIsAskedAboutOnceAndAnUnreachableServerIsAskedAgain() async throws {
        let result = try result()
        let (inbox, api) = try await device([result])
        await api.setUnseen(try phoneOutcomeList([], unseenCount: 0))
        await api.setOutcomeError(.transport, eventID: result.id)
        await inbox.refresh()
        await inbox.refresh()
        #expect(await api.outcomeRequestCount() == 2)
        await api.setOutcomeError(.notFound, eventID: result.id)
        await inbox.refresh()
        await inbox.refresh()
        #expect(await api.outcomeRequestCount() == 3)
    }

    @Test func theForgeStillPlaysOnTheDeviceThatOpenedIt() async throws {
        let result = try result()
        let (inbox, _) = try await device([result])
        inbox.open(result, identity: inbox.presentationIdentity)
        await inbox.renderCanonicalForTest(result)
        #expect(inbox.pendingForgeIDs == [result.id])
        await inbox.refresh()
        #expect(inbox.pendingForgeIDs == [result.id])
    }

    @Test func theBellRemembersItWasSeenAfterARelaunch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try result()
        let (inbox, api) = try await device([result], archive: directory)
        await inbox.renderCanonicalForTest(result)
        let relaunched = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: directory))
        #expect(relaunched.notifications.first?.seenAt != nil)
    }

    @Test func aForgeStillOwedSurvivesARelaunchAndAPlayedOneDoesNotReturn() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try result()
        let (inbox, api) = try await device([result], archive: directory)
        await inbox.renderCanonicalForTest(result)
        await api.setUnseen(try phoneOutcomeList([], unseenCount: 0))
        func relaunch() -> PhoneOutcomeInbox {
            .init(clientProvider: { api }, notificationArchive: .init(directory: directory))
        }
        let second = relaunch()
        await second.refresh()
        second.openNotification(try #require(second.notifications.first))
        #expect(second.pendingForgeIDs == [result.id])
        second.finishForge(result.id, identity: second.presentationIdentity)
        #expect(relaunch().pendingForgeIDs.isEmpty)
    }

    @Test func tappingTheSystemNoticeAfterARelaunchStillForges() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try result()
        let (inbox, api) = try await device([result], archive: directory)
        await inbox.renderCanonicalForTest(result)
        await api.setOutcome(phoneOutcomeCopy(result, seenAt: opened))
        let relaunched = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: directory))
        await relaunched.handle(userInfo: phonePushPayload(eventID: result.id), origin: .response)
        #expect(relaunched.pendingForgeIDs == [result.id])
    }

    @Test func unreadResultsFromBeforeTheUpdateStayNew() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try result()
        try PhoneNotificationArchive(directory: directory).save(
            .init(entries: [.outcome(result)]), scope: PhoneOutcomeConnectionIdentity.isolated.readScope)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                      outcomes: [result.id: phoneOutcomeCopy(result, seenAt: opened)])
        for _ in 0..<2 {
            let inbox = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: directory))
            await inbox.refresh()
            #expect(inbox.unreadNotificationCount == 1 && inbox.pendingForgeIDs == [result.id])
            await inbox.renderCanonicalForTest(result) // Any save writes the new shape.
        }
        #expect(await api.outcomeRequestCount() == 0)
    }

    @Test func aResultThatArrivesInTheNightMakesNothingReadyUntilTheAppIsOpen() async throws {
        let result = try result()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([result], unseenCount: 1), outcomes: [result.id: result])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        let application = PhoneRemoteApplicationFake()
        application.isInBackground = true
        let coordinator = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: .authorized), application: application,
            installation: NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "night-test", inbox: inbox)
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        await coordinator.receive(userInfo: phonePushPayload(eventID: result.id), origin: .foreground)
        #expect(inbox.banner == nil && inbox.pendingForgeIDs.isEmpty)
        #expect(await api.outcomeRequestCount() == 0)
        application.isInBackground = false
        await coordinator.receive(userInfo: phonePushPayload(eventID: result.id), origin: .foreground)
        #expect(inbox.banner?.id == result.id && inbox.pendingForgeIDs == [result.id])
    }

    @Test func aStalledConnectionIsNotAskedAboutEveryResult() async throws {
        let results = try [result(1), result(2), result(3)]
        let (inbox, api) = try await device(results)
        await api.setUnseen(try phoneOutcomeList([], unseenCount: 0))
        for result in results { await api.setOutcomeError(.transport, eventID: result.id) }
        await inbox.refresh()
        #expect(await api.outcomeRequestCount() == 1)
    }

    @Test func clearingAllThenUndoingLeavesAResultNewWithItsForge() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try result()
        let (inbox, api) = try await device([result], archive: directory)
        inbox.clearNotifications()
        await inbox.refresh()
        #expect(await api.markedEventIDs() == [result.id])
        await api.setOutcome(phoneOutcomeCopy(result, seenAt: opened))
        inbox.undoClearNotifications()
        let relaunched = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: directory))
        for device in [inbox, relaunched] {
            await device.refresh()
            #expect(device.unreadNotificationCount == 1 && device.pendingForgeIDs == [result.id])
        }
        #expect(await api.outcomeRequestCount() == 0)
    }

    @Test func aResultShownHereWhileTheListWasOnItsWayKeepsItsForge() async throws {
        let result = try result()
        let (inbox, api) = try await device([result])
        await api.setUnseen(try phoneOutcomeList([], unseenCount: 0))
        await api.holdNextList()
        let refresh = Task { await inbox.refresh() }
        await api.waitForListRequest()
        await inbox.renderCanonicalForTest(result)
        #expect(await api.markedEventIDs() == [result.id])
        await api.setOutcome(phoneOutcomeCopy(result, seenAt: opened))
        await api.releaseList()
        await refresh.value
        #expect(inbox.pendingForgeIDs == [result.id] && inbox.unreadNotificationCount == 1)
    }

    @Test func aListMadeBeforeAResultWasSeenDoesNotMakeItNewAgain() async throws {
        let result = try result()
        let (inbox, api) = try await device([result])
        await api.holdNextList()
        let refresh = Task { await inbox.refresh() }
        await api.waitForListRequest()
        await inbox.renderCanonicalForTest(result)
        await api.setOutcome(phoneOutcomeCopy(result, seenAt: opened))
        await api.releaseList()
        await refresh.value
        await api.setUnseen(try phoneOutcomeList([], unseenCount: 0))
        await inbox.refresh()
        #expect(inbox.pendingForgeIDs == [result.id] && inbox.unreadNotificationCount == 1)
    }

    @Test func aBannerMadeInTheBackgroundIsNotSeen() async throws {
        let result = try result()
        let (inbox, api) = try await device([result])
        inbox.isOnScreen = { false }
        await inbox.renderCanonicalForTest(result)
        #expect(await api.markedEventIDs().isEmpty)
        inbox.isOnScreen = { true }
        await inbox.acknowledgeShown()
        #expect(await api.markedEventIDs() == [result.id])
    }
}
