import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Persistent notification tray")
struct PhoneNotificationArchiveTests {
    @Test func acknowledgementReadAndClearAreSeparateAndSurviveRelaunch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: directory))
        await inbox.refresh()
        await inbox.renderCanonicalForTest(outcome)
        #expect(inbox.items.isEmpty)
        #expect(inbox.notifications.map(\.id) == [outcome.id])
        #expect(inbox.unreadNotificationCount == 1)
        inbox.markAllNotificationsRead()
        #expect(inbox.notifications.count == 1)
        #expect(inbox.unreadNotificationCount == 0)
        let restored = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: directory))
        #expect(restored.notifications.count == 1)
        #expect(restored.unreadNotificationCount == 0)
        let receiptsBefore = await api.markedEventIDs()
        restored.clearNotifications()
        #expect(restored.notifications.isEmpty)
        restored.undoClearNotifications()
        #expect(restored.notifications.count == 1)
        restored.clearNotifications()
        let cleared = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: directory))
        await cleared.refresh()
        #expect(cleared.notifications.isEmpty, "An old server response cannot resurrect a cleared entry")
        #expect(Set(await api.markedEventIDs()) == Set(receiptsBefore), "Acknowledgement is idempotent; clearing never deletes a workout")
    }

    @Test func aHistoryWriteFailureCannotAcknowledgeAndLoseANewNotification() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("A file blocks the history directory".utf8).write(to: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: directory))
        await inbox.refresh()
        await inbox.renderCanonicalForTest(outcome)
        #expect(await api.markedEventIDs().isEmpty)
        #expect(inbox.notificationHistoryError != nil)
        try FileManager.default.removeItem(at: directory)
        await inbox.refresh()
        await inbox.renderCanonicalForTest(outcome)
        #expect(inbox.notifications.count == 1)
        #expect(await api.markedEventIDs() == [outcome.id])
    }

    @Test func openingMarksReadWithoutRemovingAndScopesStaySeparate() async throws {
        let archive = PhoneNotificationArchive()
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        var identity = PhoneOutcomeConnectionIdentity(readScope: "one", configurationVersion: 0)
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { identity }, notificationArchive: archive)
        await inbox.refresh()
        inbox.openNotification(.outcome(outcome))
        #expect(inbox.unreadNotificationCount == 0)
        #expect(inbox.notifications.count == 1)
        #expect(inbox.presentedDetail?.id == outcome.id)
        identity = .init(readScope: "two", configurationVersion: 1)
        inbox.clearNotifications() // A stale view cannot clear the previous account.
        inbox.connectionDidChange(identity)
        #expect(inbox.notifications.isEmpty)
        identity = .init(readScope: "one", configurationVersion: 2)
        inbox.connectionDidChange(identity)
        #expect(inbox.notifications.count == 1)
        #expect(inbox.unreadNotificationCount == 0)
    }

    @Test func undoPreservesNotificationsArrivingAfterClear() async throws {
        let first = try phoneOutcomeFixture()
        let second = try phoneOutcomeFixture(id: phoneEventID(2), finalizedAt: Date(timeIntervalSince1970: 200))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([first], unseenCount: 1), outcomes: [second.id: second])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        inbox.clearNotifications()
        await inbox.handle(userInfo: phonePushPayload(eventID: second.id), origin: .foreground)
        inbox.undoClearNotifications()
        #expect(inbox.notifications.map(\.id) == [second.id, first.id])
    }
}
