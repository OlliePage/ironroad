import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Approved celebration presentation")
struct CelebrationPresentationTests {
    @Test func noticesHaveAnAccountVersionAndExpiryCannotRemoveANewerNotice() {
        let first = SmallCelebrationNotice.equipped(item: EquipmentCatalog.ironboundBarbell, configurationVersion: 3)
        let second = SmallCelebrationNotice.equipped(item: EquipmentCatalog.ironboundBarbell, configurationVersion: 3)
        var presentation = SmallCelebrationPresentation()
        let accepted1 = !presentation.present(first, configurationVersion: 4, isActive: true)
        #expect(accepted1)
        let accepted2 = !presentation.present(first, configurationVersion: 3, isActive: false)
        #expect(accepted2)
        let accepted3 = presentation.present(first, configurationVersion: 3, isActive: true)
        #expect(accepted3)
        #expect(first.text == "Equipped: Ironbound Barbell")
        let accepted4 = presentation.present(second, configurationVersion: 3, isActive: true)
        #expect(accepted4)
        presentation.dismiss(id: first.id)
        #expect(presentation.current == second)
        presentation.suspend()
        #expect(presentation.current == nil)
        let accepted5 = !presentation.present(second, configurationVersion: 3, isActive: true)
        #expect(accepted5)
        presentation.reset()
        #expect(presentation.current == nil)
    }

    @Test func lampNoticeUsesOnlyANewConfirmedSmallReceipt() throws {
        func outcome(grade: LampGrade = .lesser, xp: Int = 2_140, duplicate: Bool = false) -> LampRitualOutcome {
            .init(response: .init(requestID: "confirmed-request", itemID: grade.itemID.rawValue,
                skill: .chest, quantity: 1, xpByLamp: [xp], levelBefore: 20, levelAfter: 20,
                bag: .empty, duplicate: duplicate))
        }
        for grade in [LampGrade.lesser, .standard] {
            let notice = try #require(SmallCelebrationNotice.lamp(outcome: outcome(grade: grade), configurationVersion: 3))
            #expect(notice.text == "Chest +2,140 XP")
            #expect(notice.icon == .skill(.chest))
            #expect(notice.id == "lamp:confirmed-request")
        }
        #expect(SmallCelebrationNotice.lamp(outcome: outcome(duplicate: true), configurationVersion: 3) == nil)
        #expect(SmallCelebrationNotice.lamp(outcome: outcome(xp: 0), configurationVersion: 3) == nil)
        for grade in [LampGrade.greater, .radiant] {
            #expect(SmallCelebrationNotice.lamp(outcome: outcome(grade: grade), configurationVersion: 3) == nil)
        }
        // The ritual's applying phase can contain a preview, distinguished by its empty request ID.
        let preview = try LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: 0, rules: .default).get()
        let predicted = LampRitualOutcome(predicted: preview,
            skill: .chest, grade: .lesser, quantity: 1)
        #expect(SmallCelebrationNotice.lamp(outcome: predicted, configurationVersion: 3) == nil)
    }

    @Test func casketItemsFitNarrowFramesAndEveryAwardGetsARow() {
        for width in [180.0, 264, 342] {
            for count in 0...12 {
                let layout = RewardCasketLayout(width: width, itemCount: count)
                #expect(layout.stageHeight >= layout.chestSize + 128)
                for index in 0..<count {
                    let centre = layout.itemCentre(index: index)
                    #expect(centre.x - layout.itemWidth / 2 >= -0.001)
                    #expect(centre.x + layout.itemWidth / 2 <= width + 0.001)
                    #expect(centre.y >= 64 && centre.y <= layout.itemsHeight - 64)
                }
            }
        }
    }

    @Test("A short frame shrinks the chest and nothing else, down to a chest that can still be seen")
    func aShortFrameShrinksOnlyTheChest() {
        for width in [264.0, 326] {
            for count in [0, 1, 3, 4, 6, 9] {
                let roomy = RewardCasketLayout(width: width, itemCount: count)
                for height in [roomy.stageHeight, roomy.stageHeight + 200, .infinity] {
                    let chestSize = RewardCasketLayout(width: width, itemCount: count, height: height).chestSize
                    #expect(abs(chestSize - roomy.chestSize) < 0.001, "\(count) items at \(width) need no shrinking at \(height)")
                }
                let short = RewardCasketLayout(width: width, itemCount: count, height: roomy.stageHeight - 60)
                #expect(abs(short.stageHeight - (roomy.stageHeight - 60)) < 0.001, "\(count) items at \(width) must fit the frame")
                #expect(short.itemsHeight == roomy.itemsHeight && short.itemWidth == roomy.itemWidth)
                let tiny = RewardCasketLayout(width: width, itemCount: count, height: 0)
                #expect(tiny.chestSize == RewardCasketLayout.smallestChest)
            }
        }
    }

    @Test("The iPhone's and the Watch's casket keeps the sizes it has always had")
    func thePhonesCasketIsUnchanged() {
        let layout = RewardCasketLayout(width: 326, itemCount: 5)
        #expect(layout.metrics == .phone)
        #expect(abs(layout.chestSize - 326 * 0.68) < 0.001)
        #expect(layout.itemsHeight == 256 && layout.itemWidth == 104)
        #expect(layout.itemCentre(index: 0).y == 192)
    }

    /// The panes an iPad opens a chest in: the Log's and the Inventory's on a
    /// 13-inch iPad, the result's column, and the smallest of them on a mini.
    @Test("An iPad's chest and everything in it stay inside the pane, and one thing alone is a large picture",
          arguments: [(767, 620), (690, 640), (386, 460), (330, 330)] as [(Double, Double)])
    func anIPadsChestFitsItsPane(width: Double, height: Double) {
        for count in 0...9 {
            let metrics = RewardCasketLayout.Metrics.pad(width: width, height: height, itemCount: count)
            let layout = RewardCasketLayout(width: width, itemCount: count, height: height, metrics: metrics)
            let place = RewardChestPlace.open(layout, height: height)
            #expect(place.itemsTop >= 0)
            #expect(place.chest.size >= RewardCasketLayout.smallestChest)
            if count <= 6, height >= 460 {
                #expect(place.chest.top + place.chest.size <= height + 0.001, "\(count) items at \(width)")
            }
            for index in 0..<count {
                let centre = layout.itemCentre(index: index)
                #expect(centre.x - layout.itemWidth / 2 >= -0.001 && centre.x + layout.itemWidth / 2 <= width + 0.001)
                #expect(centre.y >= metrics.rowHeight / 2 - 0.001)
            }
            let shut = RewardChestPlace.shut(width: width, height: height)
            #expect(shut.size <= width)
            #expect(shut.top + shut.size * RewardChestPlace.shutArtTop >= -0.001)
            #expect(shut.top + shut.size * RewardChestPlace.shutArtBottom <= height + 0.001)
        }
        let one = RewardCasketLayout.Metrics.pad(width: width, height: height, itemCount: 1)
        #expect(one.artWidth > RewardCasketLayout.Metrics.phone.artWidth)
    }

    @Test("The chest goes from the middle to beneath its items and nowhere beyond")
    func theChestMovesBetweenItsTwoPlaces() {
        let shut = RewardChestPlace(size: 500, top: 20), open = RewardChestPlace(size: 300, top: 260)
        #expect(RewardChestPlace.between(shut, open, -1) == shut)
        #expect(RewardChestPlace.between(shut, open, 2) == open)
        #expect(RewardChestPlace.between(shut, open, 0.5) == RewardChestPlace(size: 400, top: 140))
    }

    @Test func lampWaitsForTheMatchingAuthoritativeResultAndDoesNotReplay() {
        let receipt = LampRitualOutcome(response: .init(requestID: "confirmed-request", itemID: "lamp_lesser",
            skill: .chest, quantity: 1, xpByLamp: [12], levelBefore: 1, levelAfter: 1, bag: .empty, duplicate: false))
        var presentation = SmallCelebrationPresentation()
        for phase: LampRitualPhase in [.revealing(receipt), .applying(receipt, revealDone: true)] {
            let accepted6 = !presentation.presentLamp(phase: phase, confirmedOutcome: receipt, configurationVersion: 1, isActive: true)
            #expect(accepted6)
        }
        let accepted7 = !presentation.presentLamp(phase: .result(receipt), confirmedOutcome: nil, configurationVersion: 1, isActive: true)
        #expect(accepted7)
        let accepted8 = presentation.presentLamp(phase: .result(receipt), confirmedOutcome: receipt, configurationVersion: 1, isActive: true)
        #expect(accepted8)
        presentation.dismiss(id: "lamp:confirmed-request")
        let accepted9 = !presentation.presentLamp(phase: .result(receipt), confirmedOutcome: receipt, configurationVersion: 1, isActive: true)
        #expect(accepted9)
    }
}


extension CelebrationPresentationTests {
    @Test("Workout notices preserve terminal frozen copy rather than rounded or mutable XP deltas")
    func workoutXPUsesFrozenAwardEvidence() throws {
        for source in [WorkoutOutcomeSource.hevy, .healthKit] {
            for schema in [1, 2] {
                let outcome = try celebrationXPFixture(source: source, schema: schema)
                let notice = try #require(SmallCelebrationNotice.workoutXP(outcome: outcome, configurationVersion: 7))
                #expect(notice.text == "+1 XP from A.")
                #expect(notice.id == "workout-xp:evt_00000000000000000000000000000028")
                #expect(notice.configurationVersion == 7)
                #expect(notice.icon == .asset("NavLog"))
                // Immutable award = 1.75; schema-2 current Stats delta = -25.
                // Neither round-to-even 2 nor signed change -25 may replace
                // the saved provider's one-whole-XP wording.
                if schema == 2 { #expect(outcome.progression?.skills.first?.xpChange == -25) }
            }
        }
    }

    @Test("Version-two provider copy survives the small route byte for byte")
    func workoutXPPreservesVersionTwoContent() throws {
        for source in [WorkoutOutcomeSource.hevy, .healthKit] {
            let base = try celebrationXPFixture(source: source, schema: 2)
            let presentation = try WorkoutOutcomePresenter.make(
                facts: .init(workoutTitle: base.workoutTitle, totalXP: base.totalXP,
                    skillAwards: base.skillAwards, reward: base.reward, progression: base.progression),
                preferences: .defaults, content: EnglishWorkoutOutcomeContentV2()).presentation
            #expect(presentation.contentVersion == 2)
            #expect(presentation.body == "2 XP earned from A. Current stats updated.")
            let outcome = try WorkoutOutcomePayload(schemaVersion: base.schemaVersion,
                id: base.id, source: base.source, sourceWorkoutID: base.sourceWorkoutID,
                workoutID: base.workoutID, workoutTitle: base.workoutTitle,
                occurredAt: base.occurredAt, finalizedAt: base.finalizedAt,
                energyXP: base.energyXP, totalXP: base.totalXP,
                totalLevelBefore: base.totalLevelBefore, totalLevelAfter: base.totalLevelAfter,
                skillAwards: base.skillAwards, reward: base.reward, presentation: presentation,
                seenAt: nil, progression: base.progression).validated()
            let notice = try #require(SmallCelebrationNotice.workoutXP(outcome: outcome, configurationVersion: 7))
            #expect(notice.text == presentation.body)
            #expect(notice.icon == .asset("NavLog"))
        }
    }

    /// A run, ride or row inside a Hevy workout is paid under an id of its own, so `totalXP`
    /// is nought when there was nothing else. The skills it raised say it earned something.
    @Test("A workout of one row gets a notice; a workout that raised nothing gets none")
    func workoutXPCountsAnActivityInside() throws {
        func result(raisedBy xp: Double) throws -> WorkoutOutcomePayload {
            let base = try celebrationXPFixture(schema: 2, awardXP: 0)
            let rows = Skill.allCases.map { skill in
                WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: 0,
                    totalXPAfter: skill == .conditioning ? xp : 0, levelBefore: 1, levelAfter: 1)
            }
            return try WorkoutOutcomePayload(schemaVersion: 2, id: base.id, source: base.source,
                sourceWorkoutID: base.sourceWorkoutID, workoutID: base.workoutID, workoutTitle: base.workoutTitle,
                occurredAt: base.occurredAt, finalizedAt: base.finalizedAt, energyXP: base.energyXP, totalXP: 0,
                totalLevelBefore: base.totalLevelBefore, totalLevelAfter: base.totalLevelAfter,
                skillAwards: [], reward: nil, presentation: base.presentation, seenAt: nil,
                progression: .init(asOf: base.finalizedAt, skills: rows)).validated()
        }
        let row = try result(raisedBy: 74)
        #expect(SmallCelebrationNotice.workoutXP(outcome: row, configurationVersion: 7)?.text == row.presentation.body)
        #expect(SmallCelebrationNotice.workoutXP(outcome: try result(raisedBy: 0), configurationVersion: 7) == nil)
        #expect(SmallCelebrationNotice.workoutXP(outcome: try result(raisedBy: 0.4), configurationVersion: 7) == nil)
    }

    @Test("An unawarded skill gain cannot hide behind unchanged total level")
    func workoutXPRejectsOffsettingSnapshotLevelGain() throws {
        let base = try celebrationXPFixture(schema: 2)
        let levelTwoXP = Double(LevelCurve.xp(forLevel: 2))
        let rows = try #require(base.progression).skills.map { row in
            switch row.skill {
            case .endurance:
                WorkoutOutcomeSkillProgression(skill: .endurance, totalXPBefore: 0,
                    totalXPAfter: levelTwoXP, levelBefore: 1, levelAfter: 2)
            case .conditioning:
                WorkoutOutcomeSkillProgression(skill: .conditioning, totalXPBefore: levelTwoXP,
                    totalXPAfter: 0, levelBefore: 2, levelAfter: 1)
            default:
                row
            }
        }
        let outcome = try WorkoutOutcomePayload(schemaVersion: 2,
            id: base.id, source: base.source, sourceWorkoutID: base.sourceWorkoutID,
            workoutID: base.workoutID, workoutTitle: base.workoutTitle,
            occurredAt: base.occurredAt, finalizedAt: base.finalizedAt,
            energyXP: base.energyXP, totalXP: base.totalXP,
            totalLevelBefore: rows.reduce(0) { $0 + $1.levelBefore },
            totalLevelAfter: rows.reduce(0) { $0 + $1.levelAfter },
            skillAwards: base.skillAwards, reward: base.reward, presentation: base.presentation,
            seenAt: nil, progression: .init(asOf: base.finalizedAt, skills: rows)).validated()
        #expect(outcome.totalLevelBefore == outcome.totalLevelAfter)
        #expect(outcome.skillAwards.allSatisfy { $0.levelBefore == $0.levelAfter })
        #expect(SmallCelebrationNotice.workoutXP(outcome: outcome, configurationVersion: 7) == nil)
    }

    @Test("A result that lost a level keeps its banner, which says so")
    func workoutXPRejectsALostLevel() throws {
        let base = try celebrationXPFixture(schema: 2)
        let levelTwoXP = Double(LevelCurve.xp(forLevel: 2))
        func result(conditioningBefore xp: Double, level: Int) throws -> WorkoutOutcomePayload {
            let rows = try #require(base.progression).skills.map { row in
                row.skill == .conditioning
                    ? WorkoutOutcomeSkillProgression(skill: .conditioning, totalXPBefore: xp, totalXPAfter: 0, levelBefore: level, levelAfter: 1)
                    : row
            }
            let progression = WorkoutOutcomeProgressionSnapshot(asOf: base.finalizedAt, skills: rows)
            let presentation = try WorkoutOutcomePresenter.make(
                facts: .init(workoutTitle: base.workoutTitle, totalXP: base.totalXP,
                    skillAwards: base.skillAwards, reward: nil, progression: progression),
                preferences: .defaults, content: EnglishWorkoutOutcomeContentV2()).presentation
            return try WorkoutOutcomePayload(schemaVersion: 2, id: base.id, source: base.source,
                sourceWorkoutID: base.sourceWorkoutID, workoutID: base.workoutID, workoutTitle: base.workoutTitle,
                occurredAt: base.occurredAt, finalizedAt: base.finalizedAt, energyXP: base.energyXP, totalXP: base.totalXP,
                totalLevelBefore: rows.reduce(0) { $0 + $1.levelBefore }, totalLevelAfter: rows.reduce(0) { $0 + $1.levelAfter },
                skillAwards: base.skillAwards, reward: nil, presentation: presentation, seenAt: nil,
                progression: progression).validated()
        }
        let fell = try result(conditioningBefore: levelTwoXP, level: 2)
        #expect(fell.presentation.category == .workoutSummary && fell.presentation.title == "Level lost")
        #expect(fell.presentation.body.contains("Conditioning fell from level 2 to 1."))
        #expect(SmallCelebrationNotice.workoutXP(outcome: fell, configurationVersion: 7) == nil)
        // Fading that takes no level is not news.
        let faded = try result(conditioningBefore: 20, level: 1)
        #expect(SmallCelebrationNotice.workoutXP(outcome: faded, configurationVersion: 7)?.text == faded.presentation.body)
    }

    @Test("Seen, pending, sealed, pet, level-up and sub-whole records do not become small XP rewards")
    func workoutXPRejectsOtherRewardRoutes() throws {
        let valid = try celebrationXPFixture()
        func copy(seenAt: Date? = nil, pending: Bool = false,
            reward: WorkoutOutcomeReward? = nil, petWins: [Skill] = [],
            totalXP: Double? = nil, presentation: WorkoutOutcomePresentationPayload? = nil) -> WorkoutOutcomePayload {
            WorkoutOutcomePayload(schemaVersion: valid.schemaVersion, id: valid.id, source: valid.source,
                sourceWorkoutID: valid.sourceWorkoutID, workoutID: valid.workoutID,
                workoutTitle: valid.workoutTitle, occurredAt: valid.occurredAt, finalizedAt: valid.finalizedAt,
                energyXP: pending ? .init(status: .pending, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1) : valid.energyXP,
                totalXP: totalXP ?? valid.totalXP, totalLevelBefore: valid.totalLevelBefore,
                totalLevelAfter: valid.totalLevelAfter, skillAwards: valid.skillAwards, reward: reward,
                presentation: presentation ?? valid.presentation, seenAt: seenAt,
                progression: valid.progression, petWins: petWins)
        }
        let seen = copy(seenAt: Date(timeIntervalSince1970: 110))
        let sealed = copy(reward: .sealed(dropID: "workout-xp"))
        let pet = copy(petWins: [.chest])
        let zero = try celebrationXPFixture(awardXP: 0)
        let subWhole = try celebrationXPFixture(awardXP: 0.25)
        let actualLevelGain = try celebrationXPFixture(awardXP: 100)
        for outcome in [seen, copy(pending: true), sealed, pet, zero, subWhole, actualLevelGain, copy(totalXP: .nan)] {
            #expect(SmallCelebrationNotice.workoutXP(outcome: outcome, configurationVersion: 7) == nil)
        }
        for icon in [WorkoutOutcomeIconToken.fitness, .skill(.chest)] {
            let summary = WorkoutOutcomePresentationPayload(contentVersion: 1, category: .workoutSummary,
                categoryIdentifier: .workoutSummary, title: "Scored", body: valid.presentation.body,
                iconToken: icon, actionIdentifier: .viewWorkout, actionTitle: "View the log", route: .workoutOutcome)
            let unmapped = try copy(presentation: summary).validated()
            #expect(SmallCelebrationNotice.workoutXP(outcome: unmapped, configurationVersion: 7) == nil)
        }
        let levelNotice = WorkoutOutcomePresentationPayload(contentVersion: 1, category: .levelUp,
            categoryIdentifier: .levelUp, title: "Level up!", body: "Chest is now level 2.",
            iconToken: .skill(.chest), actionIdentifier: .viewLevels, actionTitle: "View levels", route: .workoutOutcome)
        #expect(SmallCelebrationNotice.workoutXP(outcome: copy(presentation: levelNotice), configurationVersion: 7) == nil)
    }
}

private func celebrationXPFixture(source: WorkoutOutcomeSource = .hevy, schema: Int = 1, awardXP: Double = 1.75) throws -> WorkoutOutcomePayload {
    let finalized = Date(timeIntervalSince1970: 109)
    let afterLevel = awardXP == 100 ? 2 : 1
    let award = WorkoutOutcomeSkillAward(skill: .chest, xpAwarded: awardXP,
        totalXPBefore: schema == 2 ? 50 : 0, totalXPAfter: schema == 2 ? 25 : awardXP,
        levelBefore: 1, levelAfter: afterLevel)
    let progression: WorkoutOutcomeProgressionSnapshot? = schema == 2 ? .init(asOf: finalized,
        skills: Skill.allCases.map { skill in
            .init(skill: skill, totalXPBefore: skill == .chest ? 50 : 0,
                totalXPAfter: skill == .chest ? 25 : 0, levelBefore: 1, levelAfter: 1)
        }) : nil
    // Until December the provider rounded 1.75 XP down before freezing this
    // copy, and results stored then keep it. This literal is independent of the
    // notice factory under test.
    let presentation = WorkoutOutcomePresentationPayload(contentVersion: 1, category: .workoutSummary,
        categoryIdentifier: .workoutSummary, title: "Scored",
        body: awardXP == 100 ? "+100 XP from A." : (awardXP < 1 ? "+0 XP from A." : "+1 XP from A."),
        iconToken: .adventureLog, actionIdentifier: .viewWorkout, actionTitle: "View the log", route: .workoutOutcome)
    return try WorkoutOutcomePayload(schemaVersion: schema,
        id: "evt_00000000000000000000000000000028", source: source,
        sourceWorkoutID: "workout-xp", workoutID: "workout-xp", workoutTitle: "A",
        occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: finalized,
        energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: awardXP, totalLevelBefore: Skill.allCases.count, totalLevelAfter: Skill.allCases.count + afterLevel - 1,
        skillAwards: awardXP == 0 ? [] : [award], reward: nil, presentation: presentation, seenAt: nil,
        progression: progression).validated()
}
