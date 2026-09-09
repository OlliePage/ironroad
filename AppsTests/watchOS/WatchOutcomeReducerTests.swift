import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@preconcurrency import UserNotifications
@testable import Ironroad

@Suite("Watch outcome reducer")
struct WatchOutcomeReducerTests {
    @Test("Each action advances exactly one compact reveal beat")
    func oneScreenPerBeat() throws {
        var reducer = WatchOutcomeReducer(outcome: try watchOrdinaryOutcome())
        #expect(reducer.beat == .workoutXP)
        reducer.advance()
        #expect(reducer.beat == .skillSplit)
        reducer.advance()
        #expect(reducer.beat == .levelTransitions)
        reducer.advance()
        #expect(reducer.beat == .finalSummary)
        reducer.advance()
        #expect(reducer.beat == .finalSummary)
    }

    @Test("Skip and Reduce Motion expose the final factual state immediately")
    func skipAndReduceMotion() throws {
        let outcome = try watchOrdinaryOutcome()
        var reducer = WatchOutcomeReducer(outcome: outcome)
        reducer.skip()
        #expect(reducer.beat == .finalSummary)

        let reduced = WatchOutcomeReducer(outcome: outcome, reduceMotion: true)
        #expect(reduced.beat == .finalSummary)
        #expect(reduced.outcome.presentation == outcome.presentation)
    }

    @Test("A raised skill gets one static page before complete receipt facts")
    func onePagePerActualRaisedSkill() throws {
        var multi = WatchOutcomeReducer(outcome: try watchLevelOutcome())
        #expect(multi.beat == .levelTransitions)
        multi.advance()
        #expect(multi.beat == .levelTransitions)
        multi.advance()
        #expect(multi.beat == .finalSummary)

        // A schema-two collateral increase is the only actual level gain in
        // this source. Its raw workout award has no corresponding increase.
        var single = WatchOutcomeReducer(outcome: try watchCurrentStatsOutcome())
        #expect(single.beat == .levelTransitions)
        single.advance()
        #expect(single.beat == .finalSummary)
    }

    @Test("Reduce Motion keeps the static congratulations and Skip opens all facts")
    func staticLevelUpsUnderReduceMotion() throws {
        var reducer = WatchOutcomeReducer(outcome: try watchLevelOutcome(), reduceMotion: true)
        #expect(reducer.beat == .levelTransitions)
        reducer.skip()
        #expect(reducer.beat == .finalSummary)
        reducer.advance()
        #expect(reducer.beat == .finalSummary)
    }

    @Test("Haptics distinguish zero XP, an ordinary result, and a level transition")
    func hapticSelection() throws {
        #expect(WatchOutcomeReducer.haptic(for: try watchZeroOutcome()) == .none)
        #expect(WatchOutcomeReducer.haptic(for: try watchOrdinaryOutcome()) == .success)
        #expect(WatchOutcomeReducer.haptic(for: try watchLevelOutcome()) == .levelUp)
    }

    @Test("Schema two level-up haptic includes an actual collateral skill increase")
    func collateralLevelHaptic() throws {
        let outcome = try watchCurrentStatsOutcome()
        #expect(outcome.skillAwards.allSatisfy { $0.levelAfter == $0.levelBefore })
        #expect(outcome.progression?.levelIncreases.map(\.skill) == [.endurance])
        #expect(WatchOutcomeReducer.haptic(for: outcome) == .levelUp)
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
        #expect(WatchOutcomeReducer.haptic(for: outcome) == .success)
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
        #expect(WatchOutcomeReducer.haptic(for: item) == .none)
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
        let reducer = WatchOutcomeReducer(outcome: outcome)
        #expect(reducer.outcome.presentation == presentation)
        #expect(reducer.outcome.presentation.title == "Server words ✦ exactly")
        #expect(reducer.outcome.presentation.actionTitle == "Stored action copy")
    }
}

@MainActor
@Suite("Watch parchment presentation")
struct WatchLevelUpSequenceTests {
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

    @Test("A jump from one to thirty has one final-level page before the next skill")
    func largeJumpHasOneMaximumLevelPage() throws {
        var reducer = WatchOutcomeReducer(outcome: try watchMaximumLevelOutcome())
        #expect(reducer.levelUpGains.count == 2)
        #expect(reducer.levelUp?.newLevel == "Your Chest level is now 30.")
        #expect(reducer.levelUp?.congratulations == "Congratulations!")
        reducer.advance()
        #expect(reducer.levelUp?.newLevel == "Your Triceps level is now 12.")
        #expect(reducer.levelUpNumber == 2)
        reducer.advance()
        #expect(reducer.beat == .finalSummary)
        #expect(reducer.levelUp == nil)
    }

    @Test("Continue and Skip carry page identity and cannot skip a successor")
    func heldControlsCannotAdvanceSuccessor() throws {
        let sequence = WatchLevelUpSequence()
        let first = WatchCanonicalPresentation(item: .outcome(try watchLevelOutcome()), generation: 1, id: UUID())
        sequence.activate(first)
        let chest = try #require(sequence.currentFrame)
        sequence.advance(chest)
        let triceps = try #require(sequence.currentFrame)
        #expect(triceps.reducer.levelUp?.skill == .triceps)
        sequence.advance(chest)
        sequence.skip(chest)
        #expect(sequence.currentFrame == triceps)
        sequence.advance(triceps)
        #expect(sequence.currentFrame?.reducer.beat == .finalSummary)

        let replacement = WatchCanonicalPresentation(item: first.item, generation: 2, id: UUID())
        sequence.activate(replacement)
        let replacementFrame = try #require(sequence.currentFrame)
        #expect(replacementFrame.reducer.levelUp?.skill == .chest)
        sequence.skip(triceps)
        #expect(sequence.currentFrame == replacementFrame)
        sequence.skip(replacementFrame)
        #expect(sequence.currentFrame?.reducer.beat == .finalSummary)
    }

    @Test("A same-ID first-gain upgrade immediately reaches facts under both controls")
    func noLevelUpgradeFinishesImmediately() throws {
        for reduceMotion in [false, true] {
            for usesSkip in [false, true] {
                let sequence = WatchLevelUpSequence()
                let id = UUID()
                let original = WatchCanonicalPresentation(
                    item: .outcome(try watchOrdinaryOutcome(id: watchEventID(82))), generation: 3, id: id)
                sequence.activate(original, reduceMotion: reduceMotion)
                let oldFrame = try #require(sequence.currentFrame)
                let upgraded = WatchCanonicalPresentation(
                    item: .outcome(try watchCurrentStatsOutcome(id: watchEventID(82))), generation: 3, id: id)
                sequence.activate(upgraded, reduceMotion: reduceMotion)
                let newFrame = try #require(sequence.currentFrame)
                #expect(newFrame.reducer.levelUp?.skill == .endurance)
                sequence.advance(oldFrame)
                sequence.skip(oldFrame)
                #expect(sequence.currentFrame == newFrame)
                if usesSkip { sequence.skip(newFrame) } else { sequence.advance(newFrame) }
                let completed = try #require(sequence.currentFrame)
                #expect(completed.reducer.beat == .finalSummary)
                #expect(completed.reducer.outcome.totalXP == 250)
                #expect(completed.reducer.outcome.progression == upgraded.item.workoutOutcome?.progression)

                let acknowledged = WatchCanonicalPresentation(
                    item: .outcome(watchOutcomeCopy(completed.reducer.outcome, seenAt: Date())), generation: 3, id: id)
                sequence.activate(acknowledged, reduceMotion: reduceMotion)
                #expect(sequence.currentFrame?.reducer.beat == .finalSummary)
                #expect(sequence.currentFrame?.reducer.levelUp == nil)
            }
        }
    }

    @Test("Same-ID content changes retain consumed skills and reject held old content")
    func sameIdentityRetainsConsumedSkills() throws {
        let sequence = WatchLevelUpSequence()
        let outcome = try watchLevelOutcome()
        let accepted = WatchCanonicalPresentation(item: .outcome(outcome), generation: 4, id: UUID())
        sequence.activate(accepted)
        sequence.advance(try #require(sequence.currentFrame))
        let oldTriceps = try #require(sequence.currentFrame)
        let updated = WatchCanonicalPresentation(
            item: .outcome(watchOutcomeCopy(outcome, seenAt: Date())), generation: 4, id: accepted.id)
        sequence.activate(updated)
        let newTriceps = try #require(sequence.currentFrame)
        #expect(newTriceps.reducer.levelUp?.skill == .triceps)
        #expect(newTriceps.reducer.levelUpNumber == 2)
        sequence.skip(oldTriceps)
        #expect(sequence.currentFrame == newTriceps)
        sequence.advance(newTriceps)
        #expect(sequence.currentFrame?.reducer.beat == .finalSummary)
        sequence.activate(.init(item: .correction(try watchCorrection()), generation: 4, id: UUID()))
        #expect(sequence.currentFrame == nil)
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
            let dialog = WatchLevelUpDialog(gain: gain, pageNumber: 1, pageCount: 2,
                recordedAt: Date(timeIntervalSince1970: 1_788_943_800), continueAction: {}, skipAction: {})
            // Export the actual fact component, since ImageRenderer does not
            // render Watch ScrollView backing views. The app-sheet test below
            // supplies separate full-screen runtime evidence.
            try exportWatchParchment(dialog.facts.padding(13).background { LevelUpParchment() },
                width: width, name: "watch-level-up-\(Int(width)).png")
            try exportWatchParchment(WatchLevelUpNotificationCard(preview: preview),
                width: width, name: "watch-notification-\(Int(width)).png")
        }
        try exportWatchParchment(WatchLevelUpNotificationCard(preview: preview)
            .environment(\.dynamicTypeSize, .accessibility2), width: 162,
            name: "watch-notification-large-text.png")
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
