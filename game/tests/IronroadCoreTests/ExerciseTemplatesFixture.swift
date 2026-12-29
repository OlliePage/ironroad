import Foundation

/// The owner's captured Hevy exercise-template library,
/// `tools/qa/fixtures/exercise-templates.json`, as the core suites read it.
/// Test-only: production code must never read this fixture.
///
/// A checkout without `tools/qa/fixtures`, such as the Dockerfile's build stage,
/// skips the tests that read the library rather than failing for want of a
/// file. The gate is on the directory, as `CommittedFixturesTests`' is, not on
/// this file, so a missing or renamed fixture still fails wherever
/// `tools/qa/fixtures` exists. The Linux CI job tests in the Dockerfile's `test`
/// stage, which copies `tools/qa/fixtures` in, so these tests run there.
enum ExerciseTemplatesFixture {
    /// A minimal decode of one row: the same five fields production reads
    /// back from the `exercise_template` cache.
    struct Row: Decodable {
        let id: String
        let title: String
        let type: String?
        let primaryMuscleGroup: String?
        let isCustom: Bool

        enum CodingKeys: String, CodingKey {
            case id, title, type
            case primaryMuscleGroup = "primary_muscle_group"
            case isCustom = "is_custom"
        }
    }

    static let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadCoreTests
        .deletingLastPathComponent()   // tests
        .deletingLastPathComponent()   // game
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("tools/qa", isDirectory: true)
        .appendingPathComponent("fixtures", isDirectory: true)
        .appendingPathComponent("exercise-templates.json", isDirectory: false)

    static var fixturesDirectoryExists: Bool {
        FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path)
    }

    static func rows() throws -> [Row] {
        try JSONDecoder().decode([Row].self, from: Data(contentsOf: url))
    }
}
