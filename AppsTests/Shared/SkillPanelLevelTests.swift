import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// The skill panel reads `current/base`, the OSRS way, rather than
/// `current/99`. The cap is the same number on all fifteen tiles and so
/// carries no information; the base level is what a drain or a boost is
/// read against.
///
/// A drain does not outlive the fight (Ollie, 2026-09-06), so everywhere
/// outside a fight the two numbers agree and the panel reads e.g. 74/74.
@Suite("Skill panel levels")
struct SkillPanelLevelTests {
    private func snapshot(level: Int, current: Int? = nil) -> SkillSnapshot {
        SkillSnapshot(
            skill: .chest,
            level: level,
            currentLevel: current,
            progress: 0.5,
            earnedXP: 0,
            grantedXP: 0,
            totalXP: 0,
            xpToNextLevel: 100,
            decayDaysRemaining: nil,
            hasPet: false,
            isLagging: false
        )
    }

    @Test("Phone risk markers speak the registered warning without claiming active decay")
    @MainActor
    func forecastMarkerAccessibility() {
        var value = snapshot(level: 74)
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        value.decayWarning = .init(generatedAt: at, validUntil: at.addingTimeInterval(300), forecastAt: at.addingTimeInterval(172_800))
        #expect(PhoneSkillTile(snapshot: value, height: 64).accessibilityValue.contains(SkillDecayForecastContent.warning))
        #expect(!value.isDecaying && value.decayDaysRemaining == nil)
        #expect(DisplayCopyPolicy.violations(in: value.decayWarning!.accessibilityText).isEmpty)
        value.decayWarning = nil
        #expect(!PhoneSkillTile(snapshot: value, height: 64).accessibilityValue.contains(SkillDecayForecastContent.warning))
    }

    @Test("At rest both numbers are the earned level")
    func atRest() {
        let s = snapshot(level: 74)
        #expect(s.displayedCurrentLevel == 74)
        #expect(s.level == 74)
    }

    @Test("A drain lowers only the current number, never the base")
    func drained() {
        let s = snapshot(level: 74, current: 68)
        #expect(s.displayedCurrentLevel == 68)
        #expect(s.level == 74, "the ledger's level is never touched by a fight")
    }

    @Test("A boost raises only the current number")
    func boosted() {
        let s = snapshot(level: 74, current: 80)
        #expect(s.displayedCurrentLevel == 80)
        #expect(s.level == 74)
    }

    @Test("The progress bar reads as per cent to the next level, by number")
    @MainActor
    func progressBarNamesItsLevel() {
        // Audit F18: a fresh level 88 drew an empty bar with no label, so it
        // read as no progress at all rather than "0 per cent to level 89".
        #expect(PhoneSkillTile(snapshot: snapshot(level: 74), height: 64).accessibilityValue
            == "50 per cent to level 75")
        #expect(SkillProgressCopy.accessibilityValue(level: 88, progress: 0) == "0 per cent to level 89")
        #expect(SkillProgressCopy.accessibilityValue(level: LevelCurve.maximumLevel, progress: 1) == "maximum level")
    }

    @Test("Phone and Watch Home read one headline, led by the shared metric")
    @MainActor
    func homeHeadlineIsShared() {
        // Both Home screens and the Watch's complication publisher read
        // `SkillGridViewModel.homeHeadline`; it must be the shared model of
        // the grid's own numbers, not a second calculation.
        let model = SkillGridViewModel.preview()
        let levels = Dictionary(uniqueKeysWithValues: model.snapshots.map { ($0.skill, $0.level) })
        #expect(model.homeHeadline == HomeHeadline(levelsBySkill: levels))
        #expect(model.homeHeadline.lead.metric == HomeHeadline.leadMetric)
        #expect(model.homeHeadline.lead.value == model.fitnessLevel)
        #expect(model.homeHeadline.secondary.value == model.totalLevel)
    }

    @Test("The panel never denominates in the level cap")
    func noCapInTheDenominator() {
        // The bug this replaces: every tile read `level / 99`, whatever the
        // skill was worth. A snapshot below the cap must not report the cap.
        let s = snapshot(level: 74)
        #expect(s.level != LevelCurve.maximumLevel)
        #expect(s.displayedCurrentLevel != LevelCurve.maximumLevel)
    }
}
