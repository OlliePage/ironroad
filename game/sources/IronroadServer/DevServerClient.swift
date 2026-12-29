import Foundation
import HevyKit
import Logging

/// Speaks the two calls that put a workout into the dev server: stash
/// the workout body, then fire the same webhook route Hevy fires on
/// production. The dev server's `fetchWorkout` reads the stash instead
/// of Hevy, so the workout then travels the real webhook, the real scorer and
/// the real ledger — a new *source* of workouts, never a new way to invent
/// one (`docs/superpowers/specs/2026-09-06-dev-server-design.md`).
///
/// **Transport is injected, not owned.** `IronroadServer` deliberately has no
/// HTTP client dependency: the executable that composes production already
/// has one, and passing it in keeps this testable without a socket. The same
/// reason `ScoringWorkoutProcessor` takes a `fetchWorkout` closure.
///
/// **Nothing here can fail an ingest.** `forward` returns Void and catches
/// everything, matching `DevForwarding`'s contract. A refused stash, a
/// timeout, a 500, a DNS failure and a wrong key are all one outcome: a log
/// line, and production carries on exactly as if no dev server existed. That
/// line names the kind of an error and never its text, because an HTTP
/// client's errors can repeat a header, and the key is in one.
public struct DevServerClient: DevForwarding {

    /// One outbound call. A value rather than a live request object so a test
    /// can assert on exactly what would go over the wire.
    public struct Request: Sendable, Equatable {
        public enum Method: String, Sendable, Equatable {
            case post = "POST"
            case put = "PUT"
        }

        public let method: Method
        public let url: URL
        /// Sent verbatim as `Authorization`. The dev server compares it
        /// in constant time against its own webhook secret, the same check
        /// production applies to Hevy's deliveries.
        public let authorization: String
        public let contentType: String
        public let body: Data

        public init(
            method: Method,
            url: URL,
            authorization: String,
            contentType: String = "application/json",
            body: Data
        ) {
            self.method = method
            self.url = url
            self.authorization = authorization
            self.contentType = contentType
            self.body = body
        }
    }

    /// Performs one request and answers its HTTP status. Anything that stops
    /// a status coming back — a timeout, a refused connection, TLS — throws,
    /// and is treated identically to a bad status.
    public typealias Transport = @Sendable (Request) async throws -> Int

    /// Supplies the workout to forward.
    ///
    /// This must be the workout production has **already fetched** while
    /// scoring, not a second call to Hevy. A second call would spend Hevy's
    /// rate limit on the least important thing production does, and could
    /// return a different workout than the one that was scored.
    /// `ServerComposition` takes it from the `WorkoutHandOff`.
    public typealias WorkoutSource = @Sendable (String) async throws -> HevyWorkout

    /// For both calls together. The dev server answers before it scores, so
    /// one that works needs far less than a second. It is also the longest
    /// that one which never answers can hold up a shutdown, which waits for
    /// what runs in the background and has 300 seconds (`fly.toml`).
    public static let timeLimitSeconds: Int64 = 10

    private struct NoAnswerInTime: Error {}
    private struct Refusal: Error {
        let step: String, status: Int
    }

    private let configuration: DevServerConfiguration
    private let webhookPath: String
    private let transport: Transport
    private let workoutSource: WorkoutSource
    private let timeLimit: Duration
    private let logger: Logger

    public init(
        configuration: DevServerConfiguration,
        webhookPath: String,
        transport: @escaping Transport,
        workoutSource: @escaping WorkoutSource,
        timeLimit: Duration = .seconds(timeLimitSeconds),
        logger: Logger = Logger(label: "ironroad.dev")
    ) {
        self.configuration = configuration
        self.webhookPath = webhookPath
        self.transport = transport
        self.workoutSource = workoutSource
        self.timeLimit = timeLimit
        self.logger = logger
    }

    /// `POST <devPathPrefix>/hevy/workouts` — the route that writes a
    /// workout into the dev server's fixture stash.
    public func stashRequest(for workout: HevyWorkout) throws -> Request {
        Request(
            method: .post,
            url: url(joining: configuration.devPathPrefix, "hevy", "workouts"),
            authorization: configuration.devKey,
            body: try Self.encoder().encode(workout)
        )
    }

    /// `POST <webhookPath>` with `{"workoutId": "..."}` — the same route and
    /// the same body shape Hevy delivers to production.
    public func webhookRequest(for workoutID: String) throws -> Request {
        Request(
            method: .post,
            url: url(joining: webhookPath),
            authorization: configuration.devKey,
            body: try Self.encoder().encode(WebhookFire(workoutId: workoutID))
        )
    }

    public func forward(workoutID: String) async {
        do {
            let workout = try await workoutSource(workoutID)
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await send(workout, workoutID: workoutID) }
                group.addTask {
                    try await Task.sleep(for: timeLimit)
                    throw NoAnswerInTime()
                }
                try await group.next()
                group.cancelAll()
            }
            logger.info("Forwarded a workout to the dev server", metadata: [
                "workoutID": .string(workoutID)
            ])
        } catch is WorkoutHandOff.NotHeld {
            logger.info("Nothing to forward to the dev server: the workout is not held", metadata: [
                "workoutID": .string(workoutID)
            ])
        } catch let refusal as Refusal {
            log(workoutID: workoutID, step: refusal.step, detail: "status \(refusal.status)")
        } catch {
            // Deliberately the same outcome as a bad status. Production has
            // already written the XP; there is nothing here worth escalating
            // and nothing to retry into.
            log(workoutID: workoutID, step: "forward", detail: String(reflecting: type(of: error)))
        }
    }

    private func send(_ workout: HevyWorkout, workoutID: String) async throws {
        let stashed = try await transport(stashRequest(for: workout))
        guard Self.isSuccess(stashed) else { throw Refusal(step: "stash", status: stashed) }

        // Only after the body is on the other side: firing the webhook
        // first would make the dev server look up a workout that is
        // not there yet and record a failed ingest of its own.
        let fired = try await transport(webhookRequest(for: workoutID))
        guard Self.isSuccess(fired) else { throw Refusal(step: "webhook", status: fired) }
    }

    private func log(workoutID: String, step: String, detail: String) {
        logger.warning("Could not forward a workout to the dev server", metadata: [
            "workoutID": .string(workoutID),
            "step": .string(step),
            "detail": .string(detail)
        ])
    }

    static func isSuccess(_ status: Int) -> Bool {
        (200..<300).contains(status)
    }

    /// Joins path segments onto the configured base without the two mistakes
    /// a bare string concatenation makes: a doubled slash when the base ends
    /// in one, and a missing slash when it does not.
    private func url(joining segments: String...) -> URL {
        var result = configuration.baseURL
        for segment in segments {
            for component in segment.split(separator: "/") where !component.isEmpty {
                result.appendPathComponent(String(component))
            }
        }
        return result
    }

    /// `.sortedKeys` so a request body is byte-stable and a test can compare
    /// it. The dev server decodes with a plain `JSONDecoder`, matching
    /// `FixtureCodec`, so no key or date strategy may be set here.
    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    /// The simplest of the shapes `WebhookPayload.decode` accepts.
    private struct WebhookFire: Encodable {
        let workoutId: String
    }
}
