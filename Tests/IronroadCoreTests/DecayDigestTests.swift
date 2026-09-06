import Foundation
import Testing
@testable import IronroadCore

@Suite("The weekly decay digest")
struct DecayDigestTests {
    /// A skill fed `daysAgo` ago, at `level`, with nothing removed yet.
    private func state(_ skill: Skill, level: Int, daysAgo: Double, now: Date) -> DecaySkillState {
        DecaySkillState(
            skill: skill,
            peakXP: Double(LevelCurve.xp(forLevel: level)),
            currentXP: Double(LevelCurve.xp(forLevel: level)),
            lastFedAt: now.addingTimeInterval(-daysAgo * 86_400)
        )
    }

    @Test("Nothing at risk is silence, not an empty digest")
    func silentWhenNothingIsAtRisk() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let states = [state(.chest, level: 50, daysAgo: 1, now: now)]
        #expect(DecayDigest.facts(states: states, at: now, rules: .default) == nil)
    }

    @Test("A skill past its grace is counted as slipping")
    func slippingIsCounted() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // Lifting grace is 21 days today; read it from the rules, never hardcode it.
        let grace = SkillDecay.Rules.default.lifting.graceDays
        let states = [state(.chest, level: 50, daysAgo: grace + 2, now: now)]
        let facts = DecayDigest.facts(states: states, at: now, rules: .default)
        #expect(facts?.skillsSlipping == 1)
    }

    @Test("A skill inside grace but close to it is at risk, not slipping")
    func atRiskIsSeparateFromSlipping() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let grace = SkillDecay.Rules.default.cardio.graceDays
        let warning = DecayDigestConstants.default.warningDays
        let states = [state(.conditioning, level: 40, daysAgo: grace - warning + 0.5, now: now)]
        let facts = DecayDigest.facts(states: states, at: now, rules: .default)
        #expect(facts?.skillsSlipping == 0)
        #expect(facts?.skillsAtRisk == 1)
    }

    @Test("The digest counts and never names")
    func countsNotNames() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let grace = SkillDecay.Rules.default.lifting.graceDays
        let states = [
            state(.chest, level: 50, daysAgo: grace + 2, now: now),
            state(.back, level: 60, daysAgo: grace + 5, now: now),
        ]
        let facts = DecayDigest.facts(states: states, at: now, rules: .default)
        #expect(facts?.skillsSlipping == 2)
        // The facts type carries no skill identity at all: this is a compile-time
        // guarantee, asserted here so a reviewer sees it was deliberate.
        let mirror = Mirror(reflecting: facts!)
        for child in mirror.children {
            #expect(!(child.value is Skill))
            #expect(!(child.value is [Skill]))
        }
    }

    @Test("A skill already at its floor is not counted again")
    func flooredSkillsAreNotCounted() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // A level-1 skill has nowhere to fall.
        let states = [state(.chest, level: 1, daysAgo: 400, now: now)]
        #expect(DecayDigest.facts(states: states, at: now, rules: .default) == nil)
    }

    @Test("The digest reads the rules and hardcodes no decay number")
    func readsTheRules() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var rules = SkillDecay.Rules.default
        rules.lifting = SkillDecay.GroupRules(graceDays: 1, halfLifeDays: 28, floorLevelsBelowPeak: 12)
        let states = [state(.chest, level: 50, daysAgo: 3, now: now)]
        // Under the default 21-day grace this is silent; under a 1-day grace it slips.
        #expect(DecayDigest.facts(states: states, at: now, rules: .default) == nil)
        #expect(DecayDigest.facts(states: states, at: now, rules: rules)?.skillsSlipping == 1)
    }
}
