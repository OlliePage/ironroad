import Foundation
import Testing
import IronroadCore

@testable import IronroadContent

/// Reads the two committed generated files only — `content/ironroad-content.sqlite`
/// read-only (via `ContentFile.read`) and `BuiltInContent.swift` as text —
/// and never writes either; `ironroad-content check` is what keeps them in
/// sync, not a test.
@Suite("Built-in content export")
struct BuiltInContentTests {
    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadContentTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root

    private static func sampleDocument() -> ContentDocument {
        ContentDocument(
            diaries: [DiaryRow(id: "road", position: 1, name: "Road", motto: "Keep moving forward.", icon: "road")],
            movements: [MovementRow(id: "bench", types: "weight_reps", allOf: "bench")],
            tasks: [DiaryTaskRow(id: "road.easy.run-5km", diaryID: "road", tier: "easy", position: 1,
                                  text: "Run 5 km in one outing.", checkKind: "activity_distance",
                                  activities: "running", metres: 5_000)],
            rewards: [DiaryRewardRow(diaryID: "road", tier: "easy", itemID: "lamp_lesser", quantity: 1)])
    }

    @Test("swiftSource(for:) then document(fromSwiftSource:) round-trips")
    func roundTrips() throws {
        let document = Self.sampleDocument()
        let source = try BuiltInContentExport.swiftSource(for: document)
        #expect(try BuiltInContentExport.document(fromSwiftSource: source) == document)
    }

    @Test("The generated source opens and closes its raw string literal correctly")
    func generatedSourceShape() throws {
        let source = try BuiltInContentExport.swiftSource(for: Self.sampleDocument())
        #expect(source.contains("enum BuiltInContent {"))
        #expect(source.contains("static let json = ##\"\"\""))
        #expect(source.contains("\"\"\"##"))
        #expect(source.hasSuffix("}\n"))
    }

    @Test("The committed content file and BuiltInContent.swift agree, and the built-in document has no problems")
    func committedFilesAgree() throws {
        let sqliteURL = Self.repositoryRoot.appendingPathComponent(ContentFile.defaultPath, isDirectory: false)
        let swiftURL = Self.repositoryRoot.appendingPathComponent(BuiltInContentExport.path, isDirectory: false)

        let fromSQLite = try ContentFile.read(at: sqliteURL)
        #expect(fromSQLite.problems.isEmpty, "\(fromSQLite.problems)")

        let swiftSource = try String(contentsOf: swiftURL, encoding: .utf8)
        let fromSwift = try BuiltInContentExport.document(fromSwiftSource: swiftSource)

        #expect(fromSQLite.document == fromSwift,
                "content/ironroad-content.sqlite and BuiltInContent.swift differ: run the content check")

        let problems = ContentChecker.problems(in: fromSwift)
        #expect(problems.isEmpty, "\(problems)")

        let libraryProblems = ContentChecker.libraryProblems(in: fromSwift, library: try Self.hevyLibrary())
        #expect(libraryProblems.isEmpty, "\(libraryProblems)")
    }

    @Test("DiaryCatalogue.builtIn builds without a precondition failure, from the same 125 tasks")
    func builtInCatalogueBuilds() {
        #expect(DiaryCatalogue.builtIn.tasks.count == 125)
        #expect(DiaryCatalogue.builtIn.diaries.count == 7)
    }

    // MARK: - The Hevy library fixture

    private struct FixtureTemplate: Decodable {
        let title: String
        let type: String?
        let primaryMuscleGroup: String?
        let isCustom: Bool

        enum CodingKeys: String, CodingKey {
            case title, type
            case primaryMuscleGroup = "primary_muscle_group"
            case isCustom = "is_custom"
        }
    }

    private static func hevyLibrary() throws -> [HevyLibraryTemplate] {
        let url = repositoryRoot.appendingPathComponent("qa/fixtures/exercise-templates.json", isDirectory: false)
        let templates = try JSONDecoder().decode([FixtureTemplate].self, from: Data(contentsOf: url))
        return templates.map {
            HevyLibraryTemplate(
                title: $0.title, type: $0.type, primaryMuscleGroup: $0.primaryMuscleGroup, isCustom: $0.isCustom)
        }
    }
}
