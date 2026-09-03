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
/// command gains one, it falls to the `default` case below and exits
/// `.software` with "not implemented yet".
@main
struct Entrypoint {
    static func main() {
        let realEnvironment = ProcessInfo.processInfo.environment
        let settings = QAToolSettings.fromEnvironment(realEnvironment)

        // Load qa.env from the resolved data directory now, so a malformed
        // file is caught at every invocation rather than only once a later
        // task's command body first tries to read a credential out of it.
        // `QAEnvironmentFile.load`'s own contract is "real environment
        // wins": a key already present in `realEnvironment` — blank or not
        // — is left untouched; only a key missing from it altogether is
        // filled in from the file. Nothing downstream consumes the merged
        // result yet, so it is validated and discarded rather than bound.
        do {
            _ = try QAEnvironmentFile.load(from: settings.environmentFile, into: realEnvironment)
        } catch {
            writeStandardError("\(error)")
            exit(QAExitCode.dataError.rawValue)
        }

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

        switch command {
        case .help:
            print(QACommandLine.usage)
            exit(QAExitCode.ok.rawValue)
        default:
            writeStandardError("Not implemented yet.")
            exit(QAExitCode.software.rawValue)
        }
    }

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
