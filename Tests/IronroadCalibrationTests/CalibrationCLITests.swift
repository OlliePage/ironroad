import Foundation
import Testing
@testable import IronroadCalibration

private final class CalibrationTestBundleToken {}

@Suite("Offline calibration command", .serialized)
struct CalibrationCLITests {
    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    @Test func cliReportIsReproducible() throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("ironroad-calibration-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let original = try Data(contentsOf: root.appendingPathComponent("qa/calibration/equipment-xp-v1.json"))
        var object = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
        object["seeds"] = ["lowerBound": 0, "upperBound": 2]
        object["bases"] = [10]
        object["residualCoefficients"] = [0]
        object["requirementLadders"] = [[5, 20, 40]]
        object["dropDensities"] = [1]
        object["horizonDays"] = 410
        object["checkpointDays"] = [7, 28, 84, 410]
        object["schedules"] = [["id": "generalist", "intervalDays": 5, "fixtures": []]]
        let manifest = temporary.appendingPathComponent("manifest.json")
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]).write(to: manifest)
        let first = temporary.appendingPathComponent("first")
        let second = temporary.appendingPathComponent("second")
        let firstRun = try invoke(manifest: manifest, output: first)
        #expect(firstRun.status == 0, Comment(rawValue: firstRun.error))
        let secondRun = try invoke(manifest: manifest, output: second)
        #expect(secondRun.status == 0, Comment(rawValue: secondRun.error))
        for filename in ["results.json", "careers.csv", "report.md"] {
            #expect(try Data(contentsOf: first.appendingPathComponent(filename)) == Data(contentsOf: second.appendingPathComponent(filename)))
        }
        let before = try Data(contentsOf: first.appendingPathComponent("results.json"))
        let retry = try invoke(manifest: manifest, output: first)
        #expect(retry.status != 0)
        #expect(try Data(contentsOf: first.appendingPathComponent("results.json")) == before)
        object["dropDensities"] = [100]
        try JSONSerialization.data(withJSONObject: object).write(to: manifest)
        let invalidOutput = temporary.appendingPathComponent("invalid")
        #expect(try invoke(manifest: manifest, output: invalidOutput).status != 0)
        #expect(!FileManager.default.fileExists(atPath: invalidOutput.path))
    }

    private func invoke(manifest: URL, output: URL) throws -> (status: Int32, error: String) {
        var executable: URL?
        let starts = [Bundle(for: CalibrationTestBundleToken.self).bundleURL,
                      URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()]
        for start in starts {
            var location = start
            for _ in 0..<6 {
                let candidate = location.appendingPathComponent("ironroad-calibrate")
                if FileManager.default.isExecutableFile(atPath: candidate.path) { executable = candidate; break }
                location.deleteLastPathComponent()
            }
            if executable != nil { break }
        }
        let process = Process()
        process.executableURL = try #require(executable, "The real CLI must be built beside the test products")
        process.arguments = ["--manifest", manifest.path, "--output", output.path]
        process.currentDirectoryURL = root
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        let errorData = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: errorData, as: UTF8.self))
    }
}
