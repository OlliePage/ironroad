import Foundation
import Testing
@testable import IronroadCalibration

private final class CalibrationTestBundleToken {}

@Suite("Offline calibration command", .serialized)
struct CalibrationCLITests {
    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    @Test func cliReportIsReproducible() throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("ironroad-calibration-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let original = try Data(contentsOf: root.appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json"))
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
        for filename in ["results.json", "careers.csv", "report.md", "report.html"] {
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

    @Test(arguments: ["manifest.json", "tools/qa/fixtures/full-body-a.json",
                      "game/sources/IronroadCore/ScoringVersion.swift", "game/Package.resolved",
                      "game/sources/IronroadCalibration/Resources/calibration-report.html"])
    func changedInputsRefusePublication(changedPath: String) throws {
        let fm = FileManager.default
        let temporary = root.appendingPathComponent(".Codex/state/ironroad-provenance-test-\(UUID().uuidString)")
        try fm.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer {
            do {
                try fm.removeItem(at: temporary)
                print("Provenance fixture removed: \(temporary.path)")
            } catch { Issue.record("Cannot remove provenance fixture \(temporary.path): \(error)") }
        }
        // Only inputs needed by the real fixture loader and one representative
        // file per fingerprinted source directory; never copy a checkout/state root.
        let paths = ["game/Package.swift", "game/Package.resolved",
                     "game/sources/IronroadCore/ScoringVersion.swift", "game/sources/HevyKit/WorkoutAdapter.swift",
                     "game/sources/IronroadCalibration/CalibrationExecution.swift", "game/sources/ironroad-calibrate/Entrypoint.swift",
                     "game/sources/IronroadCalibration/Resources/calibration-report.html",
                     "tools/qa/fixtures/full-body-a.json", "tools/qa/fixtures/full-body-b.json", "tools/qa/fixtures/exercise-templates.json",
                     "tools/qa/calibration/fixtures/2026-09-04-verified-workout.json",
                     "tools/qa/calibration/fixtures/2026-09-09-deleted-test-workout.json"]
        let files = try paths.map { ($0, try Data(contentsOf: root.appendingPathComponent($0))) }
        let bytes = files.reduce(0) { $0 + $1.1.count }
        try #require(bytes <= 1_000_000, "Provenance fixture must stay below its 1 MB copy budget")
        for (path, data) in files {
            let destination = temporary.appendingPathComponent(path)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: destination)
        }
        let receipt: [String: Any] = ["owner": "CalibrationCLITests.changedInputsRefusePublication",
            "sources": paths.map { root.appendingPathComponent($0).path }, "destination": temporary.path,
            "createdAt": Date().timeIntervalSince1970, "copiedBytes": bytes,
            "purpose": "Regression for changed calibration input: \(changedPath)",
            "state": "active test fixture", "reviewDeadline": "test return; defer removes fixture",
            "preservationEvidence": "Original repository files remain untouched"]
        try JSONSerialization.data(withJSONObject: receipt, options: [.sortedKeys])
            .write(to: temporary.appendingPathComponent("fixture-receipt.json"))
        print("Provenance fixture: \(temporary.path), copiedBytes=\(bytes), mutation=\(changedPath)")
        let original = try Data(contentsOf: root.appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json"))
        var object = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
        object["seeds"] = ["lowerBound": 0, "upperBound": 1]
        object["bases"] = [10]
        object["residualCoefficients"] = [0]
        object["requirementLadders"] = [[5, 20, 40]]
        object["dropDensities"] = [1]
        object["horizonDays"] = 3
        object["checkpointDays"] = [1, 3]
        object["schedules"] = [["id": "generalist", "intervalDays": 5, "fixtures": []]]
        var sensitivities = try #require(object["sensitivities"] as? [String: Any])
        sensitivities["absenceStartDay"] = 1
        sensitivities["absenceEndDay"] = 2
        object["sensitivities"] = sensitivities
        let manifest = temporary.appendingPathComponent("manifest.json")
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]).write(to: manifest)
        let output = temporary.appendingPathComponent("result")
        var changed = false
        var mutationError: (any Error)?
        var runError: (any Error)?
        do {
            try CalibrationExecution.run(manifestURL: manifest, outputURL: output,
                repositoryRoot: temporary, sourceRevision: "isolated-test-inputs") { _ in
                guard !changed else { return }
                changed = true
                do {
                    let target = temporary.appendingPathComponent(changedPath)
                    var contents = try Data(contentsOf: target)
                    // Whitespace preserves valid JSON/Swift while changing the
                    // provenance bytes, so scoring itself cannot mask the defect.
                    contents.append(Data("\n \n".utf8))
                    try contents.write(to: target)
                } catch { mutationError = error }
            }
        } catch { runError = error }
        #expect(changed)
        #expect(mutationError == nil)
        #expect(runError.map { String(describing: $0).contains("changed during calibration") } == true,
                Comment(rawValue: runError.map { String(describing: $0) } ?? "Run succeeded despite changed inputs"))
        #expect(!fm.fileExists(atPath: output.path))
        #expect(try fm.contentsOfDirectory(atPath: temporary.path).allSatisfy { !$0.hasPrefix(".result-staging-") })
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
