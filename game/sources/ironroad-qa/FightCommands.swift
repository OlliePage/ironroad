import Foundation
import IronroadCore
import IronroadQA

/// Runs `fight replay <fixture-path>` against a real `QAServerClient`: reads
/// the committed fixture (`QAFightFixture` — a `FightInput`, a play list and
/// the fingerprint recorded from the first passing run), posts it to
/// `POST /dev/fights/replay`, and compares the server's fingerprint with the
/// one the fixture pins.
///
/// Returns an exit code rather than calling `exit` itself, following
/// `ClockCommands`'s own shape: `Entrypoint` is the one place that
/// terminates the process, because the `HTTPClient` it built for `client`
/// must be shut down first on every exit path.
enum FightCommands {
    static func run(_ command: QACommand, client: QAServerClient) async -> QAExitCode {
        guard case let .fightReplay(fixturePath) = command else {
            // `Entrypoint` only ever calls this for `.fightReplay`; anything
            // else is a wiring mistake in this executable, not a state a
            // user's arguments can reach — the same contract
            // `ClockCommands.run`'s own `preconditionFailure` documents.
            preconditionFailure("FightCommands.run was called with a non-fight command: \(command)")
        }

        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: fixturePath))
        } catch {
            writeStandardError("Could not read the fixture at \(fixturePath): \(error)")
            return .dataError
        }

        let fixture: QAFightFixture
        do {
            fixture = try QADevJSON.decoder().decode(QAFightFixture.self, from: data)
        } catch {
            writeStandardError("Could not decode the fixture at \(fixturePath): \(error)")
            return .dataError
        }

        let request = QAFightReplayRequest(input: fixture.input, plays: fixture.plays)
        let payload: QAFightReplayPayload
        do {
            payload = try await client.replayFight(request)
        } catch let error as QAServerClient.ClientError {
            writeStandardError(error.description)
            return exitCode(for: error)
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        print("Fixture fingerprint:  \(fixture.expectedFingerprint)")
        print("Server fingerprint:   \(payload.fingerprint)")
        print("Outcome:              \(payload.log.outcome)")

        guard payload.fingerprint == fixture.expectedFingerprint else {
            writeStandardError(
                "The server's fingerprint does not match the fixture's recorded one. A CombatRules or "
                    + "species/item registry number moved; the commit that moved it must say so."
            )
            return .dataError
        }

        return .ok
    }

    /// `.unreachable` is this command's own reason to answer `.unavailable`
    /// (the QA server could not be reached at all) rather than the generic
    /// `.software` every other transport failure gets — matching
    /// `ClockCommands.exitCode(for:)`'s own reasoning for the same case.
    private static func exitCode(for error: QAServerClient.ClientError) -> QAExitCode {
        switch error {
        case .unreachable:
            return .unavailable
        case .unauthorised:
            return .configuration
        case .unexpectedStatus, .clockOutcome:
            return .software
        }
    }

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
