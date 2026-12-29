import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

@Suite("The economy rehearsal")
struct EconomyRehearsalTests {
    private typealias Player = EconomyRehearsal.Player
    private typealias Switches = EconomyRehearsal.Switches

    private static func level(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, level) })
    }

    /// At level 99 nothing about the player moves, so two careers on the same
    /// luck differ only by what is switched on.
    private static let maxed = Player(title: "Maxed", style: GearPacing.regular, levels: level(99), trained: 900)

    private static func career(_ player: Player, _ switches: Switches, workouts: Int = 60) throws -> EconomyRehearsal.Career {
        try EconomyRehearsal.career(player: player, switches: switches, seed: 3, finish: .workouts(workouts))
    }

    /// `GearEngineCareerTests` holds the same line for the outfits.
    @Test("With nothing switched on, a career is the one the gear study measured", arguments: GearPacing.styles.indices)
    func todayIsTheStudys(style: Int) throws {
        let style = GearPacing.styles[style]
        let study = try GearPacing.career(style: style, rules: GearPacing.today, seed: 0, horizon: 5_000)
        let career = try EconomyRehearsal.career(player: .init(title: style.title, style: style), switches: .today, seed: 0)
        #expect(career.workoutsToBest == study.workoutsToLevel)
        #expect(career.workoutsToBest[99] == career.paid.count)
        #expect(career.finds == 0)
    }

    @Test("Players start at the levels they are given, faded by the time away")
    func startingLevels() throws {
        #expect(try Self.career(.init(title: "New", style: GearPacing.hard), .release, workouts: 1).startingLevels
            == Self.level(LevelCurve.minimumLevel))
        #expect(try Self.career(Self.maxed, .release, workouts: 1).startingLevels == Self.level(99))
        let weeksOff = Player(title: "Back", style: GearPacing.regular, levels: Self.level(60), trained: 150, daysAway: 56)
        let back = try Self.career(weeksOff, .release, workouts: 1)
        // Three weeks' grace, then half of the twelve levels that can fade every four weeks.
        #expect(back.startingLevels.values.allSatisfy { (49..<58).contains($0) }, "\(back.startingLevels)")
    }

    @Test("A bonus weekend pays the workouts on it half again, and touches nothing else")
    func weekends() throws {
        let without = try Self.career(Self.maxed, .neglect, workouts: 156), with = try Self.career(Self.maxed, .weekends, workouts: 156)
        #expect((2...12).contains(with.weekendWorkouts.count))
        #expect(without.weekendWorkouts.isEmpty && without.paid.count == 156)
        for (index, pay) in zip(without.paid, with.paid).enumerated() {
            #expect(abs(pay.1 / pay.0 - (with.weekendWorkouts.contains(index) ? 1.5 : 1)) < 1e-9, "workout \(index)")
        }
        #expect(with.finds == without.finds && with.finds > 0)
    }

    @Test("Chasing weekends puts exactly two sessions on each")
    func chasing() throws {
        var chaser = Self.maxed
        chaser.chasesWeekends = true
        // A year of training three times a week, and six weekends in it.
        let year = try Self.career(chaser, .release, workouts: 156).weekendWorkouts
        #expect((10...14).contains(year.count) && year.count.isMultiple(of: 2), "\(year)")
        #expect(stride(from: 0, to: year.count - 1, by: 2).allSatisfy { year[$0] + 1 == year[$0 + 1] }, "\(year)")
    }

    @Test("Only the first session back earns the comeback bonus")
    func comeback() throws {
        let weeksOff = Player(title: "Back", style: GearPacing.regular, levels: Self.level(60), trained: 150, daysAway: 56)
        let single = try Self.career(weeksOff, .weekends), double = try Self.career(weeksOff, .release)
        #expect(single.comebackWorkouts.isEmpty && double.comebackWorkouts == [0])
        #expect(try abs(#require(double.paid.first) / #require(single.paid.first) - 2) < 1e-9)
        #expect(try #require(double.workoutsToRegain) <= #require(single.workoutsToRegain))
    }

    /// The gap runs from the end of one session to the start of the next, so
    /// the same evening every week is an hour short of it.
    @Test("Training every eighth day earns the comeback bonus once every four weeks, and weekly never")
    func everyEighthDay() throws {
        func every(_ days: Double) throws -> [Int] {
            let rhythm = GearPacing.PlayStyle(title: "Every \(days) days", sessions: GearPacing.regular.sessions, daysBetween: days)
            return try Self.career(.init(title: "Rare", style: rhythm), .release, workouts: 10).comebackWorkouts
        }
        #expect(try every(8) == [1, 5, 9])
        #expect(try every(7).isEmpty)
        #expect(try Self.career(.init(title: "Often", style: GearPacing.hard), .release, workouts: 10).paid.count == 10)
    }

    @Test("A creatine shake lifts the next workout by a tenth, about once in forty")
    func shakes() throws {
        var switches = Switches.weekends
        switches.shakes = true
        let without = try Self.career(Self.maxed, .weekends, workouts: 900), with = try Self.career(Self.maxed, switches, workouts: 900)
        #expect(without.shakeWorkouts.isEmpty && (8...45).contains(with.shakeWorkouts.count), "\(with.shakeWorkouts.count)")
        for (index, pay) in zip(without.paid, with.paid).enumerated() {
            #expect(abs(pay.1 / pay.0 - (with.shakeWorkouts.contains(index) ? 1.1 : 1)) < 1e-9, "workout \(index)")
        }
    }

    @Test("A Bonus XP Potion doubles the next workout, about once in ten, and no workout uses two drinks")
    func potions() throws {
        let without = try Self.career(Self.maxed, .weekends, workouts: 900), with = try Self.career(Self.maxed, .release, workouts: 900)
        #expect(without.potionWorkouts.isEmpty && (60...120).contains(with.potionWorkouts.count), "\(with.potionWorkouts.count)")
        // The potion is drunk first, so a shake waits for a workout without one.
        #expect(!with.shakeWorkouts.isEmpty && Set(with.shakeWorkouts).isDisjoint(with: with.potionWorkouts))
        for (index, pay) in zip(without.paid, with.paid).enumerated() {
            let drink = with.potionWorkouts.contains(index) ? 2 : with.shakeWorkouts.contains(index) ? 1.1 : 1
            #expect(abs(pay.1 / pay.0 - drink) < 1e-9, "workout \(index)")
        }
    }

    @Test("No workout is doubled twice, however often a player takes a week off")
    func onePotionOrOneComeback() throws {
        let rhythm = GearPacing.PlayStyle(title: "Every eighth day", sessions: GearPacing.regular.sessions, daysBetween: 8)
        let career = try Self.career(.init(title: "Rare", style: rhythm), .release, workouts: 400)
        #expect(career.comebackWorkouts.count == 100 && career.potionWorkouts.count > 15)
        #expect(Set(career.comebackWorkouts).isDisjoint(with: career.potionWorkouts))
    }

    @Test("Everything on one session multiplies together")
    func stacking() throws {
        func paid(wearing grade: OutfitGrade?, stacked: Bool) throws -> [Skill: Double] {
            try EconomyRehearsal.session(0, player: Self.maxed, switches: .release, wearing: grade, stacked: stacked)
        }
        let plain = try paid(wearing: nil, stacked: false)
        let career = try Self.career(Self.maxed, .neglect, workouts: 1)
        #expect(try abs(plain.values.reduce(0, +) / #require(career.paid.first) - 1) < 1e-9)
        // Half again for the weekend, double for the return, and a tenth each for the shake and fresh legs.
        let bonuses = 1.5 * 2 * 1.1 * 1.1
        let cases: [(grade: OutfitGrade?, stacked: Bool, times: Double)] = [(.end, false, 7), (nil, true, bonuses), (.end, true, 7 * bonuses)]
        for (grade, stacked, times) in cases {
            let more = try paid(wearing: grade, stacked: stacked)
            for (skill, xp) in plain { #expect(abs((more[skill] ?? 0) / xp - times) < 1e-9, "\(skill) \(times)") }
        }
    }

    @Test("The neglect bonus closes a lopsided player's gap sooner")
    func neglect() throws {
        let legs: Set<Skill> = [.quads, .hamstrings, .glutes, .calves]
        let levels = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, legs.contains($0) ? 15 : 60) })
        let player = Player(title: "Lopsided", style: GearPacing.regular, levels: levels, trained: 150)
        let slow = try Self.career(player, .outfits, workouts: 400), fast = try Self.career(player, .neglect, workouts: 400)
        #expect(try #require(fast.workoutsToCatchUp) < #require(slow.workoutsToCatchUp))
        #expect(slow.biggestJump > 0)
    }

    @Test("Move Points follow the work alone, whatever is switched on")
    func movePoints() throws {
        let beginner = Player(title: "New", style: GearPacing.regular)
        let earned = try [Switches.today, .outfits, .neglect, .weekends, .release, .outfitsOff].map { try Self.career(beginner, $0).movePoints }
        #expect(Set(earned).count == 1 && earned[0] > 0, "\(earned)")
    }

    @Test("Every 4,000 XP paid forges one of the Kinetics, and what is left over carries on")
    func kinetics() throws {
        let career = try Self.career(Self.maxed, .release, workouts: 156)
        #expect(career.kinetics == Int(career.paid.reduce(0, +) / 4_000) && career.kinetics > 0)
        // Regained levels forge too, as they do on the server.
        let weeksOff = Player(title: "Back", style: GearPacing.regular, levels: Self.level(60), trained: 150, daysAway: 56)
        let back = try Self.career(weeksOff, .release, workouts: 20)
        #expect(back.kinetics > Int(back.paid.reduce(0, +) / 4_000))
    }

    @Test("The merchant sells the dearest piece a player lacks, may wear and can pay for")
    func merchant() throws {
        var open = Switches.release
        open.merchant = true
        let found = try Self.career(Self.maxed, .release, workouts: 300), bought = try Self.career(Self.maxed, open, workouts: 300)
        // Four Leather pieces at 8 Kinetics and three Plate at 32, each bought once unless it was found first.
        #expect(found.bought.isEmpty && (4...7).contains(bought.bought.count) && Set(bought.bought).count == bought.bought.count)
        let leather = (found: found.pieces[.early, default: 0], bought: bought.pieces[.early, default: 0])
        #expect(leather.bought >= 4 && leather.found < leather.bought, "\(leather)")
        #expect(bought.kinetics > found.kinetics, "Worn sooner, Plate earns more")
        let poor = try Self.career(.init(title: "New", style: GearPacing.hard), open, workouts: 1)
        #expect(poor.kinetics < 8 && poor.bought.isEmpty)
    }

    @Test("The longest wait counts the workouts between two finds, or since the last one")
    func longestWait() throws {
        #expect(try Self.career(Self.maxed, .today, workouts: 30).longestWait == 30)
        let career = try Self.career(Self.maxed, .release, workouts: 300)
        #expect(career.finds > 0 && career.longestWait * (career.finds + 1) >= 300 - career.finds && career.longestWait < 100)
    }

    @Test("A maxed player fills the strongest outfit and still finds pieces of every weaker one")
    func maxedFinds() throws {
        let career = try Self.career(Self.maxed, .release, workouts: 900)
        #expect(career.pieces[.end] == 5 && career.fullOutfit[.end] != nil)
        #expect(OutfitGrade.allCases.allSatisfy { career.pieces[$0, default: 0] > 0 }, "\(career.pieces)")
        #expect(career.finds - career.repeats == career.pieces.values.reduce(0, +))
        #expect(try #require(career.lastNewPiece) <= 900)
    }

    @Test("The committed report is current, and every bonus together still meets the target")
    func reportIsCurrent() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let report = try String(contentsOf: root.appendingPathComponent("tools/qa/calibration/economy/report.md"), encoding: .utf8)
        let stale: Comment = """
            tools/qa/calibration/economy/report.md is stale. Delete it, then run: swift run --package-path game -c release \
            ironroad-gear-calibrate --economy --output tools/qa/calibration/economy/report.md
            """
        for section in EconomyReport.fixedSections { #expect(report.contains(section), stale) }
        #expect(report.contains(try EconomyReport.repeatCheck()), stale)
        for career in try EconomyRehearsal.careers(player: .init(title: "Hard", style: GearPacing.hard), switches: .release, count: 8) {
            #expect((260...365).contains(try #require(career.workoutsToBest[99])), "EP11")
        }
    }
}
