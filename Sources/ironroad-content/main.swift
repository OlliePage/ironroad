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
        + "\(document.attribution.count) exercise attributions, \(document.citations.count) citations."
}

/// The document the current, committed `BuiltInContent.swift` decodes to —
/// the baseline `ContentChanges.report` compares against, and what tells
/// `check` whether that file needs rewriting at all. An unreadable or
/// absent file (only possible before the very first run ever writes one)
/// reads as the empty document, so every task in a first real run counts
/// as added.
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
        try ContentFile.upgrade(at: URL(fileURLWithPath: file))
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

    // `evaluation.library` is already loaded above (and, since `problems`
    // is empty, definitely loaded successfully — a failed load always
    // contributes a problem, which would have exited already) — reused
    // here, for the change report and again below for `--movements`,
    // rather than loading the fixture a second or third time.
    let previous = previousBuiltInDocument()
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
        try ContentFile.upgrade(at: URL(fileURLWithPath: file))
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
        // Attribution ships in the binary only; leaving it out keeps the
        // publish body well under the server's 1 MiB cap. Items are not
        // published yet.
        let data = try APIJSONCoding.encode(result.document.withoutAttribution.withoutItems)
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

/// One-off: copies today's `ItemCatalog.all` into the content file, replacing
/// its item and move rows and leaving drops alone. Positions step by 10 so
/// rows can be slotted in between in DataGrip. Every row starts in the shop's
/// rotation: the shop keeps its own kind and ledger-side filter, so this
/// column can only ever take an item out.
func runSeedItems(_ arguments: [String]) {
    let file = fileOption(arguments)
    let url = URL(fileURLWithPath: file)
    do {
        try ContentFile.upgrade(at: url)
        var document = try ContentFile.read(at: url).document
        document.items = ItemCatalog.all.enumerated().map { index, item in
            ItemRow(
                id: item.id.rawValue, position: (index + 1) * 10, name: item.name, kind: item.kind.rawValue,
                slot: item.slot?.rawValue, requirementSkill: item.requirement?.skill.rawValue,
                requirementLevel: item.requirement?.level, setID: item.setID, defence: item.defence,
                heals: item.heals, potion: item.potion?.rawValue, potionPercent: item.potionPercent,
                sellPrice: item.sellPrice, ledgerSide: item.ledgerSide, twoHanded: item.twoHanded,
                soldInShop: true, assetName: item.assetName)
        }
        document.itemMoves = ItemCatalog.all.flatMap { item in
            item.moves.enumerated().map { index, move in
                ItemMoveRow(
                    itemID: item.id.rawValue, position: index + 1, name: move.name, power: move.power,
                    damageType: move.type.rawValue, staminaCost: move.staminaCost,
                    staggerPercent: move.staggerPercent)
            }
        }
        try ContentFile.write(document, to: url)
        print("Seeded \(file): \(document.items.count) items, \(document.itemMoves.count) moves.")
    } catch {
        fail("Could not seed \(file): \(error)", code: CLIExitCode.problems)
    }
}

let allArguments = Array(CommandLine.arguments.dropFirst())
guard let command = allArguments.first else {
    fail("Usage: ironroad-content <check|export-json|dump-items|seed-items> [--file <path>] [--movements]")
}
let commandArguments = Array(allArguments.dropFirst())

switch command {
case "check": runCheck(commandArguments)
case "export-json": runExportJSON(commandArguments)
case "dump-items": runDumpItems()
case "seed-items": runSeedItems(commandArguments)
default: fail("Unknown command \"\(command)\"")
}
