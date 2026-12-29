import Foundation
import IronroadCore

/// Loads `tools/qa/fixtures/exercise-templates.json`, the captured Hevy exercise
/// library that `ironroad-content check`'s local-only library check
/// (`ContentChecker.libraryProblems`) runs against. One loader, so the
/// fixture's JSON shape is decoded in exactly one place rather than once per
/// caller.
public enum HevyLibraryFixture {
    /// Relative to the repository root, which every `ironroad-content`
    /// command already assumes it runs from (`ContentFile.defaultPath` is
    /// the same kind of path).
    public static let defaultPath = "tools/qa/fixtures/exercise-templates.json"

    public static func load(from url: URL) throws -> [HevyLibraryTemplate] {
        let templates = try JSONDecoder().decode([Template].self, from: Data(contentsOf: url))
        return templates.map {
            HevyLibraryTemplate(
                title: $0.title, type: $0.type, primaryMuscleGroup: $0.primaryMuscleGroup, isCustom: $0.isCustom, id: $0.id)
        }
    }

    private struct Template: Decodable {
        let id: String?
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
}
