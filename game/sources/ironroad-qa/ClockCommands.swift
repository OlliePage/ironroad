import Foundation
import IronroadQA

/// Runs `clock`, `clock advance <duration>` and `clock set <iso8601>`
/// against a real `QAServerClient`, printing exactly the text
/// `QAClockCommandOutcome` composes for each outcome and returning the
/// matching `QAExitCode`.
///
/// Returns an exit code rather than calling `exit` itself: `Entrypoint` is
/// the one place that terminates the process, because the `HTTPClient` it
/// built for `client` must be shut down first on every exit path — see
/// `Entrypoint`'s own documentation for why. A `Never`-returning helper here
/// would make that impossible to guarantee.
///
/// Message composition itself does not live here: `QAClockCommandOutcome`
/// (in `IronroadQA`, unit-tested) owns the exact text for every clock-route
/// status, precisely because that mapping is pure data-in/text-out logic
/// that does not need this executable's process or socket to exercise — see
/// that type's own documentation (Task 20 review, Important 5). This file's
/// only remaining job is the exit-code mapping, since `QAExitCode` itself
/// belongs to this executable.
enum ClockCommands {
    static func run(_ command: QACommand, client: QAServerClient) async -> QAExitCode {
        do {
            let payload: QAClockPayload
            switch command {
            case .clock:
                payload = try await client.clock()
            case .clockAdvance(let duration):
                payload = try await client.advanceClock(by: duration)
            case .clockSet(let date):
                payload = try await client.setClock(to: date)
            default:
                // `Entrypoint` only ever calls this for the three
                // clock-shaped commands above; anything else is a wiring
                // mistake in this executable, not a state a user's
                // arguments can reach.
                preconditionFailure("ClockCommands.run was called with a non-clock command: \(command)")
            }
            print(QAClockCommandOutcome.succeeded(payload).message)
            return .ok
        } catch let error as QAServerClient.ClientError {
            writeStandardError(error.description)
            return exitCode(for: error)
        } catch {
            writeStandardError("\(error)")
            return .software
        }
    }

    /// `.unexpectedStatus` and the non-clock-specific `.unauthorised` map to
    /// exit codes that say nothing more specific than "the request failed";
    /// every clock-specific outcome gets its own exit code so a script
    /// driving this CLI can distinguish them — per `QAExitCode`'s own stated
    /// purpose — without parsing the printed prose (Task 20 review, the
    /// Minor on 502 and 503 sharing one code).
    ///
    /// `static` rather than `private`: `SendCommands` (`SendCommand.swift`)
    /// calls this directly, since `send` reaches two of the three clock
    /// routes (never `POST /dev/clock/set`) through the same
    /// `QAClockCommandOutcome` cases (`QAServerClient.clock()`,
    /// `advanceClock(by:)`) and must report identical exit codes for them.
    /// A Task 22 review found a second,
    /// byte-for-byte copy of this function (and of
    /// `exitCode(forClockOutcome:)` below) inside `SendCommand.swift`,
    /// justified only by this function's own, now-removed, `private` — two
    /// untested copies of one script-facing contract, free to drift apart
    /// silently. `internal` (the default for `static` with no access
    /// modifier) is the narrowest visibility that still lets another file in
    /// this same executable target call it.
    static func exitCode(for error: QAServerClient.ClientError) -> QAExitCode {
        switch error {
        case .unreachable:
            return .unavailable
        case .unauthorised:
            return .configuration
        case .unexpectedStatus:
            return .software
        case .clockOutcome(let outcome):
            return exitCode(forClockOutcome: outcome)
        }
    }

    /// `static` for the same reason as `exitCode(for:)` above: shared with
    /// `SendCommands` rather than duplicated.
    static func exitCode(forClockOutcome outcome: QAClockCommandOutcome) -> QAExitCode {
        switch outcome {
        case .succeeded:
            // Unreachable in practice: `QAServerClient`'s clock methods only
            // ever throw `.clockOutcome` for a non-`.succeeded` outcome — a
            // `.succeeded` case reaching here would be this client's own
            // wiring bug, not a state a real server response can produce.
            return .ok
        case .refused:
            return .refused
        case .sweepFailedAfterMove:
            // The clock moved; repeating the same command would move it
            // again. Distinct from `.moveFailed` below specifically so a
            // driving script can tell "do not retry" from "safe to retry"
            // without reading the message.
            return .partialEffectDoNotRepeat
        case .moveFailed:
            return .noEffectSafeToRetry
        case .unauthorised:
            return .configuration
        case .malformed, .other:
            return .software
        }
    }

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
