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

/// The checker's business-rule problems plus the local-only Hevy-library
/// check (skipped, with one problem of its own, if the fixture cannot be
/// read at all — never cascaded into "every movement matches nothing"),
/// and separately its warnings. Loads the fixture at most once: `library`
/// is returned too, so `check --movements` reuses it instead of loading it
/// again. Read-time parse problems from `ContentFile.read` are each
/// caller's own concern, folded in before this runs.
struct Evaluation {
    let problems: [ContentProblem]
    let warnings: [ContentProblem]
    let library: [HevyLibraryTemplate]
}

func evaluate(_ document: ContentDocument) -> Evaluation {
    var problems = ContentChecker.problems(in: document)
    let library: [HevyLibraryTemplate]
    do {
        library = try HevyLibraryFixture.load(from: URL(fileURLWithPath: LegacyConversion.fixturePath))
        problems += ContentChecker.libraryProblems(in: document, library: library)
    } catch {
        library = []
        problems.append(ContentProblem(table: "document", row: "", message: "could not read \(LegacyConversion.fixturePath)"))
    }
    return Evaluation(problems: problems, warnings: ContentChecker.warnings(in: document), library: library)
}

func summary(for document: ContentDocument, file: String) -> String {
    "Checked \(file): \(document.diaries.count) diaries, \(document.tasks.count) tasks, "
        + "\(document.movements.count) movements, \(document.rewards.count) rewards."
}

/// "Since the last check", by task id: added (in the new document, not the
/// old), removed (the reverse), changed (the same id, a different row) —
/// ruling 3. A segment with nothing to report still names its zero count,
/// but only a non-empty one lists ids; the whole line collapses to "No
/// changes" when all three are empty.
func changeSummary(old: ContentDocument, new: ContentDocument) -> String {
    let oldByID = Dictionary(uniqueKeysWithValues: old.tasks.map { ($0.id, $0) })
    let newByID = Dictionary(uniqueKeysWithValues: new.tasks.map { ($0.id, $0) })
    let added = newByID.keys.filter { oldByID[$0] == nil }.sorted()
    let removed = oldByID.keys.filter { newByID[$0] == nil }.sorted()
    let changed = newByID.keys.filter { oldByID[$0] != nil && oldByID[$0] != newByID[$0] }.sorted()

    guard !added.isEmpty || !changed.isEmpty || !removed.isEmpty else {
        return "No changes since the last check."
    }
    func segment(_ count: Int, _ ids: [String], _ label: String) -> String {
        count > 0 ? "\(count) \(label) (\(ids.joined(separator: ", ")))" : "\(count) \(label)"
    }
    return "Since the last check: \(segment(added.count, added, "tasks added")), "
        + "\(segment(changed.count, changed, "changed")), \(segment(removed.count, removed, "removed"))."
}

/// The document the current, committed `BuiltInContent.swift` decodes to —
/// the baseline `changeSummary` compares against, and what tells `check`
/// whether that file needs rewriting at all. An unreadable or absent file
/// (only possible before the very first run ever writes one) reads as the
/// empty document, so every task in a first real run counts as added.
func previousBuiltInDocument() -> ContentDocument {
    let url = URL(fileURLWithPath: BuiltInContentExport.path)
    guard let source = try? String(contentsOf: url, encoding: .utf8),
          let document = try? BuiltInContentExport.document(fromSwiftSource: source)
    else {
        return ContentDocument()
    }
    return document
}

func runCheck(_ arguments: [String]) {
    let showMovements = arguments.contains("--movements")
    let file = fileOption(arguments)

    let result: ContentReadResult
    do {
        result = try ContentFile.read(at: URL(fileURLWithPath: file))
    } catch {
        fail("Could not read \(file): \(error)", code: CLIExitCode.problems)
    }

    let evaluation = evaluate(result.document)
    let problems = result.problems + evaluation.problems
    guard problems.isEmpty else {
        for problem in problems { print(problem.description) }
        exit(CLIExitCode.problems)
    }

    let previous = previousBuiltInDocument()
    print(summary(for: result.document, file: file))
    print(changeSummary(old: previous, new: result.document))
    for warning in evaluation.warnings { print(warning.description) }

    // `evaluation.library` is already loaded above (and, since `problems`
    // is empty, definitely loaded successfully — a failed load always
    // contributes a problem, which would have exited already) — reused
    // here rather than loading the fixture a second time.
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
        result = try ContentFile.read(at: URL(fileURLWithPath: file))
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
        let data = try APIJSONCoding.encode(result.document)
        print(String(decoding: data, as: UTF8.self))
    } catch {
        FileHandle.standardError.write(Data("Could not encode document: \(error)\n".utf8))
        exit(CLIExitCode.problems)
    }
}

/// Temporary, deleted with `LegacyConversion` in Task 4: builds the document
/// from today's Swift catalogue and writes it to the content file, creating
/// the file first if this is its very first run.
func runConvertLegacy(_ arguments: [String]) {
    let file = fileOption(arguments)
    let url = URL(fileURLWithPath: file)
    do {
        let document = try LegacyConversion.document { note in print(note) }
        if !FileManager.default.fileExists(atPath: url.path) {
            try ContentFile.create(at: url)
        }
        try ContentFile.write(document, to: url)
        print("Wrote \(file): \(document.diaries.count) diaries, \(document.tasks.count) tasks, "
            + "\(document.movements.count) movements, \(document.rewards.count) rewards.")
    } catch {
        fail("convert-legacy failed: \(error)", code: CLIExitCode.problems)
    }
}

let allArguments = Array(CommandLine.arguments.dropFirst())
guard let command = allArguments.first else {
    fail("Usage: ironroad-content <check|export-json|convert-legacy> [--file <path>] [--movements]")
}
let commandArguments = Array(allArguments.dropFirst())

switch command {
case "check": runCheck(commandArguments)
case "export-json": runExportJSON(commandArguments)
case "convert-legacy": runConvertLegacy(commandArguments)
default: fail("Unknown command \"\(command)\"")
}
