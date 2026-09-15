import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

struct CalibrationResolvedRulesTests {
    @Test func candidateEncodingIncludesResolvedRulesAndRetainsDecoding() throws {
        let candidate = CalibrationCandidate(id: "resolved", base: 17, residualCoefficient: 3,
            density: 0, items: [], control: nil)
        let data = try CalibrationEncoding.json(candidate)
        let payload = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let rules = try #require(payload["resolvedRules"] as? [String: Any])
        let lifting = try #require(rules["lifting"] as? [String: Any])
        let cardio = try #require(rules["cardio"] as? [String: Any])
        let decay = try #require(rules["decay"] as? [String: Any])
        #expect(lifting["workingSetScale"] as? Double == 17)
        #expect(rules["levelMultiplierCoefficient"] as? Double == 3)
        #expect(rules["strengthExponent"] as? Double == 0.5)
        #expect(cardio["mepScale"] as? Double == 50)
        #expect(cardio["zoneThreeLowerBoundPercent"] as? Double == 70)
        #expect(candidate.version.cardio.intensityBasis == .percentOfMaximum)
        #expect(candidate.version.cardio.bandLowerBoundsPercent == [50, 60, 70, 80, 90])
        #expect(candidate.version.cardio.pointsPerMinuteByBand == [1, 2, 3, 4, 4])
        #expect(Set(decay.keys) == ["lifting", "cardio", "flexibility", "prayer"])
        #expect(try JSONDecoder().decode(CalibrationCandidate.self, from: data) == candidate)
        #expect(ScoringVersion.v2.lifting.workingSetScale == 250)
        let scope = try #require(rules["skillsTakingLevelMultiplier"] as? [String])
        #expect(scope == scope.sorted())
        #expect(scope.contains("prayer") && !scope.contains("endurance"))
        var altered = payload
        altered["resolvedRules"] = ["strengthExponent": 99]
        let decoded = try JSONDecoder().decode(CalibrationCandidate.self,
            from: JSONSerialization.data(withJSONObject: altered))
        #expect(decoded.version.strengthExponent == 0.5)
    }

    @Test func resolvedRulesReadSuppliedCoreConstants() throws {
        var lifting = LiftingXP.Constants.default
        lifting.warmupIntensity = 0.33
        lifting.maximumWarmupSetsPerExercise = 7
        lifting.failureMultiplier = 1.7
        lifting.rollingBestGraceDays = 13
        var cardio = CardioXP.Constants.default
        cardio.mepScale = 77
        cardio.prayerDailyMinuteCap = 19
        cardio.bandLowerBoundsPercent[2] = 73
        let version = ScoringVersion(id: 42, lifting: lifting, levelMultiplierCoefficient: 4,
            strengthExponent: 0.75, skillsTakingLevelMultiplier: [.shoulders],
            muscleMemory: .init(multiplier: 3),
            decay: .init(lifting: .init(graceDays: 4, halfLifeDays: 9, floorLevelsBelowPeak: 8)), cardio: cardio)
        let rules = CalibrationResolvedRules(version: version)
        #expect(rules.scoringVersionID == 42)
        #expect(rules.strengthExponent == 0.75)
        #expect(rules.levelMultiplierCoefficient == 4)
        #expect(rules.levelMultipliersByLevel["99"] == 5)
        #expect(rules.skillsTakingLevelMultiplier == ["shoulders"])
        #expect(rules.lifting.warmupIntensity == 0.33)
        #expect(rules.lifting.maximumWarmupSetsPerExercise == 7)
        #expect(rules.lifting.failureMultiplier == 1.7)
        #expect(rules.lifting.rollingBestGraceDays == 13)
        #expect(rules.cardio.mepScale == 77)
        #expect(rules.cardio.prayerDailyMinuteCap == 19)
        #expect(rules.cardio.zoneThreeLowerBoundPercent == 73)
        #expect(rules.muscleMemoryMultiplier == 3)
        #expect(rules.decay.lifting.graceDays == 4)
        #expect(rules.decay.lifting.halfLifeDays == 9)
        #expect(rules.decay.lifting.floorLevelsBelowPeak == 8)
    }
}
