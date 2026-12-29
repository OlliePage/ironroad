import Foundation
import Testing
@testable import IronroadCalibration

@Suite("Calibration experiment validation")
struct CalibrationManifestTests {
    private var manifestURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json")
    }

    @Test func screeningHas48ExplicitCandidatesAndStableControls() throws {
        let manifest = try CalibrationManifest.load(from: manifestURL)
        let candidates = try manifest.candidates()
        #expect(candidates.filter { $0.control == nil }.count == 48)
        #expect(candidates.filter { $0.control != nil }.map(\.id) == ["registered-v2", "registered-v2-barbell"])
        #expect(Set(candidates.map(\.id)).count == 50)
        #expect(manifest.seeds.lowerBound == 0)
        #expect(manifest.seeds.upperBound == 256)
        #expect(candidates.first?.items.count == 9)
    }

    @Test func invalidInputsFailClearly() throws {
        let data = try Data(contentsOf: manifestURL)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["dropDensities"] = [100.0]
        let invalid = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(CalibrationManifest.self, from: invalid).validate()
        }
        #expect(throws: (any Error).self) {
            try CalibrationManifest.load(from: manifestURL.appendingPathExtension("missing"))
        }
    }

    @Test("Split groups and experiment dates are bounded before Core conversions")
    func rejectsOverflowingSplitAndEpochDayInputs() throws {
        let data = try Data(contentsOf: manifestURL)
        let original = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])

        var splitOverflow = original
        var sensitivities = try #require(splitOverflow["sensitivities"] as? [String: Any])
        sensitivities["splitGroups"] = [[Int.max, 1]]
        splitOverflow["sensitivities"] = sensitivities
        let splitOverflowData = try JSONSerialization.data(withJSONObject: splitOverflow)
        #expect(throws: CalibrationError.self) {
            try JSONDecoder().decode(CalibrationManifest.self, from: splitOverflowData).validate()
        }

        var epochOverflow = original
        epochOverflow["startUnixSeconds"] = Double(Int.max) * 86_400
        let epochOverflowData = try JSONSerialization.data(withJSONObject: epochOverflow)
        #expect(throws: CalibrationError.self) {
            try JSONDecoder().decode(CalibrationManifest.self, from: epochOverflowData).validate()
        }
    }
}
