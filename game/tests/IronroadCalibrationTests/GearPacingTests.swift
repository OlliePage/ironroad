import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

@Suite("Gear pacing, in workouts")
struct GearPacingTests {
    private typealias Piece = GearPacing.Piece
    private typealias Rules = GearPacing.Rules

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private static let armour: [GearPacing.Slot] = [.head, .body, .legs, .hands, .feet]

    // MARK: - Scoring

    /// Eight sets of ten at 75%, worked by hand from the published formula: a
    /// best of 0.9 body masses, and the small level bonus of a level 1 skill.
    @Test("The first workout pays exactly what the released formula says")
    func firstWorkoutMatchesTheFormula() throws {
        let style = GearPacing.PlayStyle(title: "Bench", sessions: [[.init("79D0BB3A", sets: 8, strength: 1.5)]], daysBetween: 2)
        let chest = 8.0 * 10 * 250 * pow(0.75, 2.5) * 0.9.squareRoot()
        let career = try GearPacing.career(style: style, rules: GearPacing.today, seed: 0, horizon: 1)
        #expect(abs(career.firstWorkoutEffort - chest * 1.66) < 1, "chest in full, shoulders and triceps at a third")
        #expect(career.firstWorkoutLevel == LevelCurve.level(forXP: Int(chest * (1 + 9 * pow(1.0 / 99, 2)))))
    }

    @Test("Moving no dial leaves the live scoring rules untouched")
    func undialledRulesAreTheLiveOnes() {
        let live = ScoringVersion.current
        let version = GearPacing.today.version
        #expect(version.lifting == live.lifting)
        #expect(version.levelMultiplierCoefficient == live.levelMultiplierCoefficient)
        #expect(version.strengthExponent == live.strengthExponent)
        #expect(version.skillsTakingLevelMultiplier == live.skillsTakingLevelMultiplier)
    }

    @Test("The modelled hard workout earns about what a real one does")
    func hardWorkoutMatchesARealOne() throws {
        let real = try CalibrationFixtures.load(named: "full-body-a", repositoryRoot: root)
        let version = GearPacing.today.version
        var fold = Projection.Accumulator(versions: [version.id: version])
        try fold.append(.workout(.init(id: "real", occurredAt: real.occurredAt, scoringVersion: version.id, exercises: real.exercises,
            energyMultiplier: 1, bodyMassKilograms: real.bodyMassKilograms, deleted: false)))
        let paid = try #require(fold.lastWorkoutScoringResult).unmodified.xpBySkill.values.reduce(0, +)
        let modelled = try GearPacing.career(style: GearPacing.hard, rules: GearPacing.today, seed: 0, horizon: 1).firstWorkoutEffort
        #expect((0.8...1.25).contains(modelled / paid), "modelled \(Int(modelled)), real \(Int(paid))")
    }

    @Test("Training every ten days takes as many workouts as training three times a week")
    func cadenceDoesNotChangeTheCount() throws {
        let rarely = GearPacing.PlayStyle(title: "Rarely", sessions: GearPacing.regular.sessions, daysBetween: 10)
        let rules = GearPacing.options[1].rules()
        #expect(try GearPacing.career(style: rarely, rules: rules, seed: 1, horizon: 120)
            == GearPacing.career(style: GearPacing.regular, rules: rules, seed: 1, horizon: 120))
    }

    // MARK: - Wearing

    @Test("The best piece in each slot counts once, and five of an outfit add its bonus")
    func loadoutArithmetic() {
        let rules = Rules(xpRate: 1, bonusAt99: 10,
            pieces: Self.armour.map { Piece(id: "\($0)", slot: $0, grade: .early, level: 1, multiplier: 1.1, outfit: "set") } + [
                Piece(id: "helm", slot: .head, grade: .end, level: 50, multiplier: 2),
                Piece(id: "bar", slot: .weapon, grade: .early, level: 1, needs: .chest, multiplier: 1.5, skills: [.chest], barbellOnly: true)
            ], outfits: [.init(id: "set", fullBonus: 1.2)])
        func worn(_ skill: Skill, best: Int, barbell: Bool = false) -> Double {
            let loadout = GearPacing.loadout(rules: rules, owned: Set(rules.pieces.indices)) { $0 == .quads ? best : 1 }
            return GearPacing.multiplier(rules: rules, worn: loadout, skill: skill, barbell: barbell)
        }
        let set = pow(1.1, 5) * 1.2
        #expect(abs(worn(.back, best: 49) - set) < 1e-12)
        #expect(abs(worn(.back, best: 50) - pow(1.1, 4) * 2) < 1e-12, "a better helm breaks the outfit and its bonus")
        #expect(abs(worn(.chest, best: 1, barbell: true) - set * 1.5) < 1e-12)
        #expect(abs(worn(.chest, best: 1) - set) < 1e-12, "a barbell does nothing for a dumbbell lift")
    }

    @Test("A piece that asks for one skill ignores levels in the others")
    func needsAreCheckedOnTheirOwnSkill() {
        let rules = Rules(xpRate: 1, bonusAt99: 10,
                          pieces: [Piece(id: "bar", slot: .weapon, grade: .mid, level: 25, needs: .chest, multiplier: 1.1)])
        #expect(GearPacing.loadout(rules: rules, owned: [0]) { $0 == .back ? 90 : 24 }.isEmpty)
        #expect(GearPacing.loadout(rules: rules, owned: [0]) { $0 == .chest ? 25 : 1 } == [0])
    }

    @Test("Gear left in the bag changes nothing")
    func unwornGearIsNeutral() throws {
        let helm = [Piece(id: "helm", slot: .head, grade: .early, level: 1, multiplier: 2, oneIn: 1)]
        let bagged = try GearPacing.career(style: GearPacing.hard, rules: .init(xpRate: 1, bonusAt99: 10, pieces: helm,
            wearsGear: false), seed: 3, horizon: 40)
        let bare = try GearPacing.career(style: GearPacing.hard, rules: GearPacing.today, seed: 3, horizon: 40)
        #expect(bagged.finds == 40)
        #expect(bagged.workoutsToLevel == bare.workoutsToLevel)
        #expect(bagged.gearShare == 0 && bagged.firstWorn == nil)
    }

    // MARK: - Drops

    @Test("A drop never helps the workout that found it")
    func dropsHelpFromTheNextWorkout() throws {
        let rules = Rules(xpRate: 1, bonusAt99: 10,
                          pieces: [Piece(id: "helm", slot: .head, grade: .early, level: 1, multiplier: 2, oneIn: 1)])
        let career = try GearPacing.career(style: GearPacing.hard, rules: rules, seed: 0, horizon: 1)
        #expect(career.finds == 1 && career.firstWorn == nil && career.gearShare == 0)
        #expect(try GearPacing.career(style: GearPacing.hard, rules: rules, seed: 0, horizon: 2).firstWorn == 2)
    }

    private func finds(_ style: GearPacing.PlayStyle, rate: Double = 1, multiplier: Double = 1) throws -> Int {
        let rules = Rules(xpRate: rate, bonusAt99: 1,
            pieces: Self.armour.map { Piece(id: "\($0)", slot: $0, grade: .early, level: 1, multiplier: multiplier) },
            drops: .oneRoll(barbellOdds: 1))
        return try GearPacing.careers(style: style, rules: rules, count: 20, horizon: 40).reduce(0) { $0 + $1.finds }
    }

    @Test("Drops follow the work done: more for a harder workout, no fewer at a lower XP rate, and gear helps")
    func oddsFollowTheWork() throws {
        let short = try finds(GearPacing.short)
        #expect(try finds(GearPacing.hard) > short, "EP3")
        #expect(try finds(GearPacing.short, rate: 0.25) == short)
        #expect(try finds(GearPacing.short, multiplier: 1.3) > short, "EP4")
    }

    // MARK: - Results

    @Test("Careers come back in seed order and repeat exactly")
    func careersAreDeterministic() throws {
        let rules = GearPacing.options[1].rules()
        let batch = try GearPacing.careers(style: GearPacing.regular, rules: rules, count: 6, horizon: 40)
        #expect(batch == (try (0..<6).map { try GearPacing.career(style: GearPacing.regular, rules: rules, seed: $0, horizon: 40) }))
        #expect(Set(batch.map(\.firstWorn)).count > 1, "different seeds should have different luck")
    }

    /// Repeats every section that needs no long run, and the first three
    /// lifters of each option, which move if the scoring or the model does.
    @Test("The committed report is current, and every option meets the target")
    func reportIsCurrent() throws {
        let report = try String(contentsOf: root.appendingPathComponent("tools/qa/calibration/gear-grades/report.md"), encoding: .utf8)
        let stale: Comment = """
            tools/qa/calibration/gear-grades/report.md is stale. Delete it, then run: swift run --package-path game -c release \
            ironroad-gear-calibrate --output tools/qa/calibration/gear-grades/report.md
            """
        for section in GearPacingReport.fixedSections { #expect(report.contains(section), stale) }
        let careers = try GearPacing.options.map {
            try GearPacing.careers(style: GearPacing.hard, rules: $0.rules(), count: 3, horizon: GearPacing.horizon)
        }
        #expect(report.contains(GearPacingReport.repeatCheck(careers)), stale)
        for career in careers.joined() {
            #expect((260...365).contains(try #require(career.workoutsToLevel[99])), "EP11")
        }
    }

    /// `design/` is not copied into the Linux test image, so this only runs in a checkout.
    @Test("The approved pieces match the approved catalogue")
    func approvedPiecesMatchTheCatalogue() throws {
        let url = root.appendingPathComponent("design/items/approved/armoury-v1/balance-draft/catalogue.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        struct Catalogue: Decodable {
            struct Item: Decodable {
                struct Requirement: Decodable { let skill: String?, level: Int }
                struct Boost: Decodable {
                    let skills: [String], multiplier_numerator: Double, multiplier_denominator: Double, exercise_filter: String?
                }
                let asset_id: String, grade: String?, requirement: Requirement?, xp_boosts: [Boost]
            }
            let items: [Item]
        }
        let lifting = Set(Skill.lifting.map(\.rawValue))
        let approved = try JSONDecoder().decode(Catalogue.self, from: Data(contentsOf: url)).items
            .filter { $0.xp_boosts.contains { !lifting.isDisjoint(with: $0.skills) } }
        let pieces = GearPacing.approvedPieces(meetsArmourNeeds: true).filter { $0.id != "ironbound_barbell" }
        #expect(Set(approved.map(\.asset_id)) == Set(pieces.map(\.id)))
        for item in approved {
            let piece = try #require(pieces.first { $0.id == item.asset_id })
            let boost = try #require(item.xp_boosts.first)
            #expect(piece.level == item.requirement?.level)
            #expect("\(piece.grade)" == item.grade)
            #expect(abs(piece.multiplier - boost.multiplier_numerator / boost.multiplier_denominator) < 1e-12)
            #expect((piece.skills ?? Set(Skill.lifting)) == Set(boost.skills.compactMap(Skill.init(rawValue:))))
            #expect(piece.barbellOnly == (boost.exercise_filter == "barbell"))
        }
    }
}
