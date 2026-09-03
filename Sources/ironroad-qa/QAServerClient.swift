import AsyncHTTPClient
import Foundation
import HevyKit
import HummingbirdTLS
import IronroadCore
import IronroadQA
import NIOCore
import NIOHTTP1

/// Talks to a running `ironroad-qa-server` over HTTPS: the `/dev` routes
/// `QADevRoutes` mounts, and the two production routes the rig also needs
/// (`/health`, `/skills`, and the Hevy webhook path).
///
/// Every method throws `ClientError` rather than a raw `AsyncHTTPClient` or
/// `Decodable` failure, so `ironroad-qa`'s command bodies — this task's
/// `ClockCommands`, and every later task's `capture`/`send`/`push`/`reset` —
/// can pattern-match on a handful of named outcomes instead of inspecting
/// HTTP status codes themselves.
///
/// Two of `QADevRoutes`'s own documented behaviours are load-bearing for how
/// a caller of this type must react, not merely background:
///
/// - `POST /dev/clock/advance` and `POST /dev/clock/set` answer **409** with
///   the *current* clock's own payload when the requested move would go
///   backwards — a refusal, not a fault. Surfaced here as
///   `ClientError.clockRefused`, never as `unexpectedStatus`.
/// - The same two routes answer a **502** carrying the *moved* clock's
///   payload when the move itself succeeded but the expiry sweep that must
///   run at the new instant failed, and a bodyless **503** when the sweep
///   failed before anything moved at all. `advance` is additive and the
///   clock refuses to go backwards, so a caller that cannot tell these two
///   apart and retries a `502` on the assumption "nothing happened" would
///   move the clock a second time with no way to undo it through this API.
///   Both surface here as `ClientError.unexpectedStatus`, but `status`
///   distinguishes them (502 vs 503) and `body` is a synthesised sentence
///   naming what actually happened — never a blanket "the request failed",
///   and never a raw JSON blob a caller would have to re-parse to learn
///   which of the two occurred.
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
        /// body did, most often because the QA server is not running.
        /// `underlying` carries the transport error's own description for a
        /// future `--verbose` flag or a log line; `description` deliberately
        /// does not print it — this task's brief pins the exact user-facing
        /// text for this case, and appending transport detail to it would
        /// break that pinned match for no benefit to an operator who is
        /// about to be told to just start the server.
        case unreachable(url: String, underlying: String)
        /// The server answered, but not with a status this client knows how
        /// to interpret for the request it made. `body` is at most 1024
        /// bytes: either the response's own raw bytes, or — for the clock
        /// routes' documented 502/503, and for a response this client could
        /// not decode at the status it expected — a synthesised sentence
        /// explaining what happened, since a raw `QAClockPayload` JSON blob
        /// alone would not say *why* it is being shown here.
        case unexpectedStatus(method: String, path: String, status: UInt, body: String)
        /// `POST /dev/clock/advance` or `POST /dev/clock/set` refused to
        /// move the clock backwards (409). `current` is the clock's own
        /// state at the moment of refusal; nothing moved.
        case clockRefused(current: QAClockPayload)
        /// 401: the credential this client sent does not match the one the
        /// running server is configured with — `qa.env` and the server have
        /// drifted apart. Never carries either credential.
        case unauthorised(path: String)

        public var description: String {
            switch self {
            case let .unreachable(url, _):
                return "The QA server is not answering at \(url). "
                    + "Start it with: swift run ironroad-qa-server"
            case let .unexpectedStatus(method, path, status, body):
                return "\(method) \(path) returned an unexpected status \(status): \(body)"
            case let .clockRefused(current):
                return "Refused: the QA clock cannot move backwards. It is at "
                    + "\(QAServerClient.formatInstant(current.now)). Only `ironroad-qa reset` goes back."
            case let .unauthorised(path):
                return "The QA server rejected the credentials for \(path) (401). Check that "
                    + "qa.env's HEVY_WEBHOOK_SECRET and READ_API_KEY match the running server's "
                    + "configuration — neither value is ever printed here."
            }
        }
    }

    /// Every constant this client uses, so a caller can retune paths,
    /// timeouts and body-size caps without editing this type. Named
    /// `static` properties with a `.default`, per this rig's own rule
    /// against inlining a constant a second time somewhere it can drift.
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
    public func isReachable() async -> Bool {
        guard let result = try? await perform(method: .GET, path: constants.healthPath, authorization: nil, body: nil)
        else {
            return false
        }
        return result.status == 200
    }

    /// `GET /dev/clock`.
    public func clock() async throws -> QAClockPayload {
        try await clockPayload(method: .GET, path: constants.clockPath, body: nil)
    }

    /// `POST /dev/clock/advance`. See the type's own documentation for what
    /// a 409, 502 or 503 response means and how each is surfaced.
    public func advanceClock(by duration: QADuration) async throws -> QAClockPayload {
        let body = try QADevJSON.encoder().encode(QAClockAdvanceRequest(seconds: duration.seconds))
        return try await clockPayload(method: .POST, path: constants.clockAdvancePath, body: body)
    }

    /// `POST /dev/clock/set`. See the type's own documentation for what a
    /// 409, 502 or 503 response means and how each is surfaced.
    public func setClock(to date: Date) async throws -> QAClockPayload {
        let body = try QADevJSON.encoder().encode(QAClockSetRequest(now: date))
        return try await clockPayload(method: .POST, path: constants.clockSetPath, body: body)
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

    // MARK: - Formatting shared with `ClockCommands`

    /// ISO 8601 without fractional seconds — matching every wire format
    /// this rig prints (`clock`'s own success line, a 409 refusal, and the
    /// 502 diagnostic below), so a printed instant always looks like
    /// `2026-09-05T10:00:00Z`.
    static func formatInstant(_ date: Date) -> String {
        // A fresh formatter per call, not a shared `static let`: matches
        // `QACommandLine.parseISO8601`'s own choice for the identical
        // reason — `ISO8601DateFormatter` is a mutable Foundation class, so
        // a cached instance shared across this struct's `Sendable` value
        // would be a data race under strict concurrency (confirmed by the
        // compiler: sharing one as a static let fails to build).
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// `0` renders as `"0s"` — `QADuration(seconds: 0).description` would
    /// instead render `"0d"` (the largest unit that divides zero exactly),
    /// which reads oddly for "no simulated time has passed at all".
    /// Anything else defers to `QADuration`'s own largest-exact-unit
    /// rendering (`172_800` seconds as `"2d"`, for example).
    static func formatOffset(_ seconds: TimeInterval) -> String {
        guard seconds != 0 else { return "0s" }
        return QADuration(seconds: seconds).description
    }

    // MARK: - Clock transport

    private func clockPayload(method: HTTPMethod, path: String, body: Data?) async throws -> QAClockPayload {
        let result = try await perform(method: method, path: path, authorization: webhookSecret, body: body)

        switch result.status {
        case 200:
            return try decodeClockPayload(result.body, method: method, path: path, status: result.status)
        case 409:
            let current = try decodeClockPayload(result.body, method: method, path: path, status: result.status)
            throw ClientError.clockRefused(current: current)
        case 401:
            throw ClientError.unauthorised(path: path)
        case 502:
            // The clock moved; the sweep at the new instant did not.
            // `QADevRoutes.drainSweep`'s own contract guarantees this body
            // decodes as the *moved* clock's payload — decode it so the
            // diagnostic can say where the clock actually ended up, rather
            // than handing the caller a raw JSON blob to re-parse.
            if let moved = try? QADevJSON.decoder().decode(QAClockPayload.self, from: result.body) {
                throw ClientError.unexpectedStatus(
                    method: method.rawValue, path: path, status: result.status,
                    body: "the clock moved to \(Self.formatInstant(moved.now)) "
                        + "(offset +\(Self.formatOffset(moved.offsetSeconds))) but the expiry sweep "
                        + "failed there. The move was NOT rolled back — do not repeat it. Re-run "
                        + "`clock advance 0s` to retry only the sweep."
                )
            }
            throw ClientError.unexpectedStatus(
                method: method.rawValue, path: path, status: result.status,
                body: String(decoding: result.body.prefix(1024), as: UTF8.self)
            )
        case 503:
            // Nothing moved: the sweep failed before the clock's offset was
            // ever changed. Bodyless by the server's own contract — unlike
            // 502 there is no new clock state to report, so the message
            // says so rather than showing an empty body.
            throw ClientError.unexpectedStatus(
                method: method.rawValue, path: path, status: result.status,
                body: "the QA server's expiry sweep failed before the clock moved. Nothing changed; "
                    + "it is safe to retry."
            )
        default:
            throw ClientError.unexpectedStatus(
                method: method.rawValue, path: path, status: result.status,
                body: String(decoding: result.body.prefix(1024), as: UTF8.self)
            )
        }
    }

    private func decodeClockPayload(
        _ data: Data,
        method: HTTPMethod,
        path: String,
        status: UInt
    ) throws -> QAClockPayload {
        do {
            return try QADevJSON.decoder().decode(QAClockPayload.self, from: data)
        } catch {
            throw ClientError.unexpectedStatus(
                method: method.rawValue, path: path, status: status,
                body: "could not decode the clock payload: \(error)"
            )
        }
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
