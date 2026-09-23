import Foundation

/// The owner's captured Hevy exercise-template library,
/// `qa/fixtures/exercise-templates.json`, as the core suites read it.
/// Test-only: production code must never read this fixture.
///
/// The Linux CI image copies only Sources and Tests (Dockerfile), so a test
/// that reads the library gates on `exists` and is skipped there, as
/// `CommittedFixturesTests` is, rather than failing for want of a file.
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
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("qa", isDirectory: true)
        .appendingPathComponent("fixtures", isDirectory: true)
        .appendingPathComponent("exercise-templates.json", isDirectory: false)

    static var exists: Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    static func rows() throws -> [Row] {
        try JSONDecoder().decode([Row].self, from: Data(contentsOf: url))
    }
}
