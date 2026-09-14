import Foundation
import Testing
@testable import IronroadCalibration

struct CalibrationSensitivityTests {
    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    @Test func idleTimeDoesNotCreateEffortAndRecordCategoriesDoNotStack() throws {
        let manifest = try CalibrationManifest.load(from: root.appendingPathComponent("qa/calibration/equipment-xp-v1.json"))
        let candidate = try #require(manifest.candidates().first)
        let panels = try CalibrationSensitivities.run(manifest: manifest, candidate: candidate, repositoryRoot: root)
        let short = try #require(panels.first { $0.scenario == "15-sets-30-minutes-gear1.0" })
        let idle = try #require(panels.first { $0.scenario == "15-sets-60-minutes-gear1.0" })
        #expect(short.values["earnedXP"] == idle.values["earnedXP"])
        let once = try #require(panels.first { $0.scenario == "pb0.1-gear1.0-categories1" })
        let four = try #require(panels.first { $0.scenario == "pb0.1-gear1.0-categories4" })
        #expect(once.values["earnedXP"] == four.values["earnedXP"])
        #expect(try #require(once.values["bonusXP"]) > 0)
        #expect(panels.contains { $0.panel == "modality" && $0.scenario == "walking-level1" })
    }
}
