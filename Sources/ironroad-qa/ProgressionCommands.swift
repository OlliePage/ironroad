import Foundation
import HevyKit
import IronroadCore
import IronroadQA

enum ProgressionCommands {
    static func run(_ command: QACommand, client: QAServerClient,
        fixturesDirectory: URL) async -> QAExitCode {
        do {
            switch command {
            case let .replay(workoutID):
                try printJSON(try await client.replayProjection(.init(fromWorkoutID: workoutID)))
            case let .revise(name, revisionID, deleted):
                let path = try FixtureCodec.fixtureURL(named: name, in: fixturesDirectory)
                let workout = try FixtureCodec.decodeWorkout(Data(contentsOf: path))
                guard let workoutID = workout.id, QAProgressionValidation.isWorkoutID(workoutID) else {
                    writeStandardError("The fixture needs its original workout ID.")
                    return .dataError
                }
                // A revision preserves the original dates and identity. Sending
                // another webhook for a completed ID cannot perform this edit.
                if !deleted { try await client.stashWorkout(workout) }
                let request = QAProjectionRevisionRequest(workoutID: workoutID,
                    revisionID: revisionID, kind: deleted ? .deleted : .updated)
                try printJSON(try await client.reviseWorkout(request))
            default:
                preconditionFailure("Progression command dispatch is invalid")
            }
            return .ok
        } catch let error as QAServerClient.ClientError {
            writeStandardError(error.description)
            switch error {
            case .unauthorised: return .configuration
            case .unreachable: return .unavailable
            case let .unexpectedStatus(_, _, status, _):
                return [400, 409, 413].contains(status) ? .refused : .software
            case .clockOutcome: return .software
            }
        } catch {
            writeStandardError("Could not read the fixture or encode the progression receipt.")
            return .dataError
        }
    }

    private static func printJSON<T: Encodable>(_ value: T) throws {
        let encoder = QADevJSON.encoder()
        encoder.outputFormatting = [.sortedKeys]
        FileHandle.standardOutput.write(try encoder.encode(value) + Data("\n".utf8))
    }
}
