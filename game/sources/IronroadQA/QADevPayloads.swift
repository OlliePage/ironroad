import Foundation
import IronroadCore
import IronroadServer

/// Request and response bodies for the `/dev` routes, shared with the QA
/// CLI so a route's response and the CLI's decoder read the same shape
/// rather than two hand-written copies drifting apart.

/// `GET /dev/clock`'s response, and the success response of both
/// `POST /dev/clock/advance` and `POST /dev/clock/set`.
public struct QAClockPayload: Codable, Sendable, Equatable {
    public let now: Date
    public let offsetSeconds: Double

    public init(now: Date, offsetSeconds: Double) {
        self.now = now
        self.offsetSeconds = offsetSeconds
    }
}

/// `POST /dev/clock/advance`'s request body.
public struct QAClockAdvanceRequest: Codable, Sendable, Equatable {
    public let seconds: Double

    public init(seconds: Double) {
        self.seconds = seconds
    }
}

/// `POST /dev/clock/set`'s request body.
public struct QAClockSetRequest: Codable, Sendable, Equatable {
    public let now: Date

    public init(now: Date) {
        self.now = now
    }
}

/// `POST /dev/apple/note`'s request body: what the app gives Apple, and who the
/// made-up person holding the phone is.
public struct QAAppleNoteRequest: Codable, Sendable, Equatable {
    /// Begins `test.`.
    public let subject: String
    public let nonce: String

    public init(subject: String, nonce: String) {
        self.subject = subject
        self.nonce = nonce
    }
}

/// `POST /dev/apple/note`'s response: the note, as Apple would hand it to the app.
public struct QAAppleNotePayload: Codable, Sendable, Equatable {
    public let identityToken: String

    public init(identityToken: String) { self.identityToken = identityToken }
}

/// The wire shape of one `IngestLedger` entry, for the QA ingest-status
/// route. `IngestStatus` itself is not `Codable` — it is an implementation
/// type shared with production, not a wire format — so this flattens it
/// into one that is.
public struct QAIngestStatusPayload: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable {
        case inFlight, completed, failed
    }

    public let workoutID: String
    public let state: State
    public let since: Date
    public let error: String?

    public init(workoutID: String, status: IngestStatus) {
        self.workoutID = workoutID
        switch status {
        case .inFlight(let since):
            self.state = .inFlight
            self.since = since
            self.error = nil
        case .completed(let at):
            self.state = .completed
            self.since = at
            self.error = nil
        case .failed(let at, let error):
            self.state = .failed
            self.since = at
            self.error = error
        }
    }
}

/// Confirms a workout was stashed, echoing back the ID it was stashed under.
public struct QAStashedWorkoutPayload: Codable, Sendable, Equatable {
    public let workoutID: String

    public init(workoutID: String) {
        self.workoutID = workoutID
    }
}

/// Confirms an exercise-template library was stashed, with the count as the
/// one useful confirmation a caller cannot already see in the request body
/// it just sent.
public struct QAStashedTemplatesPayload: Codable, Sendable, Equatable {
    public let count: Int

    public init(count: Int) {
        self.count = count
    }
}

/// Confirms the routines were stashed, with how many there now are.
public struct QAStashedRoutinesPayload: Codable, Sendable, Equatable {
    public let count: Int

    public init(count: Int) {
        self.count = count
    }
}

/// `POST /dev/fights/replay`'s request body: a fixture, not a state poke —
/// an input and the play list the caller wants to run through the real
/// engine.
public struct QAFightReplayRequest: Codable, Sendable, Equatable {
    public let input: FightInput
    public let plays: [FightPlay]

    public init(input: FightInput, plays: [FightPlay]) {
        self.input = input
        self.plays = plays
    }
}

/// `POST /dev/fights/replay`'s success response: the log the engine produced
/// and its fingerprint, so a caller can compare against a phone-side replay
/// without recomputing it.
public struct QAFightReplayPayload: Codable, Sendable, Equatable {
    public let log: FightLog
    public let fingerprint: String

    public init(log: FightLog, fingerprint: String) {
        self.log = log
        self.fingerprint = fingerprint
    }
}

/// The `ironroad-qa fight replay` fixture document: a fight input, the play
/// list that wins it, and the fingerprint recorded from the first passing
/// run. Committed under `game/tests/IronroadQATests/Fixtures/fights/` (never
/// `tools/qa/fixtures/`, reserved for the owner's captured Hevy sessions), decoded
/// both by `FightCommands` (the CLI, in the `ironroad-qa` executable target)
/// and `FightFixtureGoldenTests` (the golden, in `IronroadQATests`), so the
/// two never drift onto two independently hand-written shapes.
public struct QAFightFixture: Codable, Sendable, Equatable {
    public let input: FightInput
    public let plays: [FightPlay]
    public let expectedFingerprint: String

    public init(input: FightInput, plays: [FightPlay], expectedFingerprint: String) {
        self.input = input
        self.plays = plays
        self.expectedFingerprint = expectedFingerprint
    }
}

/// ISO 8601 dates, sorted keys — one encoder and one decoder for every
/// `/dev` body, so every route and the CLI's decoder agree on exactly one
/// date format rather than each falling back to Foundation's default
/// (seconds-since-epoch `Double`).
public enum QADevJSON {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
