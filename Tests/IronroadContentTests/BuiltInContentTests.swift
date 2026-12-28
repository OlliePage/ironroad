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

    @Test("an estimate rep limit survives the compiled content export")
    func estimateRepLimitRoundTrips() throws {
        var document = Self.sampleDocument()
        document.tasks = [DiaryTaskRow(id: "road.easy.estimate", diaryID: "road", tier: "easy", position: 1,
                                       text: "Reach an estimated lift of your body mass.",
                                       checkKind: "estimated_max_with_rep_limit", movement: "bench",
                                       repetitions: 10, bodyMassRatio: 1)]
        let source = try BuiltInContentExport.swiftSource(for: document)
        let decoded = try BuiltInContentExport.document(fromSwiftSource: source)
        #expect(decoded == document)
        #expect(ContentChecker.problems(in: decoded).isEmpty)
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

    /// Deliberately not "…from the same 125 tasks": a code test never
    /// depends on the content file's particular rows (the plan's Global
    /// Constraints), so Ollie can add a task in DataGrip without breaking
    /// this. The only thing worth proving here is that the compiled-in
    /// `DiaryCatalogue.builtIn` builds at all, without a precondition
    /// failure, and is not trivially empty — the row counts themselves are
    /// `committedFilesAgree`'s job, and that test does not hard-code them
    /// either.
    @Test("DiaryCatalogue.builtIn builds without a precondition failure")
    func builtInCatalogueBuilds() {
        #expect(!DiaryCatalogue.builtIn.diaries.isEmpty)
        #expect(!DiaryCatalogue.builtIn.tasks.isEmpty)
    }

    /// TestFlight feedback (8 Oct 2026): a first-day lifter could not read
    /// "Reach an estimated one-rep max of 1.5 × body mass". Ollie ruled that
    /// diary tasks name the lift, the load in body weight and the reps, so no
    /// task title or grey sub-line may fall back on the old jargon.
    @Test("No diary task a player reads uses strength-coaching jargon")
    func diaryTasksUsePlainWords() throws {
        let sqliteURL = Self.repositoryRoot.appendingPathComponent(ContentFile.defaultPath, isDirectory: false)
        let tasks = try ContentFile.read(at: sqliteURL).document.tasks
        let jargon = ["estimated", "one-rep max", "body mass", "repetitions"]
        for task in tasks {
            for line in [task.text, task.detail ?? ""] {
                let lowered = line.lowercased()
                for word in jargon {
                    #expect(!lowered.contains(word), "\(task.id) says \"\(word)\": \(line)")
                }
                #expect(!line.hasPrefix("Reach "), "\(task.id) starts with \"Reach\": \(line)")
            }
        }
    }

    /// Two rulings a row could quietly break: an indoor bike's own distance
    /// is no measure (22 December 2026, D4), and height in Hills is gained on
    /// foot only (24 September 2026, 3.2 g).
    @Test("No diary task measured in metres names an indoor ride, and no climb mixes a ride with an outing on foot")
    func ridesCountOnlyWhereTheyShould() throws {
        let sqliteURL = Self.repositoryRoot.appendingPathComponent(ContentFile.defaultPath, isDirectory: false)
        for task in try ContentFile.read(at: sqliteURL).document.tasks where task.metres != nil {
            let kinds = Set(ContentList.split(task.activities).compactMap(DiaryOutingKind.init(rawValue:)))
            #expect(!kinds.contains(.indoorCycling), "\(task.id)")
            if task.checkKind.contains("climb"), kinds.contains(.cycling) {
                #expect(kinds == [.cycling], "\(task.id)")
            }
        }
    }

    /// The ruling of 12 Oct 2026: every lifting exercise has an authored
    /// split. Read through the compiled table the app and server actually
    /// score with, not the sqlite file, so a stale `BuiltInContent.swift`
    /// fails here too.
    @Test("Every lifting exercise in the Hevy library has a row in the compiled attribution table")
    func everyLiftingTemplateHasAttribution() throws {
        let nonLiftingTypes: Set<String> = ["distance_duration", "floors_duration", "steps_duration"]
        let lifting = try Self.hevyLibrary().filter {
            !$0.isCustom && $0.primaryMuscleGroup != "cardio" && !nonLiftingTypes.contains($0.type ?? "")
        }
        #expect(lifting.count > 400, "the fixture should hold the full lifting library")
        let missing = lifting.filter { ExerciseAttributionTable.builtIn.roles(for: $0.id ?? "") == nil }
        #expect(missing.isEmpty, "no attribution row for: \(missing.map { "\($0.id ?? "?") \($0.title)" })")
    }

    @Test("The app's rest facts are the file's rows, in the file's order")
    func restFactsReachTheApp() throws {
        let url = Self.repositoryRoot.appendingPathComponent(ContentFile.defaultPath, isDirectory: false)
        let rows = try ContentFile.read(at: url).document.restFacts
        #expect(!rows.isEmpty)
        #expect(RestFacts.builtIn == rows.map { RestFact(id: $0.id, muscle: $0.muscle.flatMap(Skill.init(rawValue:)), text: $0.text) })
        for muscle in Skill.lifting.map(Optional.some) + [nil] {
            print("rest facts, \(muscle?.rawValue ?? "any"): \(RestFacts.builtIn.filter { $0.muscle == muscle }.count)")
        }
    }

    // MARK: - The Hevy library fixture

    private static func hevyLibrary() throws -> [HevyLibraryTemplate] {
        try HevyLibraryFixture.load(
            from: repositoryRoot.appendingPathComponent("qa/fixtures/exercise-templates.json", isDirectory: false))
    }
}
