import Foundation
import IronroadQA

/// Runs `clock`, `clock advance <duration>` and `clock set <iso8601>`
/// against a real `QAServerClient`, printing exactly the text this task's
/// brief pins for each outcome and returning the matching `QAExitCode`.
///
/// Returns an exit code rather than calling `exit` itself: `Entrypoint` is
/// the one place that terminates the process, because the `HTTPClient` it
/// built for `client` must be shut down first on every exit path — see
/// `Entrypoint`'s own documentation for why. A `Never`-returning helper here
/// would make that impossible to guarantee.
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
            print(formatClockLine(payload))
            return .ok
        } catch let error as QAServerClient.ClientError {
            writeStandardError(error.description)
            return exitCode(for: error)
        } catch {
            writeStandardError("\(error)")
            return .software
        }
    }

    /// `QA instant: <now>  (offset +<offset>; wall clock <wall>)` — the
    /// success line for all three clock commands, per this task's brief.
    ///
    /// `wall clock` is derived from the payload itself (`now - offsetSeconds`),
    /// not a fresh `Date()` taken at print time: the server computed `now`
    /// from its own wall clock at the moment it handled the request, and
    /// deriving the value this way reports exactly that instant, unaffected
    /// by however long the round trip, JSON decode and this formatting step
    /// then took.
    private static func formatClockLine(_ payload: QAClockPayload) -> String {
        let instant = QAServerClient.formatInstant(payload.now)
        let wallClock = QAServerClient.formatInstant(payload.now.addingTimeInterval(-payload.offsetSeconds))
        let offset = QAServerClient.formatOffset(payload.offsetSeconds)
        return "QA instant: \(instant)  (offset +\(offset); wall clock \(wallClock))"
    }

    private static func exitCode(for error: QAServerClient.ClientError) -> QAExitCode {
        switch error {
        case .clockRefused:
            return .refused
        case .unreachable:
            return .unavailable
        case .unauthorised:
            return .configuration
        case .unexpectedStatus:
            return .software
        }
    }

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
