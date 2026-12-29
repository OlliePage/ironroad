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

    @Test("A skill below its best is read against its best, and a fight against the level it began on")
    func belowItsBest() {
        var s = snapshot(level: 55)
        s.best = 56
        s.peakLevel = 57 // The rules' number, which the panel never shows.
        #expect(s.displayedCurrentLevel == 55 && s.displayedBaseLevel == 56 && s.levelsLost == 1)
        s.currentLevel = 50
        #expect(s.displayedBaseLevel == 55)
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
