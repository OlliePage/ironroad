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
        // `DecayDigestFacts` declares three `Int` fields and nothing else, so it
        // cannot carry a skill. That is a property of the declaration, not of
        // this test. The reflection below is a runtime spot check: it catches a
        // field of a new type being added, and it would NOT catch a `String`
        // field holding a skill's name. Reading the declaration is still the
        // real guard.
        let mirror = Mirror(reflecting: facts!)
        #expect(mirror.children.count == 3)
        for child in mirror.children {
            #expect(child.value is Int, "a non-Int field was added to DecayDigestFacts")
        }
    }

    @Test("A level-one skill has nowhere to fall and is not counted")
    func levelOneSkillIsNotCounted() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let states = [state(.chest, level: 1, daysAgo: 400, now: now)]
        #expect(DecayDigest.facts(states: states, at: now, rules: .default) == nil)
    }

    @Test("A skill already resting on its floor is not counted again")
    func flooredSkillsAreNotCounted() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // A real floor, not the level-1 short circuit: peak at 50, so the floor
        // is `floorLevelsBelowPeak` under it, and the current total is already
        // sitting there. Decay has taken everything it is ever going to take.
        let peakLevel = 50
        let group = SkillDecay.Rules.default.lifting
        let floorLevel = max(LevelCurve.minimumLevel, peakLevel - group.floorLevelsBelowPeak)
        let floored = DecaySkillState(
            skill: .chest,
            peakXP: Double(LevelCurve.xp(forLevel: peakLevel)),
            currentXP: Double(LevelCurve.xp(forLevel: floorLevel)),
            lastFedAt: now.addingTimeInterval(-400 * 86_400)
        )
        #expect(floored.currentXP < floored.peakXP)
        #expect(DecayDigest.facts(states: [floored], at: now, rules: .default) == nil)
    }

    @Test("A skill above its floor after a long layoff is still counted")
    func aboveTheFloorIsStillCounted() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // The companion to the test above: same peak, same layoff, but the
        // current total is only a little below peak, so there is still a fall
        // left. Without this pair, an implementation that never counts anything
        // would pass the floor test.
        let peakLevel = 50
        let stillFalling = DecaySkillState(
            skill: .chest,
            peakXP: Double(LevelCurve.xp(forLevel: peakLevel)),
            currentXP: Double(LevelCurve.xp(forLevel: peakLevel - 1)),
            lastFedAt: now.addingTimeInterval(-400 * 86_400)
        )
        #expect(DecayDigest.facts(states: [stillFalling], at: now, rules: .default)?.skillsSlipping == 1)
    }

    @Test("The gap counts whole elapsed days from the most recent session")
    func gapCountsWholeDays() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let grace = SkillDecay.Rules.default.lifting.graceDays
        // 6.99 days is six whole days, not seven: the count truncates, and the
        // digest says how many days have fully passed.
        let states = [
            state(.chest, level: 50, daysAgo: grace + 2, now: now),
            state(.back, level: 50, daysAgo: 6.99, now: now),
        ]
        let facts = DecayDigest.facts(states: states, at: now, rules: .default)
        #expect(facts?.daysSinceMostRecentSession == 6)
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
