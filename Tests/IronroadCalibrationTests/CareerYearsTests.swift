import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

@Suite("Years of made-up weeks")
struct CareerYearsTests {
    private static let mixed = CareerYears.lives[2], quiet = CareerYears.lives[4]

    @Test("The same player lives the same years twice, and every year adds to the last")
    func repeats() throws {
        let career = try CareerYears.career(Self.mixed, years: 2, seed: 1)
        #expect(try career == CareerYears.career(Self.mixed, years: 2, seed: 1))
        let (first, second) = (career.years[0], career.years[1])
        #expect(career.years.count == 2 && first.sessions > 300 && second.sessions > first.sessions)
        #expect(second.kinetics > first.kinetics && second.movePoints > first.movePoints && second.lamps > first.lamps)
        #expect(second.totalLevel > first.totalLevel && first.pieces.isSubset(of: second.pieces))
        // Muscle memory forges beside what is earned.
        #expect(second.kinetics >= Int(second.earnedXP / Double(Kinetics.xpPerCoin)))
    }

    @Test("Each life earns from what it does, and finds only what its own sessions can hold")
    func ownKind() throws {
        let career = try CareerYears.career(Self.quiet, years: 2, seed: 2)
        let has = try #require(career.years.last)
        #expect(has.bestLevels[.prayer, default: 1] > 40 && has.bestLevels[.flexibility, default: 1] > 40)
        #expect(has.bestLevels[.chest] == 1 && has.pieces.isDisjoint(with: OutfitLadder.live.itemIDs))
        #expect(!has.pieces.isDisjoint(with: SkillGearRules.live.itemIDs))
        #expect(has.visits > 0, "The weekly walk is what the Roadwarden comes after")
    }

    @Test("Without the gear Prayer climbs no faster, and without lamps nothing is granted")
    func without() throws {
        let geared = try CareerYears.career(Self.quiet, years: 3, seed: 3)
        let bare = try CareerYears.career(Self.quiet, years: 3, seed: 3, without: .skillGear)
        let dark = try CareerYears.career(Self.quiet, years: 3, seed: 3, without: .lamps)
        let (with, bareEnd, darkEnd) = try (#require(geared.years.last), #require(bare.years.last), #require(dark.years.last))
        #expect(with.earnedXP > bareEnd.earnedXP)
        #expect(with.lampXP > 0 && darkEnd.lampXP == 0)
    }

    @Test("Three short sittings a day find about what one long one does")
    func sittingsShareTheDay() throws {
        let whole = CareerYears.Life(title: "One of thirty", sittingDays: [0, 1, 2, 3, 4, 5, 6], sittingMinutes: 30)
        let once = try #require(CareerYears.career(whole, years: 2, seed: 5).years.last)
        var split = whole
        split.sittingMinutes = 10
        split.sittingsADay = 3
        let thrice = try #require(CareerYears.career(split, years: 2, seed: 5).years.last)
        // Fragments are found for as long as they sit. Lamps stop at 99, where there is nothing left to rub them on.
        #expect(thrice.sessions == 3 * once.sessions && once.fragments > 200, "\(once.fragments) fragments")
        print("CAREER-LAMPS \(once.lamps) once, \(thrice.lamps) in three sittings; \(once.fragments) and \(thrice.fragments) fragments")
        // Two thirds of the smaller: a run found 101 and 95.
        #expect(min(once.lamps, thrice.lamps) > 63, "\(once.lamps) and \(thrice.lamps) lamps")
        #expect(Double(thrice.fragments) < 1.4 * Double(once.fragments), "\(thrice.fragments) fragments against \(once.fragments)")
        #expect(Double(thrice.lamps) < 1.4 * Double(once.lamps), "\(thrice.lamps) lamps against \(once.lamps)")
    }

    @Test("Hard fading never leaves more than Easy does")
    func fading() throws {
        let rare = CareerYears.lives[5]
        let easy = try CareerYears.career(rare.fadingAt(.easy), years: 1, seed: 4), hard = try CareerYears.career(rare.fadingAt(.hard), years: 1, seed: 4)
        let (gentle, steep) = try (#require(easy.years.last), #require(hard.years.last))
        #expect(gentle.levelsFaded <= steep.levelsFaded && gentle.sessions == steep.sessions)
    }

    @Test("The report has a table for every life")
    func report() throws {
        let report = try CareerYearsReport.render(players: 1, years: 1)
        for life in CareerYears.lives { #expect(report.contains("## \(life.title)\n")) }
    }
}
