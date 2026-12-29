import Foundation
import Testing
@testable import IronroadCalibration

@Suite("Calibration report arithmetic")
struct CalibrationReportTests {
    @Test func pairedDifferencesMatchSeedsAndKeepCensoringExplicit() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let manifest = try CalibrationManifest.load(from: root.appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json"))
        let candidate = CalibrationCandidate(id: "paired", base: 5, residualCoefficient: 0, density: 1,
            items: [.init(id: "unreachable", slot: 0, tier: 2, factor: 8, requiredLevel: 99, rate: 0.01)], control: nil)
        let runner = CalibrationRunner(manifest: manifest, repositoryRoot: root, unitDraw: { _, _, _ in 0.999 })
        let primary = try [0, 1].map { try runner.runCareer(candidate: candidate, schedule: manifest.schedules[0], seed: $0) }
        let variant = try [1, 0].map { try runner.runCareer(candidate: candidate, schedule: manifest.schedules[0], seed: $0, variant: "never-equip") }
        let group = try CalibrationGroup.summarize(variant, declaredTiers: ["tier-2"], pairedWith: primary)
        #expect(group.tierEligibilityDays["tier-2"]?.unreachedFraction == 1)
        #expect(group.pairedDifferences["day-3650.chest.xp"]?.p50 == 0)
        #expect(group.pairedDifferences["milestone.chest.99.days"]?.unpairedFraction == 1)
        #expect(group.pairedDifferences["milestone.chest.99.days"]?.p50 == nil)
        #expect(throws: (any Error).self) { try CalibrationGroup.summarize(variant, pairedWith: [primary[0]]) }
        let signed = try CalibrationPairedDifference.summarize([-4, -2, nil, 1])
        #expect(signed.p50 == -2)
        #expect(signed.unpairedFraction == 0.25)
    }
    @Test func unreachedMedianStaysCensored() throws {
        let result = try CalibrationDistribution.summarize([2, 4, nil, nil, nil])
        #expect(result.p10 == 2)
        #expect(result.p50 == nil)
        #expect(result.p90 == nil)
        #expect(result.unreachedFraction == 0.6)
        #expect(result.population == 5)
    }

    @Test func rankedPercentilesIncludeEverySeed() throws {
        let result = try CalibrationDistribution.summarize([4, 1, 3, 2])
        #expect(result.p10 == 1)
        #expect(result.p50 == 2)
        #expect(result.p90 == 4)
        #expect(result.p99 == 4)
        #expect(throws: (any Error).self) { try CalibrationDistribution.summarize([]) }
        #expect(throws: (any Error).self) { try CalibrationDistribution.summarize([Double.nan]) }
    }

    @Test func renderedReportMatchesData() throws {
        let result = try CalibrationDistribution.summarize([1.23456789, nil, nil])
        #expect(result.markdown == "1.235 / > horizon / > horizon / > horizon; 66.7% unreached")
        let encoded = try CalibrationEncoding.json(result)
        #expect(String(decoding: encoded, as: UTF8.self).contains("1.23456789"))
        #expect(String(decoding: encoded, as: UTF8.self).contains("\"p50\":null"))
        let milestone = CalibrationMilestone(skill: "chest", level: 99, day: nil, workouts: nil)
        let censored = try String(decoding: CalibrationEncoding.json(milestone), as: UTF8.self)
        #expect(censored == "{\"day\":null,\"level\":99,\"skill\":\"chest\",\"workouts\":null}")
    }
}
