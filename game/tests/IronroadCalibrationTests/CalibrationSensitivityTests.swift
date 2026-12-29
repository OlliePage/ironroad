import Foundation
import Testing
@testable import IronroadCalibration

struct CalibrationSensitivityTests {
    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    @Test func recordedHeartRateKeepsModalityAwardsIndependentOfLargerCalories() throws {
        let manifest = try CalibrationManifest.load(from: root.appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json"))
        let candidate = try #require(manifest.candidates().first)
        let baseline = try CalibrationSensitivities.run(manifest: manifest, candidate: candidate, repositoryRoot: root)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(manifest)) as? [String: Any])
        var sensitivities = try #require(object["sensitivities"] as? [String: Any])
        var modalities = try #require(sensitivities["modalities"] as? [[String: Any]])
        for index in modalities.indices { modalities[index]["activeKilocalories"] = 1_000_000 }
        sensitivities["modalities"] = modalities
        object["sensitivities"] = sensitivities
        let largerCalories = try JSONDecoder().decode(CalibrationManifest.self,
            from: JSONSerialization.data(withJSONObject: object))
        let changed = try CalibrationSensitivities.run(manifest: largerCalories, candidate: candidate, repositoryRoot: root)
        for (id, expectedBase) in [("walking", 3_000.0), ("running-intervals", 7_750.0), ("hiking", 15_000.0)] {
            for level in [1, 30] {
                let scenario = "\(id)-level\(level)"
                let before = try #require(baseline.first { $0.panel == "modality" && $0.scenario == scenario })
                let after = try #require(changed.first { $0.panel == "modality" && $0.scenario == scenario })
                #expect(before.values["unattributedBaseXP"] == expectedBase)
                #expect(after.values["unattributedBaseXP"] == expectedBase)
                #expect(before.values["earnedXP"] == after.values["earnedXP"])
                #expect(before.values["movePoints"] == after.values["movePoints"])
            }
        }
    }

    @Test func idleTimeDoesNotCreateEffortAndRecordCategoriesDoNotStack() throws {
        let manifest = try CalibrationManifest.load(from: root.appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json"))
        let candidate = try #require(manifest.candidates().first)
        let panels = try CalibrationSensitivities.run(manifest: manifest, candidate: candidate, repositoryRoot: root)
        let short = try #require(panels.first { $0.scenario == "15-sets-30-minutes-gear1.0" })
        let idle = try #require(panels.first { $0.scenario == "15-sets-60-minutes-gear1.0" })
        #expect(short.values["earnedXP"] == idle.values["earnedXP"])
        let once = try #require(panels.first { $0.scenario == "pb0.1-gear1.0-categories1" })
        let four = try #require(panels.first { $0.scenario == "pb0.1-gear1.0-categories4" })
        #expect(once.values["earnedXP"] == four.values["earnedXP"])
        #expect(try #require(once.values["bonusXP"]) > 0)
        #expect(try #require(once.values["chanceWithBonus"]) > #require(once.values["chanceWithoutBonus"]))
        #expect(panels.contains { $0.panel == "modality" && $0.scenario == "walking-level1" })
    }

    @Test func registeredBarbellPersonalRecordChanceIgnoresGearPAndBonus() throws {
        // Use a lighter reference to keep the actual control below its chance
        // cap, where an incorrect P/gear/bonus input changes the probability.
        let loaded = try CalibrationManifest.load(from: root.appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json"))
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(loaded)) as? [String: Any])
        var reference = try #require(object["qualityReference"] as? [String: Any])
        reference["weight"] = 8
        object["qualityReference"] = reference
        let manifest = try JSONDecoder().decode(CalibrationManifest.self, from: JSONSerialization.data(withJSONObject: object))
        let control = try #require(manifest.candidates().first { $0.id == "registered-v2-barbell" })
        let panels = try CalibrationSensitivities.run(manifest: manifest, candidate: control, repositoryRoot: root)
            .filter { $0.panel == "synthetic-personal-record" }
        let baseline = try #require(panels.first { $0.scenario == "pb0.0-gear1.0-categories1" })
        let originalChance = try #require(baseline.values["chanceWithoutBonus"])
        let originalQuality = try #require(baseline.values["qualityWithoutBonus"])
        #expect(originalChance > 0 && originalChance < 0.25)
        for panel in panels {
            #expect(panel.values["chanceWithoutBonus"] == originalChance)
            #expect(panel.values["chanceWithBonus"] == originalChance)
            #expect(panel.values["expectedWinsWithoutBonus"] == panel.values["expectedWinsWithBonus"])
            #expect(panel.values["qualityWithoutBonus"] == originalQuality)
            #expect(panel.values["qualityWithBonus"] == originalQuality)
        }
        let gearedRecord = try #require(panels.first { $0.scenario == "pb0.1-gear8.0-categories1" })
        #expect(try #require(gearedRecord.values["earnedXP"]) > #require(baseline.values["earnedXP"]))
        #expect(try #require(gearedRecord.values["bonusXP"]) > 0)
    }
}
