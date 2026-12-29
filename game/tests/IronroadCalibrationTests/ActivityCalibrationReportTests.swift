import Foundation
import Testing
@testable import IronroadCalibration

@Suite("Activity calibration report")
struct ActivityCalibrationReportTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test func renderMatchesTheCommittedReport() throws {
        let rendered = try ActivityCalibrationReport.render()
        let committedURL = root.appendingPathComponent("tools/qa/calibration/activity-scoring/report.md")
        let committed = try String(contentsOf: committedURL, encoding: .utf8)
        #expect(rendered == committed, Comment(rawValue: """
            tools/qa/calibration/activity-scoring/report.md is stale against \
            ActivityCalibrationReport.render(). Regenerate it with (from the \
            repository root, after deleting the old file):
            swift run --package-path game --cache-path "/Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/swiftpm" \
            ironroad-activity-calibrate --output tools/qa/calibration/activity-scoring/report.md
            """))
    }

    @Test func renderIsDeterministicAcrossCalls() throws {
        let first = try ActivityCalibrationReport.render()
        let second = try ActivityCalibrationReport.render()
        #expect(first == second)
    }

    @Test func everyInvariantReadsPass() throws {
        let rendered = try ActivityCalibrationReport.render()
        let invariantsHeading = try #require(rendered.range(of: "## Invariants"))
        let parityHeading = try #require(rendered.range(of: "## Parity with lifting"))
        let invariantSection = rendered[invariantsHeading.upperBound..<parityHeading.lowerBound]
        #expect(!invariantSection.contains("FAIL"))
        #expect(invariantSection.contains("PASS"))
    }
}
