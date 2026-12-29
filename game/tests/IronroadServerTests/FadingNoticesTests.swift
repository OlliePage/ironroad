import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Logging
import Testing

@testable import IronroadServer

@Suite("Notices about fading are worded when they are sent")
struct FadingNoticesTests {
    private static let now = Date(timeIntervalSince1970: 1_798_394_400)
    private static let eventID = "evt_" + String(repeating: "0", count: 31) + "1"

    private static func claim(_ category: WorkoutOutcomePresentationCategory, _ identifier: WorkoutOutcomeCategoryIdentifier, icon: WorkoutOutcomeIconToken,
                              notice: LevelUpNotificationPreview? = nil, all: [LevelUpNotificationPreview] = [], owner: UserID? = .owner) -> ClaimedPushDelivery {
        ClaimedPushDelivery(deliveryID: "delivery", eventID: eventID, installationID: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", platform: .ios,
            environment: .sandbox, topic: PushPlatform.ios.topic, token: try! PushToken(hexadecimal: "01020304"), registrationRevision: 1,
            apnsID: UUID(), collapseID: eventID,
            presentation: WorkoutOutcomePresentationPayload(contentVersion: 1, category: category, categoryIdentifier: identifier,
                title: notice?.title ?? "As queued", body: notice?.body ?? "Queued words.", iconToken: icon,
                actionIdentifier: category == .levelUp ? .viewLevels : category == .decayWarning ? .viewSkill : .viewWorkout,
                actionTitle: "View workout", route: .workoutOutcome),
            terminalAt: now, expiresAt: now.addingTimeInterval(3_600), leaseID: UUID(), attempt: 1,
            levelUpNotification: notice, levelUpNotices: all, owner: owner)
    }

    private static func notices(_ store: FadingStore) -> FadingNotices {
        FadingNotices(decay: store, holding: { _ in [HoldingWorkout(id: "routine:b", title: "Pull B", skills: [.back], lastDoneAt: nil)] }, now: { now })
    }

    @Test("A summary says what the workout saved, on the phone and on the Watch alike")
    func summary() async throws {
        let store = FadingStore(payload: .init(saved: [.init(skill: .chest, levelBefore: 54, levelAfter: 56, bestLevel: 56)],
                                               stillFading: [.init(skill: .back, levelsLost: 0)]))
        let sent = try await Self.notices(store).worded(Self.claim(.workoutSummary, .workoutSummary, icon: .adventureLog))
        #expect(sent.presentation.title == "Chest is back to 56")
        #expect(sent.presentation.body == "Push A saved Chest. 1 skill is still in atrophy.")
        #expect(sent.presentation.route == .workoutOutcome && sent.owner == .owner)
    }

    @Test("Of several level-ups only the first tells of the saving, and its two copies of the words agree")
    func levelUps() async throws {
        let store = FadingStore(payload: .init(saved: [.init(skill: .chest, levelBefore: 56, levelAfter: 57, bestLevel: 56)], stillFading: []))
        let all = try [Skill.chest, .triceps].map { try LevelUpNotificationContent.make(eventID: Self.eventID, skill: $0, finalLevel: 57) }
        let first = try await Self.notices(store).worded(Self.claim(.levelUp, .levelUp, icon: .skill(.chest), notice: all[0], all: all))
        #expect(first.presentation.title == all[0].title)
        #expect(first.presentation.body == all[0].body + " Push A saved Chest. Nothing is in atrophy now.")
        #expect(first.levelUpNotification?.body == first.presentation.body && first.levelUpNotices.first == first.levelUpNotification)
        let second = Self.claim(.levelUp, .levelUp, icon: .skill(.triceps), notice: all[1], all: all)
        #expect(try await Self.notices(store).worded(second) == second)
    }

    @Test("A notice goes as it was queued when nothing was saved, nobody owns it, or the history cannot be read")
    func asQueued() async throws {
        let claim = Self.claim(.workoutSummary, .workoutSummary, icon: .adventureLog)
        #expect(try await Self.notices(FadingStore(payload: .init(saved: [], stillFading: []))).worded(claim) == claim)
        let orphan = Self.claim(.workoutSummary, .workoutSummary, icon: .adventureLog, owner: nil)
        #expect(try await Self.notices(FadingStore(payload: nil)).worded(orphan) == orphan)

        let provider = RecordingProvider()
        let broken = FadingNoticeProvider(sendingThrough: provider, notices: Self.notices(FadingStore(payload: nil, isBroken: true)), logger: Logger(label: "test"))
        #expect(await broken.send(claim) == .accepted)
        #expect(await provider.sent == [claim])
    }

    @Test("The weekly warning is worded from today's standing, and keeps its icon on the soonest drop")
    func warning() async throws {
        let store = FadingStore(payload: nil, drops: [.back: [Self.now.addingTimeInterval(86_400 * 1.5)], .chest: [Self.now.addingTimeInterval(86_400 * 9)]])
        let queued = Self.claim(.decayWarning, .decayWarning, icon: .skill(.chest))
        let sent = try await Self.notices(store).worded(queued)
        #expect(sent.presentation.title == "Back drops to 49 on Tuesday")
        #expect(sent.presentation.body == "Pull B holds it.")
        #expect(sent.presentation.iconToken == .skill(.back))
        // Trained since it was queued: nothing left to warn of, so nothing is claimed anew.
        #expect(try await Self.notices(FadingStore(payload: nil, drops: [:])).worded(queued) == queued)
    }

    @Test("A result names the next workout while it is fresh, and never for an old one")
    func next() async throws {
        let fading = WorkoutSavedPayload(saved: [], stillFading: [.init(skill: .back, levelsLost: 0)])
        let fresh = try await Self.notices(FadingStore(payload: fading, drops: [.back: [Self.now.addingTimeInterval(86_400)]])).saved(eventID: Self.eventID, for: .owner)
        #expect(fresh?.payload.next?.title == "Pull B" && fresh?.payload.next?.skills == [.back])
        let old = try await Self.notices(FadingStore(payload: fading, endedAt: Self.now.addingTimeInterval(-86_400 * 3))).saved(eventID: Self.eventID, for: .owner)
        #expect(old?.payload == fading)
    }

    private struct FadingStore: DecayDigestStore {
        struct Broken: Error {}
        let payload: WorkoutSavedPayload?
        var drops: [Skill: [Date]] = [:]
        var endedAt = FadingNoticesTests.now
        var isBroken = false

        func evaluate(at: Date, for user: UserID) async throws -> DecayDigestEvaluation { .silent }
        func saved(eventID: String, for user: UserID) async throws -> WorkoutSavedFacts? {
            if isBroken { throw Broken() }
            return payload.map { .init(workoutTitle: "Push A", endedAt: endedAt, payload: $0) }
        }
        func skillsSnapshot(at now: Date, for user: UserID) async throws -> DecaySkillSnapshot? {
            let totals = drops.keys.map { SkillTotals(skill: $0, earned: Double(LevelCurve.xp(forLevel: 50)), granted: 0) }
            let xp = Double(LevelCurve.xp(forLevel: 50))
            return try DecaySkillSnapshot(totals: totals, forecast: .init(generatedAt: now, skills: [.init(skill: .chest, totalXPBefore: xp, totalXPAfter: xp, levelBefore: 50, levelAfter: 50)]),
                                          decayStartsAt: drops.mapValues { _ in now.addingTimeInterval(-86_400) }, dropDates: drops)
        }
    }

    private actor RecordingProvider: PushProvider {
        var sent: [ClaimedPushDelivery] = []
        func send(_ delivery: ClaimedPushDelivery) -> PushDeliveryResult { sent.append(delivery); return .accepted }
    }
}
