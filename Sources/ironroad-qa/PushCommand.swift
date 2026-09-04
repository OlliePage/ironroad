import Foundation
import IronroadQA

/// Runs `push <payload.apns> [--bundle <id>] [--device <udid|booted>]` — a
/// thin wrapper over `xcrun simctl push` (`SimulatorTool.push`) that
/// delivers a hand-written APNs payload to the simulator. Every validation
/// runs before `xcrun` is ever invoked, per the Task 25 brief; the two
/// decisions behind that validation — whether the payload's shape is
/// acceptable, and which bundle ID (if any) to pass to `simctl` — are pure
/// logic in `IronroadQA` (`PushPayloadValidation`, `PushBundleSelection`),
/// unit-tested there under the Task 20 controller ruling: pure logic
/// belongs where it is testable, and this file owns only the I/O around
/// it — reading the file, checking `xcrun`'s availability, calling
/// `SimulatorTool`, and printing.
///
/// Talks to no QA server at all, so — like `CaptureCommands` — this is one
/// of the commands `Entrypoint` never builds a `QAServerClient` or an owned
/// `HTTPClient` for.
enum PushCommand {

    /// Returns an exit code rather than calling `exit` itself, matching
    /// every other command body in this executable — see `Entrypoint`'s own
    /// documentation for why `Entrypoint` is the one place that terminates
    /// the process.
    static func run(_ command: QACommand, settings: QAToolSettings) -> QAExitCode {
        guard case let .push(payloadPath, explicitBundleID, device) = command else {
            // `Entrypoint` only ever calls this for `.push`; anything else
            // is a wiring mistake in this executable, not a state a user's
            // arguments can reach — the same contract `ClockCommands.run`'s
            // own `preconditionFailure` already documents.
            preconditionFailure("PushCommand.run was called with a non-push command: \(command)")
        }

        // 1. The file exists. A filesystem fact `PushPayloadValidation`,
        // being pure, cannot check for itself.
        guard FileManager.default.fileExists(atPath: payloadPath) else {
            writeStandardError(PushOutcomeMessage.noPayload(at: payloadPath))
            return .dataError
        }

        // A directory passes the `fileExists` check above (it is true for
        // directories too) but fails here, so `push <a-directory>` reaches
        // this branch rather than the one above. Reported as `.dataError`
        // (65), matching the plan's rule that every payload-validation
        // failure exits 65, rather than `.ioError` (74) — an unreadable
        // payload is a fact about the argument `push` was given, not an
        // I/O fault independent of it.
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: payloadPath))
        } catch {
            writeStandardError(PushOutcomeMessage.couldNotRead(payloadPath, error: error))
            return .dataError
        }

        // 2 & 3 & 4: JSON-object shape, the "aps" key, then the size
        // ceiling — in the brief's own order, decided by `IronroadQA`.
        do {
            try PushPayloadValidation.validate(data: data, path: payloadPath)
        } catch let error as PushPayloadError {
            writeStandardError(error.description)
            return .dataError
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        // Every validation above has run and passed; only now is `xcrun`
        // even consulted. Checked up front, exactly as `SimulatorTool`'s
        // own documentation says every caller (`ResetCommand`, this file)
        // does, rather than only discovered by letting `tool.push` throw —
        // though that reactive path is still handled below, for the narrow
        // TOCTOU window `SimulatorTool.isAvailable`'s own documentation
        // describes.
        guard SimulatorTool.isAvailable else {
            writeStandardError(SimulatorTool.ToolError.xcrunUnavailable.description)
            return .unavailable
        }

        let bundleID = PushBundleSelection.resolve(
            explicitBundleID: explicitBundleID,
            payloadCarriesSimulatorTargetBundle: PushBundleSelection.payloadCarriesSimulatorTargetBundle(in: data),
            defaultBundleID: settings.bundleID
        )

        let tool = SimulatorTool()
        do {
            try tool.push(device: device, bundleID: bundleID, payload: URL(fileURLWithPath: payloadPath))
        } catch SimulatorTool.ToolError.xcrunUnavailable {
            // The TOCTOU window `SimulatorTool.isAvailable`'s own
            // documentation describes: xcrun was there for the check above
            // but is gone by the time `run` actually launches it.
            writeStandardError(SimulatorTool.ToolError.xcrunUnavailable.description)
            return .unavailable
        } catch let error as SimulatorTool.ToolError {
            // `simctl` itself failed (a non-zero exit, or the command timed
            // out) — its own description already carries `simctl`'s stderr.
            writeStandardError(error.description)
            return .software
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        print(PushOutcomeMessage.pushed(payloadPath, to: device))
        return .ok
    }

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
