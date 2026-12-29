import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

@Suite("Calibration careers")
struct CalibrationRunnerTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    private func manifest() throws -> CalibrationManifest {
        try CalibrationManifest.load(from: root.appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json"))
    }
    private func candidate(requirement: Int = 1, density: Double = 1) -> CalibrationCandidate {
        .init(id: "scripted", base: 5, residualCoefficient: 0, density: density,
              items: [.init(id: "rare", slot: 0, tier: 2, factor: 8, requiredLevel: requirement, rate: 0.01)], control: nil)
    }
    @Test func registeredBaselineMatches() throws {
        let m = try manifest()
        let c = try #require(m.candidates().first { $0.id == "registered-v2" })
        let runner = CalibrationRunner(manifest: m, repositoryRoot: root)
        let generalist = try runner.runCareer(candidate: c, schedule: m.schedules[0], seed: 0)
        for (level, years) in [80: 1.4246575342465753, 90: 2.5342465753424657, 95: 3.4794520547945207, 99: 4.561643835616438] {
            let milestone = try #require(generalist.milestones.first { $0.skill == "chest" && $0.level == level })
            #expect(try #require(milestone.day) / 365 == years)
        }
        let specialist = try runner.runCareer(candidate: c, schedule: m.schedules[1], seed: 0)
        #expect(try #require(specialist.milestones.first { $0.skill == "chest" && $0.level == 99 }?.day) / 365 == 2.410045662100468)
        #expect(generalist.checkpoints.allSatisfy { $0.skills.count == 15 })
        #expect(generalist.checkpoints[0].intensityBaseXP > generalist.checkpoints[0].unmodifiedBaseXP)
        #expect(generalist.checkpoints.map(\.name) == ["workout-1", "workout-3", "workout-10", "day-7", "day-28", "day-84", "day-1825", "day-3650"])
    }

    @Test func fiveYearPZeroWithoutGearMatchesLiteralCalibrationTable() throws {
        let m = try manifest()
        let runner = CalibrationRunner(manifest: m, repositoryRoot: root)
        let literals: [(base: Double, xp: Double, level: Int)] = [
            (5, 36_953.47287900394, 39),
            (10, 73_906.94575800787, 46),
            (25, 184_767.36439502114, 56),
            (50, 369_534.7287900423, 63),
            (250, 1_847_673.6439502037, 79)
        ]
        for expected in literals {
            let candidate = CalibrationCandidate(id: "literal-base-\(expected.base)", base: expected.base,
                residualCoefficient: 0, density: 0, items: [], control: nil)
            let career = try runner.runCareer(candidate: candidate, schedule: m.schedules[0], seed: 0)
            let checkpoint = try #require(career.checkpoints.first { $0.name == "day-1825" })
            let chest = try #require(checkpoint.skills.first { $0.skill == "chest" })
            #expect(abs(chest.xp - expected.xp) < 1e-7)
            #expect(chest.level == expected.level)
        }
    }
    @Test func dropCannotBoostItsOwnWorkout() throws {
        let m = try manifest()
        let runner = CalibrationRunner(manifest: m, repositoryRoot: root, unitDraw: { _, _, _ in 0 })
        let equipped = try runner.runCareer(candidate: candidate(), schedule: m.schedules[0], seed: 0)
        let never = try runner.runCareer(candidate: candidate(), schedule: m.schedules[0], seed: 0, variant: "never-equip")
        #expect(equipped.checkpoints[0].earnedXP == never.checkpoints[0].earnedXP)
        #expect(equipped.checkpoints[1].earnedXP > never.checkpoints[1].earnedXP)
        #expect(equipped.firstUsableUpgradeDay == 5)
        let delayed = try runner.runCareer(candidate: candidate(), schedule: m.schedules[0], seed: 0, variant: "delayed-equip")
        #expect(delayed.firstUsableUpgradeDay == 10)
    }
    @Test func requirementBoundary() throws {
        let items = candidate(requirement: 5).items
        #expect(try CalibrationRunner.eligibleLoadout(items: items, acquiredAt: ["rare": 0], level: 4, workout: 1, delay: 0).isEmpty)
        #expect(try CalibrationRunner.eligibleLoadout(items: items, acquiredAt: ["rare": 0], level: 5, workout: 1, delay: 0) == items)
    }
    @Test func uncappedProductAndUniqueOwnership() throws {
        let items = (0..<3).map { CalibrationItem(id: "rare\($0)", slot: $0, tier: 2, factor: 8, requiredLevel: 1, rate: 0.01) }
        let c = CalibrationCandidate(id: "product", base: 5, residualCoefficient: 0, density: 1, items: items, control: nil)
        let m = try manifest()
        let career = try CalibrationRunner(manifest: m, repositoryRoot: root, unitDraw: { _, _, _ in 0 })
            .runCareer(candidate: c, schedule: m.schedules[0], seed: 0)
        #expect(career.finalGearFactor == 512)
        #expect(career.ownedItemIDs.count == 3)
        #expect(career.duplicateWins > 3)
    }
    @Test func dryAndLuckyCareersRemainPossible() throws {
        let m = try manifest()
        let dry = try CalibrationRunner(manifest: m, repositoryRoot: root, unitDraw: { _, _, _ in 0.999 })
            .runCareer(candidate: candidate(requirement: 99), schedule: m.schedules[0], seed: 1)
        #expect(dry.ownedItemIDs.isEmpty)
        #expect(dry.longestDryWorkouts == 731)
        #expect(dry.longestDryDays == 3650)
        let lucky = try CalibrationRunner(manifest: m, repositoryRoot: root, unitDraw: { _, _, _ in 0 })
            .runCareer(candidate: candidate(requirement: 99), schedule: m.schedules[0], seed: 1)
        #expect(lucky.ownedItemIDs == ["rare"])
        #expect(lucky.checkpoints[0].gearFactor == 1)
        #expect(lucky.firstItemDay == 0)
    }
    @Test func pairedDrawsAndZeroChance() throws {
        let m = try manifest()
        let runner = CalibrationRunner(manifest: m, repositoryRoot: root)
        #expect(try runner.draw(seed: 7, sourceOrdinal: 1, itemID: "rare") == runner.draw(seed: 7, sourceOrdinal: 1, itemID: "rare"))
        #expect(try runner.draw(seed: 7, sourceOrdinal: 1, itemID: "rare") != runner.draw(seed: 7, sourceOrdinal: 2, itemID: "rare"))
        #expect(try CalibrationRunner.entryChance(quality: 0, reference: 100, density: 1, rate: 0.2) == 0)
        let zero = try CalibrationRunner(manifest: m, repositoryRoot: root, unitDraw: { _, _, _ in 0 })
            .runCareer(candidate: candidate(density: 0), schedule: m.schedules[0], seed: 0)
        #expect(zero.ownedItemIDs.isEmpty)
    }
    @Test func invalidArithmeticFails() throws {
        let m = try manifest()
        let runner = CalibrationRunner(manifest: m, repositoryRoot: root, unitDraw: { _, _, _ in 1 })
        #expect(throws: (any Error).self) { try runner.runCareer(candidate: candidate(), schedule: m.schedules[0], seed: 0) }
        #expect(throws: (any Error).self) { try CalibrationRunner.entryChance(quality: .infinity, reference: 1, density: 1, rate: 0.1) }
        #expect(throws: (any Error).self) { try CalibrationRunner.entryChance(quality: 1, reference: 1, density: 20, rate: 0.2) }
        #expect(throws: (any Error).self) { try runner.runCareer(candidate: candidate(), schedule: m.schedules[0], seed: -1) }
    }

    @Test func horizonEquippedIDsMatchCurrentEligibility() throws {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(manifest())) as? [String: Any])
        object["horizonDays"] = 408
        object["checkpointDays"] = [355, 360, 408]
        let m = try JSONDecoder().decode(CalibrationManifest.self, from: JSONSerialization.data(withJSONObject: object))
        func neutralItem(requiredLevel: Int) -> CalibrationCandidate {
            .init(id: "eligibility", base: 250, residualCoefficient: 0, density: 1,
                  items: [.init(id: "neutral", slot: 0, tier: 0, factor: 1, requiredLevel: requiredLevel, rate: 0.2)], control: nil)
        }
        let runner = CalibrationRunner(manifest: m, repositoryRoot: root, unitDraw: { _, _, _ in 0 })
        let baseline = try runner.runCareer(candidate: neutralItem(requiredLevel: 1), schedule: m.schedules[0], seed: 0, variant: "absence-current")
        let earlier = try #require(baseline.checkpoints.first { $0.name == "day-355" }?.skills.first { $0.skill == "chest" })
        let result = try runner.runCareer(candidate: neutralItem(requiredLevel: earlier.level), schedule: m.schedules[0], seed: 0, variant: "absence-current")
        let beforeAbsence = try #require(result.checkpoints.first { $0.name == "day-360" })
        let horizon = try #require(result.checkpoints.first { $0.name == "day-408" })
        #expect(beforeAbsence.equippedItems == 1)
        #expect(horizon.equippedItems == 0)
        #expect(result.ownedItemIDs == ["neutral"])
        #expect(result.equippedItemIDs.isEmpty)
    }
}
