import Foundation
import Testing

@testable import IronroadCore

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let secondsPerDay: Double = 86_400

@Suite("Skill decay")
struct SkillDecayTests {

    @Test("Every group's numbers are exactly the spec's Atrophy table")
    func defaultRulesMatchSpec() {
        let rules = SkillDecay.Rules.default
        #expect(rules.lifting == SkillDecay.GroupRules(
            graceDays: 21, halfLifeDays: 28, floorLevelsBelowPeak: 12
        ))
        #expect(rules.cardio == SkillDecay.GroupRules(
            graceDays: 7, halfLifeDays: 28, floorLevelsBelowPeak: 25
        ))
        #expect(rules.flexibility == SkillDecay.GroupRules(
            graceDays: 7, halfLifeDays: 42, floorLevelsBelowPeak: 20
        ))
        #expect(rules.prayer == SkillDecay.GroupRules(
            graceDays: 14, halfLifeDays: 56, floorLevelsBelowPeak: 15
        ))
    }

    @Test("Flexibility and prayer differ despite sharing Skill.Category.passive")
    func flexibilityAndPrayerDiffer() {
        let rules = SkillDecay.Rules.default
        #expect(Skill.flexibility.category == .passive)
        #expect(Skill.prayer.category == .passive)
        #expect(rules.group(for: .flexibility) == rules.flexibility)
        #expect(rules.group(for: .prayer) == rules.prayer)
        #expect(rules.group(for: .flexibility) != rules.group(for: .prayer))
    }

    @Test("Endurance and conditioning share the cardio row; every lifting skill shares lifting")
    func categoriesShareTheRightRow() {
        let rules = SkillDecay.Rules.default
        #expect(rules.group(for: .endurance) == rules.cardio)
        #expect(rules.group(for: .conditioning) == rules.cardio)
        for skill in Skill.lifting {
            #expect(rules.group(for: skill) == rules.lifting)
        }
    }

    @Test("Inside grace, nothing moves")
    func insideGraceNothingMoves() {
        let rules = SkillDecay.Rules.default.lifting
        let peakXP = 101_333.0
        let evaluatedAt = epoch.addingTimeInterval(rules.graceDays * secondsPerDay)
        let projection = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: evaluatedAt, rules: rules
        )
        #expect(projection == peakXP)

        // A moment before grace ends is unchanged too.
        let almostThere = epoch.addingTimeInterval((rules.graceDays - 1) * secondsPerDay)
        #expect(SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: almostThere, rules: rules
        ) == peakXP)
    }

    @Test("Exactly one half-life past grace, XP above the floor has halved")
    func oneHalfLifePastGraceHalves() {
        let rules = SkillDecay.Rules.default.lifting
        let peakLevel = 50
        let peakXP = Double(LevelCurve.xp(forLevel: peakLevel))
        let floorLevel = peakLevel - rules.floorLevelsBelowPeak
        let floorXP = Double(LevelCurve.xp(forLevel: floorLevel))

        let evaluatedAt = epoch.addingTimeInterval(
            (rules.graceDays + rules.halfLifeDays) * secondsPerDay
        )
        let projection = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: evaluatedAt, rules: rules
        )

        let expected = floorXP + (peakXP - floorXP) * 0.5
        #expect(abs(projection - expected) < 0.001)

        // Two half-lives past grace: XP above the floor has quartered.
        let twoHalfLives = epoch.addingTimeInterval(
            (rules.graceDays + 2 * rules.halfLifeDays) * secondsPerDay
        )
        let quarterProjection = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: twoHalfLives, rules: rules
        )
        let expectedQuarter = floorXP + (peakXP - floorXP) * 0.25
        #expect(abs(quarterProjection - expectedQuarter) < 0.001)
    }

    @Test("The floor holds at any horizon: never below it, and reached in the end")
    func floorHoldsAtLongHorizon() {
        for rules in [
            SkillDecay.Rules.default.lifting,
            SkillDecay.Rules.default.cardio,
            SkillDecay.Rules.default.flexibility,
            SkillDecay.Rules.default.prayer
        ] {
            let peakLevel = 60
            let peakXP = Double(LevelCurve.xp(forLevel: peakLevel))
            let floorLevel = max(LevelCurve.minimumLevel, peakLevel - rules.floorLevelsBelowPeak)
            let floorXP = Double(LevelCurve.xp(forLevel: floorLevel))

            // 365 days never dips below the floor, however slowly it
            // approaches (prayer's 56-day half-life is nowhere near done
            // decaying by then — this only checks the floor is a hard
            // lower bound, not that it has been reached).
            let oneYear = epoch.addingTimeInterval(365 * secondsPerDay)
            let projectionAtOneYear = SkillDecay.projection(
                peakXP: peakXP, lastFedAt: epoch, evaluatedAt: oneYear, rules: rules
            )
            #expect(projectionAtOneYear >= floorXP)

            // Given enough half-lives, every group's floor is actually
            // reached and stays there, "however long you're away".
            let farFuture = epoch.addingTimeInterval(
                (rules.graceDays + 50 * rules.halfLifeDays) * secondsPerDay
            )
            let projection = SkillDecay.projection(
                peakXP: peakXP, lastFedAt: epoch, evaluatedAt: farFuture, rules: rules
            )
            #expect(abs(projection - floorXP) < 1.0)

            let evenFurther = epoch.addingTimeInterval(
                (rules.graceDays + 100 * rules.halfLifeDays) * secondsPerDay
            )
            let stillAtFloor = SkillDecay.projection(
                peakXP: peakXP, lastFedAt: epoch, evaluatedAt: evenFurther, rules: rules
            )
            #expect(abs(stillAtFloor - floorXP) < 1.0)
        }
    }

    /// The spec's own worked numbers: "5 levels down at 4 weeks past grace,
    /// 8 at 8 weeks, 10 at 12 weeks, bottoming out at 12" — for lifting,
    /// "same shape at level 50 and level 90". Verified within one level, as
    /// the acceptance criteria asks, because the spec's own prose rounds.
    @Test("The spec's worked lifting drop-off holds at level 50 and level 90", arguments: [50, 90])
    func specWorkedNumbers(peakLevel: Int) {
        let rules = SkillDecay.Rules.default.lifting
        let peakXP = Double(LevelCurve.xp(forLevel: peakLevel))

        let horizons: [(weeks: Double, expectedDrop: Int)] = [
            (4, 5), (8, 8), (12, 10)
        ]
        for (weeks, expectedDrop) in horizons {
            let evaluatedAt = epoch.addingTimeInterval(
                (rules.graceDays + weeks * 7) * secondsPerDay
            )
            let projection = SkillDecay.projection(
                peakXP: peakXP, lastFedAt: epoch, evaluatedAt: evaluatedAt, rules: rules
            )
            let level = LevelCurve.level(forXP: Int(projection.rounded(.down)))
            let drop = peakLevel - level
            #expect(
                abs(drop - expectedDrop) <= 1,
                "at \(weeks) weeks past grace from level \(peakLevel), expected a drop near \(expectedDrop), got \(drop)"
            )
        }

        // Bottoms out at 12 levels below peak and stays there.
        let atFloor = epoch.addingTimeInterval(400 * secondsPerDay)
        let floorProjection = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: atFloor, rules: rules
        )
        let floorLevelReached = LevelCurve.level(forXP: Int(floorProjection.rounded(.down)))
        #expect(peakLevel - floorLevelReached == rules.floorLevelsBelowPeak)
    }

    @Test("A skill at level 1 never decays below the curve's minimum")
    func levelOneNeverBelowMinimum() {
        let rules = SkillDecay.Rules.default.lifting
        let peakXP = Double(LevelCurve.xp(forLevel: 1))
        let farFuture = epoch.addingTimeInterval(1_000 * secondsPerDay)
        let projection = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: farFuture, rules: rules
        )
        #expect(projection >= 0)
        #expect(LevelCurve.level(forXP: max(0, Int(projection.rounded(.down)))) == LevelCurve.minimumLevel)
    }

    @Test("amountToRemove is the gap between the current total and the projection, never negative")
    func amountToRemoveMatchesGap() {
        let rules = SkillDecay.Rules.default.lifting
        let peakXP = Double(LevelCurve.xp(forLevel: 50))
        let evaluatedAt = epoch.addingTimeInterval(
            (rules.graceDays + rules.halfLifeDays) * secondsPerDay
        )
        let projection = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: evaluatedAt, rules: rules
        )

        // Nothing removed yet: the whole gap is owed.
        let owed = SkillDecay.amountToRemove(
            currentTotal: peakXP, peakXP: peakXP, lastFedAt: epoch,
            evaluatedAt: evaluatedAt, rules: rules
        )
        #expect(abs(owed - (peakXP - projection)) < 0.001)

        // Already at the projected total: nothing further owed.
        let alreadyThere = SkillDecay.amountToRemove(
            currentTotal: projection, peakXP: peakXP, lastFedAt: epoch,
            evaluatedAt: evaluatedAt, rules: rules
        )
        #expect(alreadyThere == 0)

        // A fresh session lifted the peak past what decay had removed:
        // never negative.
        let restored = SkillDecay.amountToRemove(
            currentTotal: peakXP, peakXP: peakXP, lastFedAt: evaluatedAt,
            evaluatedAt: evaluatedAt, rules: rules
        )
        #expect(restored == 0)
    }
}
