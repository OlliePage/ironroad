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

    /// The server reports a deletion only when it changed a level, so the Log
    /// tells the bell itself. A page read before it can still list the result.
    @Test func deletingAWorkoutTakesItsResultOutOfTheBell() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let deleted = try phoneOutcomeFixture()
        let kept = try phoneOutcomeFixture(id: phoneEventID(2), workoutID: "workout-2")
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([deleted, kept], unseenCount: 2))
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: directory))
        await inbox.refresh()
        #expect(inbox.unreadNotificationCount == 2)
        inbox.workoutWasDeleted("workout-1")
        #expect(inbox.notifications.map(\.id) == [kept.id])
        #expect(inbox.items.map(\.id) == [kept.id])
        #expect(inbox.unseenCount == 1)
        #expect(inbox.banner?.id == kept.id)
        await inbox.refresh()
        #expect(inbox.notifications.map(\.id) == [kept.id])
        let relaunched = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: .init(directory: directory))
        await relaunched.refresh()
        #expect(relaunched.notifications.map(\.id) == [kept.id])
    }

    /// Neither a page read just before the deletion nor undoing a clear brings
    /// a deleted workout's result back.
    @Test func aDeletedWorkoutsResultStaysOutOfTheBell() async throws {
        let first = try phoneOutcomeFixture()
        let second = try phoneOutcomeFixture(id: phoneEventID(2), workoutID: "workout-2")
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([first, second], unseenCount: 2))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        inbox.workoutWasDeleted("workout-1")
        await inbox.refresh()
        #expect(inbox.notifications.map(\.id) == [second.id])
        inbox.clearNotifications()
        inbox.workoutWasDeleted("workout-2")
        inbox.undoClearNotifications()
        #expect(inbox.notifications.isEmpty)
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

    /// The tray never fetches a seen result again, so a ride that was stored as
    /// if it had changed nothing is put right from the tray's own copy.
    @Test func aFlatRideSavedEarlierOpensWithTheLevelsItRaised() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let saved = try rideOutcome(enduranceBefore: 21_614)
        try PhoneNotificationArchive(directory: directory)
            .save(.init(entries: [.outcome(saved)], readIDs: [saved.id]), scope: "one")
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let inbox = PhoneOutcomeInbox(clientProvider: { api },
            identityProvider: { .init(readScope: "one", configurationVersion: 0) },
            notificationArchive: .init(directory: directory))
        await inbox.refresh()
        #expect(inbox.unreadNotificationCount == 0)
        #expect(inbox.banner == nil)
        inbox.openNotification(try #require(inbox.notifications.first))
        let restored = try rideOutcome(enduranceBefore: 5_070)
        #expect(restored.progression?.levelIncreases.map { [$0.levelBefore, $0.levelAfter] } == [[21, 34]])
        #expect(inbox.presentedDetail == .canonical(restored))
        #expect(inbox.unreadNotificationCount == 0)
        #expect(inbox.banner == nil)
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

/// An Apple Health ride worth 16,544 Endurance XP that left the skill on
/// 21,614. Flat when `enduranceBefore` is that same total.
private func rideOutcome(enduranceBefore: Double) throws -> WorkoutOutcomePayload {
    let finalizedAt = Date(timeIntervalSince1970: 1_100)
    let rows = Skill.allCases.map { skill in
        let (before, after): (Double, Double) = skill == .endurance ? (enduranceBefore, 21_614) : (0, 0)
        return WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: before, totalXPAfter: after,
            levelBefore: LevelCurve.level(forXP: Int(before)), levelAfter: LevelCurve.level(forXP: Int(after)))
    }
    return try WorkoutOutcomePayload(schemaVersion: 2, id: phoneEventID(92), source: .healthKit,
        sourceWorkoutID: "activity-health-ride", workoutID: "activity-health-ride", workoutTitle: "Cycling",
        occurredAt: finalizedAt.addingTimeInterval(-100), finalizedAt: finalizedAt,
        energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: 16_544, totalLevelBefore: rows.reduce(0) { $0 + $1.levelBefore },
        totalLevelAfter: rows.reduce(0) { $0 + $1.levelAfter },
        skillAwards: rows.filter { $0.skill == .endurance }.map {
            .init(skill: $0.skill, xpAwarded: 16_544, totalXPBefore: $0.totalXPBefore, totalXPAfter: $0.totalXPAfter,
                  levelBefore: $0.levelBefore, levelAfter: $0.levelAfter)
        },
        reward: nil,
        presentation: .init(contentVersion: 2, category: .workoutSummary, categoryIdentifier: .workoutSummary,
            title: "Workout scored", body: "16,544 XP earned from Cycling.", iconToken: .adventureLog,
            actionIdentifier: .viewWorkout, actionTitle: "View workout", route: .workoutOutcome),
        seenAt: finalizedAt.addingTimeInterval(10), progression: .init(asOf: finalizedAt, skills: rows)).validated()
}
