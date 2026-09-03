import Foundation
import IronroadQA

/// Every exit status `ironroad-qa` can return, named so a script driving
/// this CLI can distinguish "the operation was refused" from "the tool
/// itself is misconfigured" without parsing prose. Numbered after the
/// closest `sysexits(3)` equivalent where one exists (`EX_USAGE` 64,
/// `EX_DATAERR` 65, `EX_UNAVAILABLE` 69, `EX_SOFTWARE` 70, `EX_IOERR` 74,
/// `EX_CONFIG` 78); `ok` and `refused` are this tool's own.
///
/// Every command but `help` is unimplemented until a later task fills it in
/// — see `main()` — so most of these are not reachable yet. They are all
/// declared now, rather than added one at a time, so a later task never has
/// to renumber one a script has already started depending on.
enum QAExitCode: Int32 {
    case ok = 0
    /// The QA server refused the request outright — for example, a `clock
    /// set` that would move the clock backwards.
    case refused = 1
    case usage = 64
    case dataError = 65
    /// The QA server could not be reached, or (for `push`) `xcrun` is
    /// absent.
    case unavailable = 69
    /// The command ran but the operation itself failed — for example, a
    /// `send` replay the server rejected after accepting the request.
    case software = 70
    case ioError = 74
    case serverStillRunning = 75
    case configuration = 78
}

/// `ironroad-qa`'s composition root. Deliberately thin: the grammar lives in
/// `QACommandLine` and the settings resolution in `QAToolSettings`, both in
/// `IronroadQA` and both unit-tested there — this file only reads the
/// environment, parses, and dispatches. The HTTP client and every command's
/// body are added here by Tasks 20–25, one command at a time; until a given
/// command gains one, it falls through to the final two lines below and
/// exits `.software` with "not implemented yet".
@main
struct Entrypoint {
    static func main() {
        let realEnvironment = ProcessInfo.processInfo.environment
        let settings = QAToolSettings.fromEnvironment(realEnvironment)

        // Parse before touching qa.env. The brief originally called for
        // loading qa.env first, but that let a malformed file (a bare
        // pasted credential, missing its `KEY=` prefix — precisely the
        // mistake `QAEnvironmentFile.FileError.malformedLine`'s own
        // documentation anticipates) disable `help` and the parse-error
        // path themselves: the one command, and the one path, that could
        // actually tell the operator how to fix it. Parsing first means a
        // bad invocation (`bogus`) or a request for `help` never touches
        // qa.env at all, so neither can be taken down by it (Task 19
        // review, Important 4).
        let arguments = Array(CommandLine.arguments.dropFirst())
        let command: QACommand
        do {
            command = try QACommandLine.parse(arguments)
        } catch {
            let description = (error as? QACommandLineError)?.description ?? "\(error)"
            writeStandardError(description)
            writeStandardError(QACommandLine.usage)
            exit(QAExitCode.usage.rawValue)
        }

        guard command != .help else {
            print(QACommandLine.usage)
            exit(QAExitCode.ok.rawValue)
        }

        // Only `capture` actually needs a credential out of qa.env (it is
        // the one command that reaches Hevy); loading it unconditionally
        // here for every other command too is a simplicity choice, not a
        // requirement every command shares — it means one load site rather
        // than each future command body deciding for itself whether to
        // read qa.env. `help` (already handled above) is the one command
        // exempted, so it can never be disabled by a malformed file.
        // `QAEnvironmentFile.load`'s own contract is "real environment
        // wins": a key already present in `realEnvironment` — blank or not
        // — is left untouched; only a key missing from it altogether is
        // filled in from the file. No command body consumes the merged
        // result yet, so it is validated and discarded rather than bound.
        do {
            _ = try QAEnvironmentFile.load(from: settings.environmentFile, into: realEnvironment)
        } catch {
            writeStandardError("\(error)")
            exit(QAExitCode.dataError.rawValue)
        }

        writeStandardError("Not implemented yet.")
        exit(QAExitCode.software.rawValue)
    }

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
