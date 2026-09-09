import AsyncHTTPClient
import Foundation
import HevyKit
import HummingbirdTLS
import IronroadCore
import IronroadQA
import NIOCore
import NIOHTTP1

/// Talks to a running `ironroad-qa-server` over HTTPS: the `/dev` routes
/// `QADevRoutes` mounts, and the three production routes the rig also needs
/// (`/health`, `/skills`, and the Hevy webhook path).
///
/// Every method throws `ClientError` rather than a raw `AsyncHTTPClient` or
/// `Decodable` failure, so `ironroad-qa`'s command bodies — this task's
/// `ClockCommands`, and every later task's `capture`/`send`/`push`/`reset` —
/// can pattern-match on a handful of named outcomes instead of inspecting
/// HTTP status codes themselves.
///
/// The three clock methods below only ever perform the HTTP round trip; the
/// actual interpretation of what `GET /dev/clock`, `POST /dev/clock/advance`
/// and `POST /dev/clock/set` answered — including the 409/502/503 split
/// documented on `QAClockCommandOutcome` — lives there, in `IronroadQA`,
/// which is unit-tested. That split was made deliberately (Task 20 review,
/// Important 5): this executable target carries no automated tests by this
/// rig's own design, and two real defects in that exact status→message
/// mapping (Importants 2 and 3) went undetected here for exactly that
/// reason. This type stays responsible for the one thing that genuinely
/// cannot be unit-tested — opening a socket and completing a TLS handshake —
/// and delegates everything that can be.
public struct QAServerClient: Sendable {

    /// Why a `QAServerClient` call could not be carried out. Every case's
    /// associated data is exactly what `description` needs to print a
    /// complete, directly-printable diagnostic, matching this module's own
    /// convention (`QACommandLineError`, `QADuration.ParseError`,
    /// `QAEnvironmentFile.FileError` all do the same) — a caller prints
    /// `error.description` and picks an exit code from the case, never
    /// re-deriving its own message from the HTTP status.
    public enum ClientError: Error, CustomStringConvertible {
        /// The TCP/TLS connection itself failed, or collecting the response
        /// body did — most often because the QA server is not running, but
        /// also reachable for a certificate the server presents that this
        /// client does not trust (for example a stale one left over from
        /// before a `reset` regenerated it) or a connection that is
        /// accepted but never answered. `underlying` is the transport
        /// error's own description; `description` below prints the pinned
        /// first line unconditionally (this task's brief pins its exact
        /// text) and appends `underlying` on a second line, since on Linux
        /// there is no incidental Security-framework prompt to tell the two
        /// causes apart otherwise (Task 20 review, Important 4).
        case unreachable(url: String, underlying: String)
        /// The server answered, but not with a status this client
        /// recognises for the request it made — reachable only from the
        /// five non-clock methods below (`stashWorkout`, `putExerciseTemplates`,
        /// `fireWebhook`, `ingestStatus`, `skills`); every clock-route
        /// status is interpreted by `QAClockCommandOutcome` instead, never
        /// this case. `body` is the response's own raw bytes, capped to at
        /// most 1024 bytes, for a status this client does not otherwise
        /// recognise; for a response that failed to decode where this
        /// client expected a particular shape, `body` is instead this
        /// client's own explanatory sentence (interpolating the decode
        /// error directly) and is **not** similarly capped — it is this
        /// client's own text, not attacker- or server-controlled.
        case unexpectedStatus(method: String, path: String, status: UInt, body: String)
        /// A clock-route response, already interpreted by
        /// `QAClockCommandOutcome.interpret`. Every non-`.succeeded` case
        /// reaches here; `.succeeded` never does, since `clock()`,
        /// `advanceClock(by:)` and `setClock(to:)` return the payload
        /// directly for that one case instead of throwing.
        case clockOutcome(QAClockCommandOutcome)
        /// 401 on one of the five non-clock methods: the credential this
        /// client sent does not match the one the running server is
        /// configured with — `qa.env` and the server have drifted apart.
        /// Never carries either credential. (A clock-route 401 is instead
        /// `QAClockCommandOutcome.unauthorised`, wrapped in `.clockOutcome`.)
        case unauthorised(path: String)

        public var description: String {
            switch self {
            case let .unreachable(url, underlying):
                return "The QA server is not answering at \(url). Start it with: "
                    + "swift run ironroad-qa-server\n(\(underlying))"
            case let .unexpectedStatus(method, path, status, body):
                return "\(method) \(path) returned an unexpected status \(status): \(body)"
            case .clockOutcome(let outcome):
                return outcome.message
            case let .unauthorised(path):
                return "The QA server rejected the credentials for \(path) (401). Check that "
                    + "qa.env's HEVY_WEBHOOK_SECRET and READ_API_KEY match the running server's "
                    + "configuration — neither value is ever printed here."
            }
        }
    }

    /// The paths, timeouts and response-size cap this client uses, so a
    /// caller can retune them without editing this type. Named `static`
    /// properties with a `.default`, per this rig's own rule against
    /// inlining a constant a second time somewhere it can drift — with one
    /// acknowledged exception: the 1024-byte diagnostic-text cap
    /// (`ClientError.unexpectedStatus`'s doc above, and the equivalent cap
    /// inside `QAClockCommandOutcome`) is inlined at each call site rather
    /// than named here, flagged for a future pass rather than silently
    /// left unmentioned.
    public struct Constants: Sendable, Equatable {
        public var healthPath: String
        public var clockPath: String
        public var clockAdvancePath: String
        public var clockSetPath: String
        public var stashWorkoutPath: String
        public var exerciseTemplatesPath: String
        /// A workout ID is appended directly to this to form
        /// `GET /dev/ingest/<id>`.
        public var ingestStatusPathPrefix: String
        public var skillsPath: String
        public var fightReplayPath: String
        public var projectionReplayPath: String
        public var projectionRevisionPath: String
        public var bodyMassPath: String
        public var requestTimeoutSeconds: Int64
        public var maximumResponseBytes: Int

        public init(
            healthPath: String = "/health",
            clockPath: String = "/dev/clock",
            clockAdvancePath: String = "/dev/clock/advance",
            clockSetPath: String = "/dev/clock/set",
            stashWorkoutPath: String = "/dev/hevy/workouts",
            exerciseTemplatesPath: String = "/dev/hevy/exercise-templates",
            ingestStatusPathPrefix: String = "/dev/ingest/",
            skillsPath: String = "/skills",
            fightReplayPath: String = "/dev/fights/replay",
            projectionReplayPath: String = "/dev/projection/replay",
            projectionRevisionPath: String = "/dev/projection/revision",
            bodyMassPath: String = "/body-mass",
            requestTimeoutSeconds: Int64 = 10,
            maximumResponseBytes: Int = 16 * 1024 * 1024
        ) {
            self.healthPath = healthPath
            self.clockPath = clockPath
            self.clockAdvancePath = clockAdvancePath
            self.clockSetPath = clockSetPath
            self.stashWorkoutPath = stashWorkoutPath
            self.exerciseTemplatesPath = exerciseTemplatesPath
            self.ingestStatusPathPrefix = ingestStatusPathPrefix
            self.skillsPath = skillsPath
            self.fightReplayPath = fightReplayPath
            self.projectionReplayPath = projectionReplayPath
            self.projectionRevisionPath = projectionRevisionPath
            self.bodyMassPath = bodyMassPath
            self.requestTimeoutSeconds = requestTimeoutSeconds
            self.maximumResponseBytes = maximumResponseBytes
        }

        public static let `default` = Constants()
    }

    private let settings: QAToolSettings
    private let webhookSecret: String
    private let readAPIKey: String
    private let httpClient: HTTPClient
    private let constants: Constants

    public init(
        settings: QAToolSettings,
        webhookSecret: String,
        readAPIKey: String,
        httpClient: HTTPClient,
        constants: Constants = .default
    ) {
        self.settings = settings
        self.webhookSecret = webhookSecret
        self.readAPIKey = readAPIKey
        self.httpClient = httpClient
        self.constants = constants
    }

    /// An `HTTPClient` configured to trust exactly the certificate this rig
    /// generated for itself (`settings.certificatePath`) — never the system
    /// trust store, and never `certificateVerification = .none`. The QA
    /// server's certificate is self-signed, so it would fail full
    /// verification against system roots; disabling verification altogether
    /// would instead accept *any* server answering at the configured URL,
    /// which defeats the point of using HTTPS for a credential-bearing rig
    /// at all. Trusting exactly this one file gets both: a real TLS
    /// handshake, against a trust root scoped to the one server this CLI is
    /// meant to talk to.
    ///
    /// Does not itself check that `settings.certificatePath` exists.
    /// `Entrypoint.makeServerClient` does, before calling this, so for
    /// `clock`/`send`/`push` a missing certificate file is reported as the
    /// client-configuration problem it is (`QAExitCode.configuration`)
    /// rather than surfacing here as a confusing `NIOSSLError` wrapped in
    /// `.unreachable` (Task 20 review, Important 4). `runResetCommand` is a
    /// second call site with no such check — deliberately: `reset` must
    /// still work, and refuse for its own reasons, on a freshly-generated
    /// rig that has no certificate yet at all.
    public static func makeHTTPClient(settings: QAToolSettings, constants: Constants = .default) -> HTTPClient {
        var tlsConfiguration = TLSConfiguration.makeClientConfiguration()
        tlsConfiguration.trustRoots = .file(settings.certificatePath)
        let configuration = HTTPClient.Configuration(
            tlsConfiguration: tlsConfiguration,
            timeout: .init(connect: .seconds(constants.requestTimeoutSeconds))
        )
        return HTTPClient(eventLoopGroupProvider: .singleton, configuration: configuration)
    }

    /// `GET /health` — unauthenticated in both production and the QA
    /// server. Never throws: a connection failure and a non-200 both simply
    /// mean "not reachable", which is all a caller of this specific method
    /// wants to know.
    ///
    /// **Not safe for `reset`'s own purpose.** This collapses a genuinely
    /// absent server and every other failure (a TLS error, a DNS failure, a
    /// timeout) to the same `false` — exactly right for a caller that only
    /// wants "can I talk to it right now", exactly wrong for a caller about
    /// to delete files on the strength of the answer. `ResetCommand` uses
    /// `probeHealth()` below instead; see `QAHealthProbe`'s own
    /// documentation for why the distinction matters (Task 24 review,
    /// Critical 1).
    public func isReachable() async -> Bool {
        guard let result = try? await perform(method: .GET, path: constants.healthPath, authorization: nil, body: nil)
        else {
            return false
        }
        return result.status == 200
    }

    /// `GET /health`, interpreted through `QAHealthProbe` — the pure, tested
    /// mapping in `IronroadQA` that distinguishes "the connection was
    /// refused outright" (proof the server is not running) from every other
    /// failure shape (proof of nothing at all). This method's own job is
    /// only the round trip: perform the request, and hand `QAHealthProbe.interpret`
    /// either the status it got back or the transport failure's own
    /// description — never both, never neither.
    public func probeHealth() async -> QAHealthProbe {
        do {
            let result = try await perform(method: .GET, path: constants.healthPath, authorization: nil, body: nil)
            return QAHealthProbe.interpret(status: result.status, transportFailureDescription: nil)
        } catch let error as ClientError {
            guard case let .unreachable(_, underlying) = error else {
                // `perform` only ever throws `.unreachable` for a
                // connection-level failure; every other `ClientError` case
                // means a response WAS received (an unexpected status, an
                // outcome `QAClockCommandOutcome` interpreted, a 401) —
                // none of which this method's own call site can produce,
                // since it authenticates nothing and inspects the raw
                // status itself rather than delegating to a case that could
                // throw one of those. Handled anyway, rather than force-
                // unwrapped, so a future change to `perform` cannot turn
                // this into a crash.
                return .inconclusive(reason: "\(error)")
            }
            return QAHealthProbe.interpret(status: nil, transportFailureDescription: underlying)
        } catch {
            return .inconclusive(reason: "\(error)")
        }
    }

    /// `GET /dev/clock`.
    public func clock() async throws -> QAClockPayload {
        try unwrapSucceeded(try await clockOutcome(method: .GET, path: constants.clockPath, body: nil))
    }

    /// `POST /dev/clock/advance`. See `QAClockCommandOutcome` for what a
    /// 409, 502 or 503 response means and how each is surfaced.
    public func advanceClock(by duration: QADuration) async throws -> QAClockPayload {
        let body = try QADevJSON.encoder().encode(QAClockAdvanceRequest(seconds: duration.seconds))
        return try unwrapSucceeded(
            try await clockOutcome(method: .POST, path: constants.clockAdvancePath, body: body)
        )
    }

    /// `POST /dev/clock/set`. See `QAClockCommandOutcome` for what a 409,
    /// 502 or 503 response means and how each is surfaced.
    public func setClock(to date: Date) async throws -> QAClockPayload {
        let body = try QADevJSON.encoder().encode(QAClockSetRequest(now: date))
        return try unwrapSucceeded(
            try await clockOutcome(method: .POST, path: constants.clockSetPath, body: body)
        )
    }

    /// `POST /dev/hevy/workouts`.
    public func stashWorkout(_ workout: HevyWorkout) async throws {
        let body = try FixtureCodec.encode(workout)
        let result = try await perform(
            method: .POST, path: constants.stashWorkoutPath, authorization: webhookSecret, body: body
        )
        guard result.status == 200 else {
            throw statusError(method: .POST, path: constants.stashWorkoutPath, status: result.status, body: result.body)
        }
    }

    /// `PUT /dev/hevy/exercise-templates`. Returns the count the server
    /// confirms it stashed.
    public func putExerciseTemplates(_ templates: [HevyExerciseTemplate]) async throws -> Int {
        let body = try FixtureCodec.encode(templates)
        let result = try await perform(
            method: .PUT, path: constants.exerciseTemplatesPath, authorization: webhookSecret, body: body
        )
        guard result.status == 200 else {
            throw statusError(
                method: .PUT, path: constants.exerciseTemplatesPath, status: result.status, body: result.body
            )
        }
        do {
            return try QADevJSON.decoder().decode(QAStashedTemplatesPayload.self, from: result.body).count
        } catch {
            throw ClientError.unexpectedStatus(
                method: "PUT", path: constants.exerciseTemplatesPath, status: result.status,
                body: "could not decode the stash confirmation: \(error)"
            )
        }
    }

    /// `POST <settings.webhookPath>` — the same Hevy webhook route
    /// production serves, with a body of `{"workoutId": "<id>"}`. Expects
    /// 200, which `WebhookRouter.status(for:)` answers for every outcome
    /// Hevy itself is meant to see as "delivered", including a duplicate.
    public func fireWebhook(workoutID: String) async throws {
        let body = try QADevJSON.encoder().encode(QAWebhookFireRequest(workoutId: workoutID))
        let result = try await perform(
            method: .POST, path: settings.webhookPath, authorization: webhookSecret, body: body
        )
        guard result.status == 200 else {
            throw statusError(method: .POST, path: settings.webhookPath, status: result.status, body: result.body)
        }
    }

    /// `GET /dev/ingest/<workoutID>`. `nil` for a workout the ledger has
    /// never heard of (404) — not an error, since "not ingested yet" is a
    /// perfectly ordinary answer while `send` is still polling for it.
    public func ingestStatus(workoutID: String) async throws -> QAIngestStatusPayload? {
        let path = constants.ingestStatusPathPrefix + workoutID
        let result = try await perform(method: .GET, path: path, authorization: webhookSecret, body: nil)

        switch result.status {
        case 200:
            do {
                return try QADevJSON.decoder().decode(QAIngestStatusPayload.self, from: result.body)
            } catch {
                throw ClientError.unexpectedStatus(
                    method: "GET", path: path, status: result.status,
                    body: "could not decode the ingest status: \(error)"
                )
            }
        case 404:
            return nil
        case 401:
            throw ClientError.unauthorised(path: path)
        default:
            throw ClientError.unexpectedStatus(
                method: "GET", path: path, status: result.status,
                body: String(decoding: result.body.prefix(1024), as: UTF8.self)
            )
        }
    }

    /// `GET /skills` — authenticated with the read key, never the webhook
    /// secret: Hevy's credential must not thereby gain read access to
    /// training history (`AppAuthenticator`'s own design).
    public func skills() async throws -> SkillsPayload {
        let result = try await perform(method: .GET, path: constants.skillsPath, authorization: readAPIKey, body: nil)

        switch result.status {
        case 200:
            do {
                // `SkillsPayload` carries no dates, so the plain decoder
                // (not `QADevJSON.decoder()`'s ISO 8601 strategy, which
                // exists only for the `/dev` wire types) is all this needs.
                return try JSONDecoder().decode(SkillsPayload.self, from: result.body)
            } catch {
                throw ClientError.unexpectedStatus(
                    method: "GET", path: constants.skillsPath, status: result.status,
                    body: "could not decode the skills payload: \(error)"
                )
            }
        case 401:
            throw ClientError.unauthorised(path: constants.skillsPath)
        default:
            throw ClientError.unexpectedStatus(
                method: "GET", path: constants.skillsPath, status: result.status,
                body: String(decoding: result.body.prefix(1024), as: UTF8.self)
            )
        }
    }

    /// `POST /dev/fights/replay` — runs `FightEngine.run` over `request`'s
    /// input and play list on the server and returns its log and
    /// fingerprint. Never a kill, grant or drop override; see
    /// `QADevRoutes.mount`'s own documentation for what the route
    /// deliberately does not do.
    public func replayFight(_ request: QAFightReplayRequest) async throws -> QAFightReplayPayload {
        let body = try QADevJSON.encoder().encode(request)
        let result = try await perform(
            method: .POST, path: constants.fightReplayPath, authorization: webhookSecret, body: body
        )

        switch result.status {
        case 200:
            do {
                return try QADevJSON.decoder().decode(QAFightReplayPayload.self, from: result.body)
            } catch {
                throw ClientError.unexpectedStatus(
                    method: "POST", path: constants.fightReplayPath, status: result.status,
                    body: "could not decode the replay payload: \(error)"
                )
            }
        case 401:
            throw ClientError.unauthorised(path: constants.fightReplayPath)
        default:
            // 400 (an unfinished play list, or a body that does not decode
            // as `QAFightReplayRequest`) and 413 (a body over the route's
            // limit) both reach here, alongside any other status this
            // client does not otherwise recognise — mapped into
            // `.unexpectedStatus`, the client's existing family for exactly
            // this, rather than a fight-specific case of their own.
            throw ClientError.unexpectedStatus(
                method: "POST", path: constants.fightReplayPath, status: result.status,
                body: String(decoding: result.body.prefix(1024), as: UTF8.self)
            )
        }
    }

    // MARK: - Clock transport

    public func replayProjection(_ request: QAProjectionReplayRequest) async throws -> ProjectionRunPayload {
        try await progressionRequest(request, path: constants.projectionReplayPath)
    }

    public func reviseWorkout(_ request: QAProjectionRevisionRequest) async throws -> QAProjectionRevisionPayload {
        try await progressionRequest(request, path: constants.projectionRevisionPath)
    }

    public func recordBodyMass(_ request: BodyMassReadingRequest, appWriteAPIKey: String) async throws -> BodyMassReceiptPayload {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let result = try await perform(method: .POST, path: constants.bodyMassPath,
            authorization: appWriteAPIKey, body: encoder.encode(request))
        guard result.status == 200 else {
            throw statusError(method: .POST, path: constants.bodyMassPath, status: result.status, body: result.body)
        }
        do {
            // This is a production route: dates use the normal numeric codec,
            // independent of the ISO8601-only /dev routes.
            let receipt = try JSONDecoder().decode(BodyMassReceiptPayload.self, from: result.body)
            guard receipt.schemaVersion == 1, receipt.projectionRunID > 0,
                  receipt.readingID == request.readingID, receipt.kilograms == request.kilograms,
                  receipt.measuredAt == request.measuredAt, receipt.source == request.source,
                  receipt.state.schemaVersion == 1, receipt.state.windowDays == BodyMass.windowDays,
                  receipt.state.averageKilograms.isFinite, receipt.state.averageKilograms > 0,
                  BodyMass.isRepresentable(receipt.state.asOf), !(receipt.duplicate && receipt.replayed) else {
                throw BodyMassValidationError.invalidServerTime
            }
            return receipt
        } catch {
            throw ClientError.unexpectedStatus(method: "POST", path: constants.bodyMassPath,
                status: result.status, body: "invalid body-mass audit receipt; reuse the printed ID and date when retrying")
        }
    }

    private func progressionRequest<Input: Encodable, Output: Decodable>(
        _ input: Input, path: String
    ) async throws -> Output {
        let result = try await perform(method: .POST, path: path, authorization: webhookSecret,
            body: QADevJSON.encoder().encode(input))
        guard result.status == 200 else {
            throw statusError(method: .POST, path: path, status: result.status, body: result.body)
        }
        do { return try QADevJSON.decoder().decode(Output.self, from: result.body) }
        catch {
            throw ClientError.unexpectedStatus(method: "POST", path: path, status: result.status,
                body: "invalid progression audit receipt")
        }
    }

    /// Performs the request and hands the raw status and body to
    /// `QAClockCommandOutcome.interpret` — the pure, unit-tested mapping —
    /// rather than interpreting the status itself. This function's only job
    /// is the round trip.
    private func clockOutcome(method: HTTPMethod, path: String, body: Data?) async throws -> QAClockCommandOutcome {
        let result = try await perform(method: method, path: path, authorization: webhookSecret, body: body)
        return QAClockCommandOutcome.interpret(
            method: method.rawValue, path: path, status: result.status, body: result.body
        )
    }

    /// `.succeeded` becomes the plain payload every clock method's public
    /// signature promises; every other case is thrown, wrapped in
    /// `.clockOutcome`, so `ClockCommands` can pattern-match on exactly
    /// what happened.
    private func unwrapSucceeded(_ outcome: QAClockCommandOutcome) throws -> QAClockPayload {
        guard case .succeeded(let payload) = outcome else {
            throw ClientError.clockOutcome(outcome)
        }
        return payload
    }

    // MARK: - Shared transport

    private func statusError(method: HTTPMethod, path: String, status: UInt, body: Data) -> ClientError {
        guard status != 401 else {
            return ClientError.unauthorised(path: path)
        }
        return ClientError.unexpectedStatus(
            method: method.rawValue, path: path, status: status,
            body: String(decoding: body.prefix(1024), as: UTF8.self)
        )
    }

    private func perform(
        method: HTTPMethod,
        path: String,
        authorization: String?,
        body: Data?
    ) async throws -> (status: UInt, body: Data) {
        let url = settings.serverURL + path
        var request = HTTPClientRequest(url: url)
        request.method = method
        if let authorization {
            request.headers.add(name: "authorization", value: authorization)
        }
        if let body {
            request.headers.add(name: "content-type", value: "application/json")
            request.body = .bytes(ByteBuffer(data: body))
        }

        // `ClientError.unreachable`'s `url` is `settings.serverURL` — the
        // base URL this task's brief pins in its exact expected text
        // (`https://localhost:8443`, no path) — not this request's full
        // `url`. Every command talks to the same one server, so naming the
        // request path here would vary the printed message by which
        // sub-command happened to fail first, when the actual fact worth
        // reporting is "this server, at this base URL, is not answering".
        let response: HTTPClientResponse
        do {
            response = try await httpClient.execute(request, timeout: .seconds(constants.requestTimeoutSeconds))
        } catch {
            throw ClientError.unreachable(url: settings.serverURL, underlying: String(describing: error))
        }

        let buffer: ByteBuffer
        do {
            buffer = try await response.body.collect(upTo: constants.maximumResponseBytes)
        } catch {
            throw ClientError.unreachable(url: settings.serverURL, underlying: String(describing: error))
        }

        return (response.status.code, Data(buffer.readableBytesView))
    }
}

/// `POST <webhookPath>`'s request body — the simplest of the three shapes
/// `WebhookPayload.decode` accepts (`Sources/IronroadServer/WebhookPayload.swift`):
/// `{"workoutId": "..."}`.
private struct QAWebhookFireRequest: Encodable {
    let workoutId: String
}
