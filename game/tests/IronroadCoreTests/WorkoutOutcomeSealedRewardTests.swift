import Foundation
import Testing

@testable import IronroadCore

/// `nt-reward-reveal`: the sealed reward's wire form, content version 3 and
/// where a sealed reward sits on the headline ladder.
@Suite("Workout outcome sealed reward")
struct WorkoutOutcomeSealedRewardTests {
    private static let noLevelAward = WorkoutOutcomeSkillAward(
        skill: .chest, xpAwarded: 497, totalXPBefore: 102_000, totalXPAfter: 102_497,
        levelBefore: LevelCurve.level(forXP: 102_000), levelAfter: LevelCurve.level(forXP: 102_497)
    )

    private static func facts(
        totalXP: Double = 497,
        awards: [WorkoutOutcomeSkillAward] = [noLevelAward],
        reward: WorkoutOutcomeReward?
    ) -> WorkoutOutcomePresentationFacts {
        .init(workoutTitle: "Leg day", totalXP: totalXP, skillAwards: awards, reward: reward)
    }

    private static func jsonObject(_ value: some Encodable) throws -> [String: Any] {
        let data = try APIJSONCoding.encode(value)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("A sealed reward is exactly its state and drop id, plus the clue flag only when set")
    func sealedWireForm() throws {
        let plain = try Self.jsonObject(WorkoutOutcomeReward.sealed(dropID: "w1"))
        #expect(Set(plain.keys) == ["state", "dropID"])
        #expect(plain["state"] as? String == "sealed")
        #expect(plain["dropID"] as? String == "w1")

        let clue = try Self.jsonObject(WorkoutOutcomeReward.sealed(dropID: "w1", clueCasket: true))
        #expect(Set(clue.keys) == ["state", "dropID", "clueCasket"])
        #expect(clue["clueCasket"] as? Bool == true)

        let older = try APIJSONCoding.decode(
            WorkoutOutcomeReward.self, from: Data(#"{"state":"sealed","dropID":"w1"}"#.utf8)
        )
        #expect(older == .sealed(dropID: "w1", clueCasket: false))
        let flagged = try APIJSONCoding.decode(
            WorkoutOutcomeReward.self, from: Data(#"{"state":"sealed","dropID":"w1","clueCasket":true}"#.utf8)
        )
        #expect(flagged == .sealed(dropID: "w1", clueCasket: true))
        #expect(throws: (any Error).self) {
            _ = try APIJSONCoding.decode(
                WorkoutOutcomeReward.self, from: Data(#"{"state":"opened","dropID":"w1"}"#.utf8)
            )
        }
    }

    @Test("A sealed outcome encodes no item, quantity, rarity or roll")
    func testSealedOutcomeCannotLeakRewardIdentity() throws {
        let reward = WorkoutOutcomeReward.sealed(dropID: "w1", clueCasket: true)
        let presented = try WorkoutOutcomePresenter.make(
            facts: Self.facts(reward: reward), preferences: .defaults, content: EnglishWorkoutOutcomeContentV3()
        )
        let outcome = WorkoutOutcomePayload(
            id: "evt_0123456789abcdef0123456789abcdef", source: .hevy, sourceWorkoutID: "w1",
            workoutID: "w1", workoutTitle: "Leg day",
            occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: Date(timeIntervalSince1970: 109),
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: 497,
            totalLevelBefore: Skill.allCases.count - 1 + Self.noLevelAward.levelBefore,
            totalLevelAfter: Skill.allCases.count - 1 + Self.noLevelAward.levelAfter,
            skillAwards: [Self.noLevelAward], reward: reward,
            presentation: presented.presentation, seenAt: nil
        )
        let encoded = try Self.jsonObject(outcome)
        let rewardObject = try #require(encoded["reward"] as? [String: Any])
        #expect(Set(rewardObject.keys) == ["state", "dropID", "clueCasket"])
        let decoded = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: try APIJSONCoding.encode(outcome))
        #expect(decoded.reward == reward)
    }

    @Test("Version three names the waiting loot box in version two's grammar")
    func lootWording() throws {
        let result = try WorkoutOutcomePresenter.make(
            facts: Self.facts(reward: .sealed(dropID: "w1")), preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV3()
        )
        #expect(Self.noLevelAward.levelBefore == Self.noLevelAward.levelAfter)
        #expect(result.isPushEligible)
        #expect(result.presentation.contentVersion == 3)
        #expect(result.presentation.category == .rewardReady)
        #expect(result.presentation.categoryIdentifier == .rewardReady)
        #expect(result.presentation.actionIdentifier == .openLoot)
        #expect(result.presentation.title == "Loot found")
        #expect(result.presentation.body == "497 XP earned from Leg day. A loot box is waiting.")
        #expect(result.presentation.actionTitle == "Open loot")
    }

    @Test("A completed clue scroll is announced as its casket, and zero XP drops the XP clause")
    func clueWording() throws {
        let clue = WorkoutOutcomeReward.sealed(dropID: "w1", clueCasket: true)
        let earned = try WorkoutOutcomePresenter.make(
            facts: Self.facts(reward: clue), preferences: .defaults, content: EnglishWorkoutOutcomeContentV3()
        ).presentation
        #expect(earned.title == "Clue scroll complete")
        #expect(earned.body == "497 XP earned from Leg day. A clue casket is waiting.")
        #expect(earned.actionTitle == "Open casket")
        #expect(earned.category == .rewardReady)

        let zero = try WorkoutOutcomePresenter.make(
            facts: Self.facts(totalXP: 0, awards: [], reward: clue), preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV3()
        ).presentation
        #expect(zero.category == .rewardReady)
        #expect(zero.body == "A clue casket from Leg day is waiting.")

        let zeroLoot = try WorkoutOutcomePresenter.make(
            facts: Self.facts(totalXP: 0, awards: [], reward: .sealed(dropID: "w1")), preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV3()
        ).presentation
        #expect(zeroLoot.body == "A loot box from Leg day is waiting.")
    }

    /// What the server stores with a result whose box waits.
    private static func stored(_ reward: WorkoutOutcomeReward, totalXP: Double = 497, forged: Int64? = nil,
                               fromRowing: (xp: Double, forged: Int64)? = nil,
                               content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV3())
        throws -> WorkoutOutcomePresentationPayload {
        let stored = try WorkoutOutcomePresenter.make(
            facts: .init(workoutTitle: "Leg day", totalXP: totalXP, skillAwards: totalXP > 0 ? [Self.noLevelAward] : [], reward: reward,
                         forged: forged, activityXP: fromRowing?.xp ?? 0, activityForged: fromRowing?.forged ?? 0,
                         activities: fromRowing == nil ? [] : [.rowing]),
            preferences: .defaults, content: content).presentation
        #expect(stored.body.contains(" is waiting."))
        return stored
    }

    /// The words are stored with the result, and go on saying that the box waits.
    @Test("Once its box is open, a result says so, and its button leads to the inventory")
    func wordsOnceOpened() throws {
        func opened(_ reward: WorkoutOutcomeReward, totalXP: Double = 497, forged: Int64? = nil, fromRowing: (xp: Double, forged: Int64)? = nil,
                    content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV3()) throws -> WorkoutOutcomePresentationPayload {
            try Self.stored(reward, totalXP: totalXP, forged: forged, fromRowing: fromRowing, content: content).withRewardOpened.validated()
        }
        let loot = WorkoutOutcomeReward.sealed(dropID: "w1"), clue = WorkoutOutcomeReward.sealed(dropID: "w1", clueCasket: true)
        #expect(try opened(loot).body == "497 XP earned from Leg day. Its loot box is open.")
        #expect(try opened(clue).body == "497 XP earned from Leg day. Its clue casket is open.")
        #expect(try opened(loot, totalXP: 0).body == "The loot box from Leg day is open.")
        #expect(try opened(clue, totalXP: 0).body == "The clue casket from Leg day is open.")
        #expect(try opened(loot, content: EnglishWorkoutOutcomeContentV1()).body == "+497 XP from Leg day. Its loot box is open.")
        // Nearly every result goes on to the Kinetics.
        #expect(try opened(loot, totalXP: 16_435, forged: 4).body == "16,435 XP earned from Leg day. Its loot box is open. Forged 4 Kinetics.")
        #expect(try opened(clue, totalXP: 45_194, forged: 12, fromRowing: (11_525, 2)).body
            == "56,719 XP earned from Leg day (11,525 from Rowing). Its clue casket is open. Forged 14 Kinetics (2 from Rowing).")
        for words in [try opened(loot), try opened(clue)] {
            #expect(words.actionTitle == "View inventory" && words.actionIdentifier == .openLoot)
        }
        #expect(try opened(loot).title == "Loot found")
    }

    /// An app that cannot read the list of boxes does not know which of the two it is.
    @Test("While nobody knows whether its box is open, a result says neither, and keeps its button")
    func wordsWhileUnknown() throws {
        func unknown(_ reward: WorkoutOutcomeReward, totalXP: Double = 497, forged: Int64? = nil, fromRowing: (xp: Double, forged: Int64)? = nil,
                     content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV3()) throws -> WorkoutOutcomePresentationPayload {
            let words = try Self.stored(reward, totalXP: totalXP, forged: forged, fromRowing: fromRowing, content: content)
            let unknown = try words.withRewardUnknown.validated()
            #expect(unknown.actionTitle == words.actionTitle && unknown.actionIdentifier == .openLoot && unknown.title == words.title)
            return unknown
        }
        let loot = WorkoutOutcomeReward.sealed(dropID: "w1"), clue = WorkoutOutcomeReward.sealed(dropID: "w1", clueCasket: true)
        #expect(try unknown(loot, totalXP: 0).body == "Leg day brought a loot box.")
        #expect(try unknown(clue, totalXP: 0).body == "Leg day brought a clue casket.")
        #expect(try unknown(loot).body == "497 XP earned from Leg day.")
        #expect(try unknown(clue, content: EnglishWorkoutOutcomeContentV1()).body == "+497 XP from Leg day.")
        #expect(try unknown(clue, totalXP: 45_194, forged: 12, fromRowing: (11_525, 2)).body
            == "56,719 XP earned from Leg day (11,525 from Rowing). Forged 14 Kinetics (2 from Rowing).")
    }

    /// The server put the Kinetics after every sentence until 24 December 2026, 0 of them too.
    @Test("Only the box's own sentence changes, in a result from an earlier server as well")
    func earlierWordsOnceOpened() throws {
        func words(_ body: String) -> WorkoutOutcomePresentationPayload {
            .init(contentVersion: 3, category: .rewardReady, categoryIdentifier: .rewardReady, title: "Loot found", body: body,
                  iconToken: .adventureLog, actionIdentifier: .openLoot, actionTitle: "Open loot", route: .workoutOutcome)
        }
        func opened(_ body: String) throws -> String { try words(body).withRewardOpened.validated().body }
        #expect(try opened("497 XP earned from Leg day. A loot box is waiting. Forged 0 Kinetics.")
            == "497 XP earned from Leg day. Its loot box is open. Forged 0 Kinetics.")
        #expect(try opened("A clue casket from Leg day is waiting. Forged 0 Kinetics.")
            == "The clue casket from Leg day is open. Forged 0 Kinetics.")
        #expect(words("A clue casket from Leg day is waiting. Forged 0 Kinetics.").withRewardUnknown.body
            == "Leg day brought a clue casket. Forged 0 Kinetics.")
        // The player named the workout.
        #expect(try opened("497 XP earned from Legs. A loot box is waiting. Again. A clue casket is waiting.")
            == "497 XP earned from Legs. A loot box is waiting. Again. Its clue casket is open.")
    }

    @Test("A result that leads with something else has the same words once its box is open")
    func otherWordsOnceOpened() throws {
        let levelled = WorkoutOutcomeSkillAward(skill: .chest, xpAwarded: 100, totalXPBefore: 0, totalXPAfter: 100,
                                                levelBefore: 1, levelAfter: 2)
        let stored = try WorkoutOutcomePresenter.make(
            facts: Self.facts(totalXP: 100, awards: [levelled], reward: .sealed(dropID: "w1")),
            preferences: .defaults, content: EnglishWorkoutOutcomeContentV3()).presentation
        #expect(stored.withRewardOpened == stored && stored.withRewardUnknown == stored)
    }

    @Test("Version three is version two for every key that is not a sealed reward")
    func otherKeysUnchanged() throws {
        let levelled = WorkoutOutcomeSkillAward(skill: .chest, xpAwarded: 100, totalXPBefore: 0, totalXPAfter: 100,
                                                levelBefore: 1, levelAfter: 2)
        let second = WorkoutOutcomeSkillAward(skill: .back, xpAwarded: 50, totalXPBefore: 0, totalXPAfter: 100,
                                              levelBefore: 1, levelAfter: 2)
        let samples: [(WorkoutOutcomeContentKey, WorkoutOutcomeContentArguments)] = [
            (.summary, .init(workoutTitle: "Leg day", wholeXP: 1_234, skillAwards: [])),
            (.zeroXP, .init(workoutTitle: "Leg day", wholeXP: 0, skillAwards: [])),
            (.singleLevel, .init(workoutTitle: "Leg day", wholeXP: 100, skillAwards: [levelled])),
            (.multiLevel, .init(workoutTitle: "Leg day", wholeXP: 150, skillAwards: [levelled, second]))
        ]
        for (key, arguments) in samples {
            #expect(try EnglishWorkoutOutcomeContentV3().content(for: key, arguments: arguments)
                    == EnglishWorkoutOutcomeContentV2().content(for: key, arguments: arguments), "\(key)")
        }
        #expect(throws: WorkoutOutcomeContentError.invalidFacts) {
            _ = try EnglishWorkoutOutcomeContentV3().content(
                for: .sealedReward, arguments: .init(workoutTitle: "Leg day", wholeXP: 1, skillAwards: [])
            )
        }
    }

    @Test("A sealed reward sits below level-ups and above the summary, and lootReady alone gates it")
    func ladder() throws {
        let levelled = WorkoutOutcomeSkillAward(skill: .chest, xpAwarded: 100, totalXPBefore: 0, totalXPAfter: 100,
                                                levelBefore: 1, levelAfter: 2)
        let withLevel = try WorkoutOutcomePresenter.make(
            facts: Self.facts(totalXP: 100, awards: [levelled], reward: .sealed(dropID: "w1")),
            preferences: .defaults, content: EnglishWorkoutOutcomeContentV3()
        )
        #expect(withLevel.presentation.category == .levelUp)

        let lootOff = NotificationPreferenceSet(workoutSummaries: true, levelUps: true, lootReady: false,
            zeroXPDiagnostics: true, decayWarnings: true, bonusEvents: true)
        let summary = try WorkoutOutcomePresenter.make(
            facts: Self.facts(reward: .sealed(dropID: "w1")), preferences: lootOff,
            content: EnglishWorkoutOutcomeContentV3()
        )
        #expect(summary.presentation.category == .workoutSummary)
        #expect(summary.presentation.body == "497 XP earned from Leg day. Current stats updated.")
        #expect(summary.isPushEligible)
    }

    @Test("Version three's copy is registered with the display copy registry")
    func registered() {
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "outcomeContentV3" }.map(\.text)
        for expected in ["Loot found", "Clue scroll complete", "Open casket", "Open loot"] {
            #expect(entries.contains(expected), "\(expected) is missing from outcomeContentV3")
        }
        #expect(entries.contains { $0.hasSuffix("A clue casket is waiting.") })
        #expect(entries.contains { $0.hasSuffix("Its clue casket is open.") } && entries.contains("View inventory"))
        #expect(entries.contains { $0.hasSuffix(" brought a clue casket.") })
        #expect(entries.contains { $0.contains("from Rowing and Running)") })
        for text in entries {
            #expect(DisplayCopyPolicy.violations(in: text, context: "outcomeContentV3").isEmpty, "\(text)")
        }
    }
}
