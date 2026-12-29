import Foundation
import IronroadContent
import IronroadCore

enum CLIExitCode {
    static let problems: Int32 = 1
    static let usage: Int32 = 64
}

func fail(_ message: String, code: Int32 = CLIExitCode.usage) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

/// `--file <path>` in any position; every other argument is ignored, since
/// each command only ever looks for the flags it understands.
func fileOption(_ arguments: [String]) -> String {
    guard let index = arguments.firstIndex(of: "--file") else { return ContentFile.defaultPath }
    guard index + 1 < arguments.count else { fail("--file needs a path") }
    return arguments[index + 1]
}

/// Every `--never-shipped <item id>`, which may be given more than once.
func neverShippedOption(_ arguments: [String]) -> Set<String> {
    Set(arguments.indices.filter { arguments[$0] == "--never-shipped" }.map { index in
        guard index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") else { fail("--never-shipped needs an item id") }
        return arguments[index + 1]
    })
}

/// Upgrades and reads `file`. A column that a current file turned out to lack
/// is one more problem: it is back, but blank, so nothing is written or
/// published until whoever runs this has seen that.
func readContent(_ file: String) throws -> ContentReadResult {
    let url = URL(fileURLWithPath: file)
    let added = try ContentFile.upgrade(at: url).map { column in
        ContentProblem(table: "item", row: "", message: "the table had no \(column) column; it is back, but blank. "
            + "If it held anything, get \(file) back from git. If not, run this again")
    }
    let result = try ContentFile.read(at: url)
    return ContentReadResult(document: result.document, problems: added + result.problems)
}

/// The checker's business-rule problems plus the local-only picture and
/// Hevy-library checks (each skipped, with one problem of its own, if what
/// it reads cannot be read at all — never cascaded into "every movement
/// matches nothing"), and separately its warnings. Loads the fixture at most
/// once: `library` is returned too, so `check --movements` reuses it instead
/// of loading it again. Read-time parse problems from `ContentFile.read` are
/// each caller's own concern, folded in before this runs.
struct Evaluation {
    let problems: [ContentProblem]
    let warnings: [ContentProblem]
    let library: [HevyLibraryTemplate]
}

func evaluate(_ document: ContentDocument) -> Evaluation {
    var problems = ContentChecker.problems(in: document)
    do {
        problems += try CatalogueArt.problems(items: document.items.map { ($0.id, $0.assetName) }, in: URL(fileURLWithPath: "."))
    } catch {
        problems.append(ContentProblem(table: "document", row: "", message: "could not read the item pictures: \(error)"))
    }
    let library: [HevyLibraryTemplate]
    do {
        library = try HevyLibraryFixture.load(from: URL(fileURLWithPath: HevyLibraryFixture.defaultPath))
        problems += ContentChecker.libraryProblems(in: document, library: library)
    } catch {
        library = []
        problems.append(ContentProblem(table: "document", row: "", message: "could not read \(HevyLibraryFixture.defaultPath)"))
    }
    return Evaluation(problems: problems, warnings: ContentChecker.warnings(in: document), library: library)
}

func summary(for document: ContentDocument, file: String) -> String {
    "Checked \(file): \(document.diaries.count) diaries, \(document.tasks.count) tasks, "
        + "\(document.movements.count) movements, \(document.rewards.count) rewards, "
        + "\(document.attribution.count) exercise attributions, \(document.citations.count) citations, "
        + "\(document.items.count) items, \(document.itemMoves.count) item moves, "
        + "\(document.gearDrops.count) gear drops."
}

/// The document the committed `BuiltInContent.swift` decodes to: the baseline
/// `ContentChanges` compares against, and what tells `check` whether that file
/// needs rewriting at all. Nil when it is missing or cannot be read, as when a
/// merge has left markers in it. Never read that as an empty document: nothing
/// could then have been lost from it.
func previousBuiltInDocument() -> ContentDocument? {
    guard let source = try? String(contentsOfFile: BuiltInContentExport.path, encoding: .utf8) else { return nil }
    return try? BuiltInContentExport.document(fromSwiftSource: source)
}

func runCheck(_ arguments: [String]) {
    let showMovements = arguments.contains("--movements")
    let file = fileOption(arguments)
    let neverShipped = neverShippedOption(arguments)

    let result: ContentReadResult
    do {
        result = try readContent(file)
    } catch {
        fail("Could not read \(file): \(error)", code: CLIExitCode.problems)
    }

    let evaluation = evaluate(result.document)
    let previous = previousBuiltInDocument()
    let lost = previous.map { ContentChanges.lostItemProblems(old: $0, new: result.document, neverShipped: neverShipped) }
        ?? [ContentProblem(table: "document", row: "", message: "\(BuiltInContentExport.path) cannot be read, so the check "
            + "cannot tell whether an item has been lost. In a merge, take that file from the side whose "
            + "\(ContentFile.defaultPath) you did not keep. Otherwise get it back from git. Then run this again")]
    let problems = result.problems + evaluation.problems + lost
    guard let previous, problems.isEmpty else {
        for problem in problems { print(problem.description) }
        exit(CLIExitCode.problems)
    }

    // `evaluation.library` is already loaded above (and, since `problems`
    // is empty, definitely loaded successfully — a failed load always
    // contributes a problem, which would have exited already) — reused
    // here, for the change report and again below for `--movements`,
    // rather than loading the fixture a second or third time.
    print(summary(for: result.document, file: file))
    for line in ContentChanges.report(old: previous, new: result.document, library: evaluation.library) {
        print(line)
    }
    for warning in evaluation.warnings { print(warning.description) }

    if showMovements {
        for movement in result.document.movements.sorted(by: { $0.id < $1.id }) {
            let titles = ContentChecker.matchingTitles(of: movement, in: evaluation.library)
            print("\(movement.id): \(titles.joined(separator: ", "))")
        }
    }

    guard previous != result.document else { return }
    do {
        let source = try BuiltInContentExport.swiftSource(for: result.document)
        try source.write(toFile: BuiltInContentExport.path, atomically: true, encoding: .utf8)
    } catch {
        fail("Could not write \(BuiltInContentExport.path): \(error)", code: CLIExitCode.problems)
    }
}

/// Problems and warnings go to standard error; standard output carries
/// nothing but the compact JSON, or nothing at all on failure — so Task 8's
/// publish tool can use standard output directly as the upload body.
func runExportJSON(_ arguments: [String]) {
    let file = fileOption(arguments)

    let result: ContentReadResult
    do {
        result = try readContent(file)
    } catch {
        FileHandle.standardError.write(Data("Could not read \(file): \(error)\n".utf8))
        exit(CLIExitCode.problems)
    }

    let evaluation = evaluate(result.document)
    let problems = result.problems + evaluation.problems
    guard problems.isEmpty else {
        for problem in problems {
            FileHandle.standardError.write(Data((problem.description + "\n").utf8))
        }
        exit(CLIExitCode.problems)
    }
    for warning in evaluation.warnings {
        FileHandle.standardError.write(Data((warning.description + "\n").utf8))
    }

    do {
        let data = try result.document.publishJSON()
        print(String(decoding: data, as: UTF8.self))
    } catch {
        FileHandle.standardError.write(Data("Could not encode document: \(error)\n".utf8))
        exit(CLIExitCode.problems)
    }
}

/// Prints `ItemCatalog.all` as sorted-key JSON: the frozen copy the move
/// into the content file is proved against.
func runDumpItems() -> Never {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try! encoder.encode(ItemCatalog.all)
    print(String(decoding: data, as: UTF8.self))
    exit(0)
}

let allArguments = Array(CommandLine.arguments.dropFirst())
guard let command = allArguments.first else {
    fail("Usage: ironroad-content <check|export-json|dump-items> [--file <path>] [--movements] [--never-shipped <item id>]...")
}
let commandArguments = Array(allArguments.dropFirst())

switch command {
case "check": runCheck(commandArguments)
case "export-json": runExportJSON(commandArguments)
case "dump-items": runDumpItems()
default: fail("Unknown command \"\(command)\"")
}
