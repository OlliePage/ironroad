import Foundation
import Testing
@testable import IronroadCalibration

@Suite("Portable calibration visual report")
struct CalibrationVisualReportTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test func embeddedDataPreservesPopulationCurvesAndUnreachedOutcomes() throws {
        let manifest = try smallManifest()
        let candidate = try #require(manifest.candidates().first)
        let career = try CalibrationRunner(manifest: manifest, repositoryRoot: root)
            .runCareer(candidate: candidate, schedule: manifest.schedules[0], seed: 0)
        var group = try CalibrationGroup.summarize([career])
        group.curves = .init(days: [0, 3], metrics: [
            "chest.xp": .init(p10: [0, 10], p50: [0, 20], p90: [0, 30])
        ])
        let html = try CalibrationVisualReport.render(report(manifest: manifest, candidates: [candidate], groups: [group]))
        let data = try payload(html)
        #expect(data["manifestSHA256"] as? String == "test-manifest")
        #expect(data["sourceFilesSHA256"] as? [String: String] == ["source.swift": "source-hash"])
        #expect(data["fixtureSHA256"] as? [String: String] == ["input.json": "fixture-hash"])
        let groups = try #require(data["groups"] as? [[String: Any]])
        let first = try #require(groups.first)
        #expect(first["population"] as? Int == 1)
        #expect((first["completion99"] as? [String: Double])?["chest"] == 0)
        let upgrade = try #require(first["firstUpgrade"] as? [String: Any])
        #expect(upgrade["p50"] is NSNull)
        #expect(upgrade["unreachedFraction"] as? Double == 1)
        let curves = try #require(first["curves"] as? [String: Any])
        #expect(curves["days"] as? [Double] == [0, 3])
        let metrics = try #require(curves["metrics"] as? [String: [String: [Double]]])
        #expect(metrics["chest.xp"]?["p10"] == [0, 10])
        #expect(metrics["chest.xp"]?["p50"] == [0, 20])
        #expect(metrics["chest.xp"]?["p90"] == [0, 30])
    }

    @Test func manifestTextCannotBreakOutOfTheEmbeddedJSON() throws {
        let manifest = try smallManifest()
        let dangerous = "</script><script>alert('fixture')</script>&\u{2028}"
        let fixture = report(manifest: manifest, candidates: [], groups: [], source: dangerous)
        let html = try CalibrationVisualReport.render(fixture)
        #expect(!html.contains(dangerous))
        #expect(try payload(html)["sourceRevision"] as? String == dangerous)
        #expect(try CalibrationVisualReport.render(fixture) == html)
    }

    private func payload(_ html: String) throws -> [String: Any] {
        let start = try #require(html.range(of: "<script type=\"application/json\" id=\"calibration-data\">"))
        let end = try #require(html.range(of: "</script>", range: start.upperBound..<html.endIndex))
        let bytes = Data(html[start.upperBound..<end.lowerBound].utf8)
        return try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    }

    private func smallManifest() throws -> CalibrationManifest {
        var object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf:
            root.appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json"))) as? [String: Any])
        object["seeds"] = ["lowerBound": 0, "upperBound": 1]
        object["horizonDays"] = 3
        object["checkpointDays"] = [1, 3]
        var sensitivity = try #require(object["sensitivities"] as? [String: Any])
        sensitivity["absenceStartDay"] = 1
        sensitivity["absenceEndDay"] = 2
        object["sensitivities"] = sensitivity
        return try JSONDecoder().decode(CalibrationManifest.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func report(manifest: CalibrationManifest, candidates: [CalibrationCandidate],
                        groups: [CalibrationGroup], source: String = "test-source") -> CalibrationReport {
        .init(schemaVersion: 1, sourceRevision: source, sourceFilesSHA256: ["source.swift": "source-hash"], manifestSHA256: "test-manifest",
              fixtureSHA256: ["input.json": "fixture-hash"], manifest: manifest, candidates: candidates, groups: groups,
              sensitivities: [], adaptation: [], notes: [])
    }
}
