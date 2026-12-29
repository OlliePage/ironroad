import Foundation
import Testing
import HevyKit

@testable import IronroadQA

// The Linux CI job runs this suite in the Dockerfile's `test` stage, which
// copies `tools/qa/fixtures` in beside `Sources` and `Tests`. A checkout without
// it, such as the `build` stage beneath, would fail for want of a directory
// and prove nothing about fixture fidelity, so the suite is gated on the
// directory's existence and skips there instead.
@Suite("Committed fixtures")
struct CommittedFixturesTests {
    static let fixturesDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadQATests
        .deletingLastPathComponent()   // tests
        .deletingLastPathComponent()   // game
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("tools/qa", isDirectory: true)
        .appendingPathComponent("fixtures", isDirectory: true)

    static var fixturesDirectoryExists: Bool {
        FileManager.default.fileExists(atPath: fixturesDirectory.path)
    }

    @Test(
        "Every committed fixture decodes as its expected type",
        .enabled(if: CommittedFixturesTests.fixturesDirectoryExists,
                 "tools/qa/fixtures is not present in this checkout (the Dockerfile's build stage does not copy it)")
    )
    func everyFixtureDecodes() throws {
        let readmeURL = Self.fixturesDirectory.appendingPathComponent("README.md")
        #expect(FileManager.default.fileExists(atPath: readmeURL.path))

        let contents = try FileManager.default.contentsOfDirectory(
            at: Self.fixturesDirectory,
            includingPropertiesForKeys: nil
        )
        let jsonFiles = contents
            .filter { $0.pathExtension == FixtureCodec.fileExtension }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        // Zero fixtures is expected and passes: the first real fixture only
        // arrives once the owner runs `capture` for real, in a later task.
        var checked = 0
        for fileURL in jsonFiles {
            let data = try Data(contentsOf: fileURL)

            if fileURL.lastPathComponent == FixtureCodec.exerciseTemplatesFileName {
                // Let a decode failure throw and fail the test outright — a
                // fixture the scorer would refuse must fail here, not at
                // three in the morning.
                let templates = try FixtureCodec.decodeExerciseTemplates(data)
                if templates.isEmpty {
                    let message: String = "\(fileURL.lastPathComponent) decoded to zero exercise "
                        + "templates (checked \(checked + 1) of \(jsonFiles.count) fixtures)"
                    Issue.record(Comment(rawValue: message))
                }
            } else {
                let workout = try FixtureCodec.decodeWorkout(data)
                if workout.id == nil || workout.exercises == nil
                    || workout.startDate == nil || workout.endDate == nil {
                    let message: String = "\(fileURL.lastPathComponent) is missing id, exercises, "
                        + "startDate or endDate that the scorer requires "
                        + "(checked \(checked + 1) of \(jsonFiles.count) fixtures)"
                    Issue.record(Comment(rawValue: message))
                }
            }

            checked += 1
        }
    }
}
