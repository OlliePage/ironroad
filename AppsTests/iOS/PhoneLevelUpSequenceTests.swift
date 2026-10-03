import IronroadCore
import Testing
@testable import Ironroad

@Suite("Canonical phone level-up pages")
@MainActor
struct PhoneLevelUpSequenceTests {
    private let identity = PhoneOutcomePresentationIdentity(readScope: "level-up-tests", configurationVersion: 1, generation: 1)

    @Test("One actual increment uses singular copy and no XP-derived level")
    func singleIncrement() throws {
        let gains = PhoneLevelUpSequence.gains(in: .outcome(try phoneLevelUpFixture()))
        #expect(gains.count == 1)
        #expect(gains.first?.congratulations == "Congratulations, you just advanced a Chest level.")
        #expect(gains.first?.newLevel == "Your Chest level is now 2.")
    }

    @Test("The fixed skill vocabulary uses an for Endurance and a for consonant sounds")
    func skillArticles() {
        for skill in Skill.allCases {
            let article = skill == .endurance ? "an" : "a"
            let gain = PhoneLevelUpSequence.Gain(skill: skill, before: 1, after: 2)
            #expect(gain.congratulations == "Congratulations, you just advanced \(article) \(skill.displayName) level.")
        }
    }

    @Test("Multiple skills page in Stats order and each message names only its final level")
    func multipleSkillsAndJump() throws {
        let outcome = try phoneLevelUpFixture(multiple: true)
        let sequence = PhoneLevelUpSequence()
        sequence.activate(outcome, identity: identity)
        let first = try #require(sequence.currentPage)
        #expect(first.gain.subject == .skill(.chest) && first.number == 1 && first.count == 2)
        #expect(first.gain.congratulations == "Congratulations, you just advanced a Chest level.")
        #expect(first.gain.newLevel == "Your Chest level is now 4.")
        sequence.advance(first)
        let second = try #require(sequence.currentPage)
        #expect(second.gain.subject == .skill(.triceps) && second.number == 2 && second.count == 2)
        sequence.advance(second)
        #expect(sequence.currentPage == nil)
        sequence.activate(outcome, identity: identity)
        #expect(sequence.currentPage == nil)
    }

    @Test("A jump from one to thirty creates one final-level page, never twenty-nine messages")
    func largeJumpHasOneFinalLevelPage() throws {
        let sequence = PhoneLevelUpSequence()
        sequence.activate(try phoneLevelUpFixture(chestLevel: 30), identity: identity)
        let page = try #require(sequence.currentPage)
        #expect(page.count == 2 && page.number == 1)
        #expect(page.gain.congratulations == "Congratulations, you just advanced a Chest level.")
        #expect(page.gain.newLevel == "Your Chest level is now 30.")
        sequence.advance(page)
        let power = try #require(sequence.currentPage)
        #expect(power.gain.subject == .fitness && power.gain.after == 4)
        sequence.advance(power)
        #expect(sequence.currentPage == nil)
    }

    @Test("Schema two celebrates current positive levels, excluding an awarded skill's decline")
    func signedCollateralUsesCanonicalProgression() throws {
        let outcome = try phoneProgressionOutcomeFixture()
        #expect(outcome.skillAwards.first?.skill == .chest)
        let gains = PhoneLevelUpSequence.gains(in: .outcome(outcome))
        #expect(gains == [.init(skill: .triceps, before: 1, after: 3)])
    }

    @Test("Schema one keeps its recorded before and after compatibility")
    func legacyReceipt() throws {
        let outcome = try phoneOutcomeFixture()
        #expect(PhoneLevelUpSequence.gains(in: .outcome(outcome)) == [
            .init(skill: .chest, before: 1, after: 4), .init(skill: .triceps, before: 1, after: 2)])
    }

    @Test("A raised Fitness level follows the skills as its own final page, from the snapshot only")
    func fitnessGainFollowsSkills() throws {
        // Chest alone to level 60 lifts weighted Power from 1 to 7.
        let outcome = try phoneLevelUpFixture(chestLevel: 60)
        let gains = PhoneLevelUpSequence.gains(in: .outcome(outcome))
        #expect(gains == [.init(subject: .skill(.chest), before: 1, after: 60), .init(subject: .fitness, before: 1, after: 7)])
        #expect(gains.last?.congratulations == "Congratulations, you just advanced a Power level.")
        #expect(gains.last?.newLevel == "Your Power level is now 7.")
        let sequence = PhoneLevelUpSequence()
        sequence.activate(outcome, identity: identity)
        let first = try #require(sequence.currentPage)
        #expect(first.gain.subject == .skill(.chest) && first.count == 2)
        #expect(!sequence.dismissNotice(first))
        let second = try #require(sequence.currentPage)
        #expect(second.gain.subject == .fitness && second.number == 2)
        #expect(sequence.dismissNotice(second))
        #expect(sequence.currentPage == nil)
        // A legacy receipt has no complete snapshot, so no Fitness page.
        #expect(PhoneLevelUpSequence.gains(in: .outcome(try phoneOutcomeFixture())).allSatisfy { $0.subject.skill != nil })
    }

    @Test("Notification rows lead with the biggest gain, then the rest, then Power on its own line")
    func historyCopy() throws {
        #expect(PhoneLevelUpSequence.historyCopy(for: []) == nil)
        let single = PhoneLevelUpSequence.gains(in: .outcome(try phoneLevelUpFixture()))
        let one = try #require(PhoneLevelUpSequence.historyCopy(for: single))
        #expect(one.title == "Congratulations!" && one.headline == "Your Chest level is now 2.")
        #expect(one.others == nil && one.power == nil)
        #expect(one.icon == .token(.skill(.chest)))

        let several = PhoneLevelUpSequence.gains(in: .outcome(try phoneLevelUpFixture(chestLevel: 60)))
        let chestAndPower = try #require(PhoneLevelUpSequence.historyCopy(for: several))
        #expect(chestAndPower.headline == "Chest 60" && chestAndPower.others == nil)
        #expect(chestAndPower.power == "Power level 7")
        #expect(chestAndPower.icon == .token(.skill(.chest)))
    }

    @Test("A multi-skill row names the biggest jump first and keeps Power out of the skill list")
    func multiSkillHistoryCopy() throws {
        let gains: [PhoneLevelUpSequence.Gain] = [
            .init(skill: .chest, before: 60, after: 62),
            .init(skill: .back, before: 63, after: 64),
            .init(skill: .biceps, before: 54, after: 55),
            .init(subject: .fitness, before: 87, after: 88),
        ]
        let copy = try #require(PhoneLevelUpSequence.historyCopy(for: gains))
        #expect(copy.title == "Congratulations!")
        #expect(copy.headline == "Chest 62")
        #expect(copy.others == "Back 64 \u{00B7} Biceps 55")
        #expect(copy.power == "Power level 88")
        #expect(!(copy.others ?? "").contains("Power") && !copy.headline.contains("Power"))
        #expect(copy.icon == .levels)
        #expect(copy.spoken == "Congratulations! Chest 62. Also Back 64, Biceps 55. Power level 88.")

        // The biggest jump leads even when it is not first in Stats order; ties keep Stats order.
        let jump: [PhoneLevelUpSequence.Gain] = [
            .init(skill: .chest, before: 10, after: 11),
            .init(skill: .back, before: 10, after: 13),
            .init(skill: .biceps, before: 10, after: 13),
        ]
        let led = try #require(PhoneLevelUpSequence.historyCopy(for: jump))
        #expect(led.headline == "Back 13" && led.others == "Chest 11 \u{00B7} Biceps 13")
        #expect(led.power == nil)

        // Power alone has its own icon and no skill list.
        let powerOnly = try #require(PhoneLevelUpSequence.historyCopy(for: [.init(subject: .fitness, before: 1, after: 2)]))
        #expect(powerOnly.headline == "Your Power level is now 2." && powerOnly.others == nil && powerOnly.power == nil)
        #expect(powerOnly.icon == .token(.fitness))
    }

    @Test("A correction or no-level workout never creates a celebration page")
    func neutralItems() throws {
        #expect(PhoneLevelUpSequence.gains(in: .correction(try phoneCorrectionFixture())).isEmpty)
        let skills = [WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: 0, totalXPAfter: 83,
                                                    levelBefore: 1, levelAfter: 2)]
        let correction = try CorrectionOutcomePayload(id: phoneEventID(203), cause: .weighIn, sourceWorkoutID: nil,
            occurredAt: .init(timeIntervalSince1970: 100), finalizedAt: .init(timeIntervalSince1970: 100), skills: skills,
            presentation: CorrectionContentV1.make(cause: .weighIn, skills: skills), seenAt: nil).validated()
        #expect(PhoneLevelUpSequence.gains(in: .correction(correction)).isEmpty)
        #expect(PhoneLevelUpSequence.gains(in: .outcome(try phoneLevelUpFixture(noLevel: true))).isEmpty)
    }

    @Test("Page construction is pure, and an unmounted page cannot advance the sequence")
    func unmountedPageHasNoProgress() throws {
        let sequence = PhoneLevelUpSequence()
        let page = try #require(sequence.page(for: phoneLevelUpFixture(), identity: identity))
        sequence.advance(page)
        sequence.skip(page)
        #expect(sequence.currentPage == nil)
        sequence.activate(try phoneLevelUpFixture(), identity: identity)
        #expect(sequence.currentPage == page)
    }

    @Test("A captured page cannot advance twice or skip a later page")
    func stalePageCannotSkipTheNextSkill() throws {
        let sequence = PhoneLevelUpSequence()
        sequence.activate(try phoneLevelUpFixture(multiple: true), identity: identity)
        let first = try #require(sequence.currentPage)
        sequence.advance(first)
        let second = sequence.currentPage
        sequence.advance(first)
        sequence.skip(first)
        #expect(sequence.currentPage == second)
    }

    @Test("New event and changed scope or generation reject old actions and reset page progress")
    func replacementPresentationRejectsOldActions() throws {
        let original = try phoneLevelUpFixture(multiple: true)
        let replacements: [(WorkoutOutcomePayload, PhoneOutcomePresentationIdentity)] = [
            (try phoneLevelUpFixture(multiple: true, id: phoneEventID(202)), identity),
            (original, .init(readScope: "another-scope", configurationVersion: 1, generation: 1)),
            (original, .init(readScope: identity.readScope, configurationVersion: 2, generation: 2)),
            (original, .init(readScope: identity.readScope, configurationVersion: 1, generation: 2))
        ]
        for (outcome, replacement) in replacements {
            let sequence = PhoneLevelUpSequence()
            sequence.activate(original, identity: identity)
            let old = try #require(sequence.currentPage)
            sequence.advance(old)
            sequence.activate(outcome, identity: replacement)
            let fresh = try #require(sequence.currentPage)
            #expect(fresh.number == 1)
            sequence.advance(old)
            sequence.skip(old)
            #expect(sequence.currentPage == fresh)
        }
    }

    @Test("Same-ID upgraded facts reject an old page but do not replay a completed intro")
    func sameIDUpgradeAndCompletion() throws {
        let legacy = try phoneOutcomeFixture(id: phoneEventID(201))
        let updated = try phoneProgressionOutcomeFixture(id: legacy.id)
        let sequence = PhoneLevelUpSequence()
        sequence.activate(legacy, identity: identity)
        let old = try #require(sequence.currentPage)
        sequence.activate(updated, identity: identity)
        let current = try #require(sequence.currentPage)
        #expect(current.gain == .init(skill: .triceps, before: 1, after: 3))
        sequence.advance(old)
        sequence.skip(old)
        #expect(sequence.currentPage == current)
        sequence.advance(current)
        sequence.activate(legacy, identity: identity)
        #expect(sequence.currentPage == nil)
    }

    @Test("Skip completes all pages and refresh keeps the completion")
    func skipKeepsDetailsVisible() throws {
        let sequence = PhoneLevelUpSequence()
        let outcome = try phoneLevelUpFixture(multiple: true)
        sequence.activate(outcome, identity: identity)
        sequence.skip(try #require(sequence.currentPage))
        #expect(sequence.currentPage == nil)
        sequence.activate(try phoneLevelUpFixture(id: outcome.id), identity: identity)
        #expect(sequence.currentPage == nil)
    }
}
