import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@preconcurrency import UserNotifications
@testable import Ironroad

@MainActor
@Suite("Independent Watch workout reads", .serialized)
struct WatchIndependentReadTests {
    @Test("A saved connection change immediately retires visible history")
    func savedConnectionClearsHistoryBeforeAnotherRead() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let model = WatchWorkoutListViewModel(settings: fixture.settings,
            request: { _, _ in watchHistoryReadFixture() })
        await model.refresh()
        #expect(model.workouts.map(\.id) == ["watch-workout"])
        #expect(fixture.settings.save(serverURLString: "https://other-watch.invalid",
            readKey: "other-watch-read", appWriteKey: "", notificationWriteKey: ""))
        #expect(model.workouts.isEmpty)
        #expect(!model.hasLoadedOnce)
    }

    @Test("A cancelled history read cannot publish after its Watch owner exits")
    func cancelledHistoryCannotPublish() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let read = HeldWatchRead(watchHistoryReadFixture())
        let model = WatchWorkoutListViewModel(settings: fixture.settings,
            request: { _, _ in await read.get() })
        let task = Task { await model.refresh() }
        try await read.waitUntilCalled()
        task.cancel()
        await read.release()
        await task.value
        #expect(model.workouts.isEmpty)
        #expect(!model.hasLoadedOnce)
        #expect(!model.isLoading)
    }

    @Test("A held detail from another saved Watch connection is rejected")
    func heldDetailCannotCrossSavedConnection() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let read = HeldWatchRead(watchDetailReadFixture())
        let model = WatchWorkoutDetailViewModel(workoutID: "watch-workout", settings: fixture.settings,
            request: { _, _, _ in await read.get() })
        let task = Task { await model.refresh() }
        try await read.waitUntilCalled()
        #expect(fixture.settings.save(serverURLString: "https://other-watch.invalid",
            readKey: "other-watch-read", appWriteKey: "", notificationWriteKey: ""))
        await read.release()
        await task.value
        #expect(model.detail == nil)
        #expect(model.errorMessage == nil)
        #expect(!model.isLoading)
    }
}

@MainActor
private struct WatchReadFixture {
    let settings: ConnectionSettings
    let suite = "watch-native-reads-\(UUID().uuidString)"
    init() {
        let defaults = UserDefaults(suiteName: suite)!
        settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        _ = settings.save(serverURLString: "https://watch-read.invalid", readKey: "watch-read-fixture",
            appWriteKey: "", notificationWriteKey: "watch-notification-fixture")
    }
    func clean() { UserDefaults.standard.removePersistentDomain(forName: suite) }
}

private actor HeldWatchRead<Value: Sendable> {
    let value: Value
    private var called = false
    private var continuation: CheckedContinuation<Value, Never>?
    init(_ value: Value) { self.value = value }
    func get() async -> Value {
        called = true
        return await withCheckedContinuation { continuation = $0 }
    }
    func release() { continuation?.resume(returning: value); continuation = nil }
    func waitUntilCalled() async throws {
        let deadline = Date().addingTimeInterval(5)
        while !called && Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(called)
    }
}

private func watchHistoryReadFixture() -> WorkoutListPayload {
    .init(workouts: [.init(id: "watch-workout", title: "Watch workout", startedAt: nil,
        endedAt: Date(timeIntervalSince1970: 1_800_000_000), exerciseCount: 1,
        attributions: [.init(skill: .chest, xp: 83)], detailsAvailable: true)])
}

private func watchDetailReadFixture() -> WorkoutDetailPayload {
    .init(id: "watch-workout", title: "Watch workout", startedAt: nil,
        endedAt: Date(timeIntervalSince1970: 1_800_000_000),
        attributions: [.init(skill: .chest, xp: 83)], exercises: [],
        detailsAvailable: true, detailMessage: nil)
}

@Suite("Watch outcome facts")
struct WatchOutcomeFactsTests {
    @Test("Haptics distinguish zero XP, an ordinary result, and a level transition")
    func hapticSelection() throws {
        #expect(WatchOutcomeFeedback.haptic(for: try watchZeroOutcome()) == .none)
        #expect(WatchOutcomeFeedback.haptic(for: try watchOrdinaryOutcome()) == .success)
        #expect(WatchOutcomeFeedback.haptic(for: try watchLevelOutcome()) == .levelUp)
    }

    @Test("Schema two level-up haptic includes an actual collateral skill increase")
    func collateralLevelHaptic() throws {
        let outcome = try watchCurrentStatsOutcome()
        #expect(outcome.skillAwards.allSatisfy { $0.levelAfter == $0.levelBefore })
        #expect(outcome.progression?.levelIncreases.map(\.skill) == [.endurance])
        #expect(WatchOutcomeFeedback.haptic(for: outcome) == .levelUp)
    }

    @Test("Raw workout XP is separate from signed and collateral current Stats")
    func rawAwardAndCurrentStatsRemainSeparate() throws {
        let outcome = try watchCurrentStatsOutcome()
        let facts = WatchProgressionFacts(item: .outcome(outcome))
        #expect(facts.workoutXP == 250)
        #expect(outcome.skillAwards.map(\.xpAwarded) == [250])
        #expect(facts.stats.map(\.skill) == [.chest, .endurance, .prayer])
        #expect(facts.stats.map(\.xpChange) == [5, 100, -100])
        #expect(facts.stats.map(\.levelChange) == [0, 1, -1])
        #expect(facts.snapshotAt == outcome.finalizedAt)
        #expect(facts.revealsWorkout)
    }

    @Test("Decreases never trigger a level-up haptic even with a positive raw award")
    func decreasingStatsAreNotALevelUp() throws {
        let outcome = try watchCurrentStatsOutcome(collateralIncrease: false)
        #expect(outcome.totalLevelAfter < outcome.totalLevelBefore)
        #expect(WatchOutcomeFeedback.haptic(for: outcome) == .success)
    }

    @Test("Corrections have immediate neutral facts and no workout XP or celebration")
    func correctionFactsAreNeutral() throws {
        let correction = try watchCorrection()
        let item = ProgressionInboxItem.correction(correction)
        let facts = WatchProgressionFacts(item: item)
        #expect(!facts.revealsWorkout)
        #expect(facts.workoutXP == nil)
        #expect(facts.stats.map(\.levelChange) == [-1, 1])
        #expect(facts.stats.map(\.xpChange) == [-100, 100])
        #expect(WatchOutcomeFeedback.haptic(for: item) == .none)
        #expect(item.presentation == correction.presentation)
    }

    @Test("Native Watch Stats components render visible pixels for visual inspection")
    @MainActor
    func renderCurrentStatsAndCorrectionLayouts() throws {
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .denied), application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(), installation: NotificationInstallation(
                platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test"
        )
        let samples: [(String, ProgressionInboxItem)] = [
            ("watch-current-stats.png", .outcome(try watchCurrentStatsOutcome())),
            ("watch-correction.png", .correction(try watchCorrection()))
        ]
        for (name, item) in samples {
            let screen = WatchWorkoutOutcomeScreen(
                presentation: .canonical(.init(item: item, generation: 0, id: UUID())),
                coordinator: coordinator, onAction: { _ in }
            )
            // ImageRenderer does not draw Watch ScrollView backing views.
            // Export the actual shared Stats component and reject blank images.
            let content = screen.currentStats(WatchProgressionFacts(item: item))
            .environment(\.colorScheme, .dark)
            .frame(width: 198, height: 242)
            .background(IronroadStyle.background)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 396 && image.height == 484)
            let data = try #require(image.dataProvider?.data)
            let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
            let colours = Set(stride(from: 0, to: bytes.count - 3, by: 4).map { bytes[$0..<($0 + 4)] })
            #expect(colours.count > 20)
            let directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let output = directory.appendingPathComponent(name)
            let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
    }

    @Test("Arbitrary valid stored presentation copy passes through unchanged")
    func frozenCopyPassesThrough() throws {
        let presentation = WorkoutOutcomePresentationPayload(
            contentVersion: 91,
            category: .levelUp,
            categoryIdentifier: .levelUp,
            title: "Server words ✦ exactly",
            body: "A peculiar but valid frozen sentence; 1 → 4.",
            iconToken: .skill(.chest),
            actionIdentifier: .viewLevels,
            actionTitle: "Stored action copy",
            route: .workoutOutcome
        )
        let outcome = try watchLevelOutcome(presentation: presentation)
        let facts = WatchProgressionFacts(item: .outcome(outcome))
        #expect(facts.item.presentation == presentation)
        #expect(facts.item.presentation.title == "Server words ✦ exactly")
        #expect(facts.item.presentation.actionTitle == "Stored action copy")
    }
}

@MainActor
@Suite("Watch parchment presentation")
struct WatchLevelUpMessageTests {
    @Test("Only canonical actual increases produce ordered Watch congratulations")
    func canonicalGainFacts() throws {
        let legacy = WatchLevelUpGain.gains(in: .outcome(try watchLevelOutcome()))
        #expect(legacy.map(\.skill) == [.chest, .triceps])
        #expect(legacy.map(\.before) == [1, 1])
        #expect(legacy.map(\.after) == [4, 2])
        #expect(legacy[0].congratulations == "Congratulations!")
        #expect(legacy[1].newLevel == "Your Triceps level is now 2.")
        let current = WatchLevelUpGain.gains(in: .outcome(try watchCurrentStatsOutcome()))
        #expect(current.map(\.skill) == [.endurance])
        #expect(current[0].congratulations == "Congratulations!")
        #expect(WatchLevelUpGain.gains(in: .outcome(try watchCurrentStatsOutcome(collateralIncrease: false))).isEmpty)
        #expect(WatchLevelUpGain.gains(in: .outcome(try watchOrdinaryOutcome())).isEmpty)
        #expect(WatchLevelUpGain.gains(in: .outcome(try watchZeroOutcome())).isEmpty)
        #expect(WatchLevelUpGain.gains(in: .correction(try watchCorrection())).isEmpty)
    }

    @Test("A large jump produces one complete card per skill, with all receipt facts available")
    func largeJumpHasOneMaximumLevelCard() throws {
        let outcome = try watchMaximumLevelOutcome()
        let gains = WatchLevelUpGain.gains(in: .outcome(outcome))
        #expect(gains.map(\.skill) == [.chest, .triceps])
        #expect(gains.map(\.newLevel) == ["Your Chest level is now 30.", "Your Triceps level is now 12."])
        #expect(gains.allSatisfy { $0.congratulations == "Congratulations!" })
        let facts = WatchProgressionFacts(item: .outcome(outcome))
        #expect(facts.workoutXP == outcome.totalXP)
        #expect(facts.item.workoutOutcome?.skillAwards == outcome.skillAwards)
    }

    @Test("Same-ID upgrades expose the new messages and full Stats without paging state")
    func sameIDUpgradeHasImmediateFacts() throws {
        let original = try watchOrdinaryOutcome(id: watchEventID(82))
        #expect(WatchLevelUpGain.gains(in: .outcome(original)).isEmpty)
        let upgraded = try watchCurrentStatsOutcome(id: original.id)
        #expect(WatchLevelUpGain.gains(in: .outcome(upgraded)).map(\.skill) == [.endurance])
        let facts = WatchProgressionFacts(item: .outcome(upgraded))
        #expect(facts.workoutXP == 250)
        #expect(facts.stats.map(\.xpChange) == [5, 100, -100])
        #expect(facts.stats.map(\.levelChange) == [0, 1, -1])
        let seen = watchOutcomeCopy(upgraded, seenAt: Date())
        #expect(WatchLevelUpGain.gains(in: .outcome(seen)) == WatchLevelUpGain.gains(in: .outcome(upgraded)))
    }

    @Test("A notification update replaces artwork and invalid metadata keeps ordinary text")
    func notificationPreviewFallsBackWithoutInferringFacts() throws {
        let state = WatchLevelUpNotificationState()
        let content = try watchLevelUpNotificationContent()
        state.receive(content)
        #expect(state.preview?.skill == .chest)
        #expect(state.preview?.title == content.title)
        #expect(state.preview?.body == content.body)
        #expect(state.preview?.finalLevel == 30)
        let firstID = state.preview?.notificationID
        state.receive(try watchLevelUpNotificationContent(skill: .triceps, level: 2))
        #expect(state.preview?.body == "Your Triceps level is now 2.")
        #expect(state.preview?.notificationID != firstID)
        #expect(state.preview?.eventID == watchEventID(81))
        state.receive(content)
        content.userInfo["icon_token"] = "skill.unrecognised"
        content.body = "Chest level 99 is only text, never a new canonical fact."
        state.receive(content)
        #expect(state.preview == nil)
        #expect(state.envelope.body == content.body)
        content.userInfo["icon_token"] = "skill.endurance"
        content.categoryIdentifier = WorkoutOutcomeCategoryIdentifier.correction.rawValue
        state.receive(content)
        #expect(state.preview == nil)
        content.categoryIdentifier = WorkoutOutcomeCategoryIdentifier.levelUp.rawValue
        content.userInfo["icon_token"] = "skill.chest"
        content.title = String(repeating: "a", count: 150)
        content.body = String(repeating: "b", count: 600)
        state.receive(content)
        #expect(state.preview == nil)
        #expect(state.envelope.title.utf8.count == WatchNotificationEnvelope.maximumTitleBytes)
        #expect(state.envelope.body.utf8.count == WatchNotificationEnvelope.maximumBodyBytes)

        let aggregate = try watchLevelUpNotificationContent()
        aggregate.userInfo.removeValue(forKey: "level_up_version")
        aggregate.userInfo.removeValue(forKey: "notification_id")
        aggregate.userInfo.removeValue(forKey: "final_level")
        aggregate.title = "4 levels gained!"
        aggregate.body = "Chest 1 → 4 · Triceps 1 → 2 · +497 XP."
        state.receive(aggregate)
        #expect(state.preview == nil)
        #expect(state.envelope.body == aggregate.body)
    }

    @Test("Small and large Watch layouts retain visible paper and local skill pixels")
    func renderParchmentLayouts() throws {
        let state = WatchLevelUpNotificationState()
        state.receive(try watchLevelUpNotificationContent())
        let preview = try #require(state.preview)
        let gain = try #require(WatchLevelUpGain.gains(in: .outcome(try watchLevelOutcome())).first)
        for width: CGFloat in [162, 198] {
            let dialog = WatchLevelUpDialog(gain: gain)
            // The entire message-only card renders directly; the containing
            // native ScrollView has a separate actual app-sheet capture.
            try exportWatchParchment(dialog,
                width: width, name: "watch-level-up-\(Int(width)).png")
            try exportWatchParchment(WatchLevelUpNotificationCard(preview: preview),
                width: width, name: "watch-notification-\(Int(width)).png")
        }
        try exportWatchParchment(WatchLevelUpNotificationCard(preview: preview)
            .environment(\.dynamicTypeSize, .accessibility2), width: 162,
            name: "watch-notification-large-text.png")
    }

    @Test("Fallback artwork uses only a strictly validated per-skill notice")
    func fallbackSkillArtworkRequiresValidatedPreview() throws {
        let validPayload = try watchPerSkillPushPayload()
        let valid = try #require(WatchNotificationEnvelope.from(validPayload))
        #expect(valid.fallbackIconToken == .skill(.chest))

        var malformedPayload = validPayload
        malformedPayload["icon_token"] = "skill.unknown"
        let malformed = try #require(WatchNotificationEnvelope.from(malformedPayload))
        #expect(malformed.fallbackIconToken == .adventureLog)
        var legacyPayload = validPayload
        legacyPayload.removeValue(forKey: "level_up_version")
        let legacy = try #require(WatchNotificationEnvelope.from(legacyPayload))
        #expect(legacy.fallbackIconToken == .adventureLog)
        var oversizedPayload = validPayload
        oversizedPayload["aps"] = [
            "category": WorkoutOutcomeCategoryIdentifier.levelUp.rawValue,
            "alert": ["title": String(repeating: "x", count: 129), "body": valid.body]
        ]
        #expect(WatchNotificationEnvelope.from(oversizedPayload)?.fallbackIconToken == .adventureLog)

        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .denied), application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(), installation: NotificationInstallation(
                platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test"
        )
        let screen = WatchWorkoutOutcomeScreen(presentation: .routeFallback,
            coordinator: coordinator, onAction: { _ in })
        func pixels(_ envelope: WatchNotificationEnvelope) throws -> Data {
            let renderer = ImageRenderer(content: screen.fallbackIcon(envelope))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 84 && image.height == 84)
            let data = try #require(image.dataProvider?.data)
            return Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
        }
        // Exercise the exact icon component used by the real fallback screen.
        // Valid Chest art differs from the book; rejected previews use that same book.
        #expect(try pixels(valid) != pixels(malformed))
        #expect(try pixels(malformed) == pixels(legacy))
    }
}

@MainActor
private func exportWatchParchment<Content: View>(_ content: Content, width: CGFloat, name: String) throws {
    let renderer = ImageRenderer(content: content.frame(width: width).environment(\.colorScheme, .dark))
    renderer.scale = 2
    let image = try #require(renderer.cgImage)
    #expect(image.width == Int(width * 2))
    #expect(image.height > 100)
    let data = try #require(image.dataProvider?.data)
    let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
    let colours = Set(stride(from: 0, to: bytes.count - 3, by: 4).map { bytes[$0..<($0 + 4)] })
    #expect(colours.count > 30)
    let directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let output = directory.appendingPathComponent(name)
    let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
}

func watchLevelUpNotificationContent(skill: Skill = .chest, level: Int = 30) throws -> UNMutableNotificationContent {
    let notice = try LevelUpNotificationContent.make(eventID: watchEventID(81), skill: skill, finalLevel: level)
    let content = UNMutableNotificationContent()
    content.title = notice.title
    content.body = notice.body
    content.categoryIdentifier = WorkoutOutcomeCategoryIdentifier.levelUp.rawValue
    content.userInfo = ["schema_version": 1, "event_id": notice.eventID,
                        "route": "workout_outcome", "icon_token": "skill.\(skill.rawValue)",
                        "level_up_version": 1, "notification_id": notice.notificationID,
                        "final_level": notice.finalLevel]
    return content
}

func watchPerSkillPushPayload(skill: Skill = .chest, level: Int = 30) throws -> [AnyHashable: Any] {
    let content = try watchLevelUpNotificationContent(skill: skill, level: level)
    var payload = content.userInfo
    payload["aps"] = ["category": content.categoryIdentifier,
                      "alert": ["title": content.title, "body": content.body]]
    return payload
}

func watchEventID(_ index: Int) -> String {
    "evt_" + String(format: "%032llx", Int64(index))
}

func watchMaximumLevelOutcome(id: String = watchEventID(84)) throws -> WorkoutOutcomePayload {
    let recorded = try watchLevelOutcome(id: id)
    let awards = [(Skill.chest, 30), (.triceps, 12)].map { skill, level in
        let amount = Double(LevelCurve.xp(forLevel: level))
        return WorkoutOutcomeSkillAward(skill: skill, xpAwarded: amount,
            totalXPBefore: 0, totalXPAfter: amount, levelBefore: 1, levelAfter: level)
    }
    return try WorkoutOutcomePayload(
        id: id, source: recorded.source, sourceWorkoutID: recorded.sourceWorkoutID,
        workoutID: recorded.workoutID, workoutTitle: recorded.workoutTitle,
        occurredAt: recorded.occurredAt, finalizedAt: recorded.finalizedAt, energyXP: recorded.energyXP,
        totalXP: awards.reduce(0) { $0 + $1.xpAwarded },
        totalLevelBefore: 15, totalLevelAfter: 55, skillAwards: awards, reward: nil,
        presentation: .init(contentVersion: 1, category: .levelUp, categoryIdentifier: .levelUp,
            title: "Workout levels updated", body: "Stored historical workout receipt.",
            iconToken: .skill(.chest), actionIdentifier: .viewLevels, actionTitle: "View levels",
            route: .workoutOutcome), seenAt: nil
    ).validated()
}

func watchLevelOutcome(
    id: String = watchEventID(1),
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
        sourceWorkoutID: "bench-1",
        workoutID: "bench-1",
        workoutTitle: "Bench Day",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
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

func watchOrdinaryOutcome(id: String = watchEventID(2)) throws -> WorkoutOutcomePayload {
    try WorkoutOutcomePayload(
        id: id,
        source: .hevy,
        sourceWorkoutID: "ordinary-1",
        workoutID: "ordinary-1",
        workoutTitle: "Ordinary Workout",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(
            status: .neutralUnavailable,
            tier: nil,
            multiplierNumerator: 1,
            multiplierDenominator: 1
        ),
        totalXP: 1,
        totalLevelBefore: 15,
        totalLevelAfter: 15,
        skillAwards: [
            .init(
                skill: .chest,
                xpAwarded: 1,
                totalXPBefore: 0,
                totalXPAfter: 1,
                levelBefore: 1,
                levelAfter: 1
            )
        ],
        reward: nil,
        presentation: .init(
            contentVersion: 1,
            category: .workoutSummary,
            categoryIdentifier: .workoutSummary,
            title: "Workout scored",
            body: "+1 XP from Ordinary Workout.",
            iconToken: .adventureLog,
            actionIdentifier: .viewWorkout,
            actionTitle: "View workout",
            route: .workoutOutcome
        ),
        seenAt: nil
    ).validated()
}

func watchZeroOutcome(id: String = watchEventID(3)) throws -> WorkoutOutcomePayload {
    try WorkoutOutcomePayload(
        id: id,
        source: .hevy,
        sourceWorkoutID: "zero-1",
        workoutID: "zero-1",
        workoutTitle: "Recovery Session",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(
            status: .neutralUnavailable,
            tier: nil,
            multiplierNumerator: 1,
            multiplierDenominator: 1
        ),
        totalXP: 0,
        totalLevelBefore: 15,
        totalLevelAfter: 15,
        skillAwards: [],
        reward: nil,
        presentation: .init(
            contentVersion: 1,
            category: .workoutSummary,
            categoryIdentifier: .workoutSummary,
            title: "Workout scored",
            body: "No skill XP was awarded from Recovery Session.",
            iconToken: .adventureLog,
            actionIdentifier: .viewWorkout,
            actionTitle: "View workout",
            route: .workoutOutcome
        ),
        seenAt: nil
    ).validated()
}

func watchOutcomeCopy(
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
        progression: outcome.progression
    )
}

func watchCurrentStatsOutcome(
    id: String = watchEventID(20),
    collateralIncrease: Bool = true
) throws -> WorkoutOutcomePayload {
    let rows = Skill.allCases.map { skill in
        let before: Double = skill == .chest ? 40 : (skill == .prayer ? 100 : 0)
        let after: Double = skill == .chest ? 45
            : (skill == .endurance && collateralIncrease ? 100 : 0)
        return WorkoutOutcomeSkillProgression(
            skill: skill, totalXPBefore: before, totalXPAfter: after,
            levelBefore: LevelCurve.level(forXP: Int(before)),
            levelAfter: LevelCurve.level(forXP: Int(after))
        )
    }
    let chest = rows[0]
    return try WorkoutOutcomePayload(
        schemaVersion: 2, id: id, source: .hevy,
        sourceWorkoutID: "old-bench", workoutID: "old-bench",
        workoutTitle: "Historical Bench", occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(status: .neutralUnavailable, tier: nil,
                        multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: 250, totalLevelBefore: rows.reduce(0) { $0 + $1.levelBefore },
        totalLevelAfter: rows.reduce(0) { $0 + $1.levelAfter },
        skillAwards: [.init(skill: .chest, xpAwarded: 250,
                            totalXPBefore: chest.totalXPBefore, totalXPAfter: chest.totalXPAfter,
                            levelBefore: chest.levelBefore, levelAfter: chest.levelAfter)],
        reward: nil,
        presentation: .init(contentVersion: 2, category: .workoutSummary,
                            categoryIdentifier: .workoutSummary, title: "Workout scored",
                            body: "250 workout XP recorded.", iconToken: .adventureLog,
                            actionIdentifier: .viewWorkout, actionTitle: "View workout",
                            route: .workoutOutcome),
        seenAt: nil, progression: .init(asOf: Date(timeIntervalSince1970: 109), skills: rows)
    ).validated()
}

func watchCorrection(id: String = watchEventID(30)) throws -> CorrectionOutcomePayload {
    let rows: [WorkoutOutcomeSkillProgression] = [
        .init(skill: .chest, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 2, levelAfter: 1),
        .init(skill: .endurance, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2)
    ]
    return try CorrectionOutcomePayload(
        id: id, cause: .weighIn, sourceWorkoutID: nil,
        occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: Date(timeIntervalSince1970: 109),
        skills: rows, presentation: CorrectionContentV1.make(cause: .weighIn, skills: rows), seenAt: nil
    ).validated()
}
