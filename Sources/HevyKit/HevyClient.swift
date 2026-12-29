import AsyncHTTPClient
import Foundation
import NIOCore
import NIOHTTP1

/// Client for the Hevy public API.
///
/// Server-side only. The server holds the API key so it never reaches the
/// device — that is half the reason the ingest path is server-side at all.
///
/// Webhook *subscription* management is deliberately absent. The official API
/// documents 22 operations and none of them are webhook endpoints; the
/// community tools that create subscriptions programmatically are hitting an
/// undocumented path. Register the receiver URL once at
/// `hevy.com/settings?developer` instead. Guessing an undocumented endpoint
/// would be exactly the kind of silent assumption this codebase avoids.
public actor HevyClient {

    public struct Configuration: Sendable {
        public var baseURL: String
        public var maxAttempts: Int
        public var baseRetryDelay: Duration
        public var requestTimeout: Duration
        /// How long after the first try another may still begin, where a player
        /// is watching for the answer. Never a limit on a try already under way.
        public var patience: Duration
        /// Whether a "too many requests" is waited out here and tried again. Off,
        /// it is thrown at once, for a caller that leaves the account alone
        /// until Hevy's time is up.
        public var waitsWhenBusy: Bool

        /// Attempts, not retries: 3 means one try and two retries.
        public init(
            baseURL: String = "https://api.hevyapp.com",
            maxAttempts: Int = 3,
            baseRetryDelay: Duration = .milliseconds(500),
            requestTimeout: Duration = .seconds(10),
            patience: Duration = .seconds(3),
            waitsWhenBusy: Bool = true
        ) {
            self.baseURL = baseURL
            self.maxAttempts = maxAttempts
            self.baseRetryDelay = baseRetryDelay
            self.requestTimeout = requestTimeout
            self.patience = patience
            self.waitsWhenBusy = waitsWhenBusy
        }

        public static let `default` = Configuration()
    }

    private let apiKey: String
    private let httpClient: HTTPClient
    private let configuration: Configuration
    private let decoder = JSONDecoder()

    public init(
        apiKey: String,
        httpClient: HTTPClient,
        configuration: Configuration = .default
    ) {
        self.apiKey = apiKey
        self.httpClient = httpClient
        self.configuration = configuration
    }

    // MARK: - Workouts

    /// Fetch one workout in full. This is the call a webhook triggers: the
    /// payload carries only the workout ID.
    public func workout(id: String) async throws -> HevyWorkout {
        do {
            return try await get(HevyWorkout.self, path: "/v1/workouts/\(id)")
        } catch HevyError.badRequest(let status, _) where status == 404 {
            throw HevyError.workoutNotFound(id: id)
        }
    }

    /// `pageSize` is capped at 10 by the API. `isAwaited` when a player is
    /// watching for the answer: a try that ran out of time is not made again.
    public func workouts(page: Int = 1, pageSize: Int = 10, isAwaited: Bool = false) async throws -> HevyPage<HevyWorkout> {
        try await get(
            HevyWorkoutsPage.self,
            path: "/v1/workouts",
            query: ["page": "\(page)", "pageSize": "\(min(pageSize, 10))"],
            isAwaited: isAwaited
        ).value
    }

    /// Updates and deletes since a date. The reconciliation fallback for
    /// workouts edited after completion, which may not re-fire the webhook.
    /// The envelope is strict: an unreadable page throws rather than
    /// reading as an empty one.
    public func workoutEvents(
        since: Date,
        page: Int = 1,
        pageSize: Int = 10
    ) async throws -> HevyPage<HevyWorkoutEvent> {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return try await get(
            HevyWorkoutEventsPage.self,
            path: "/v1/workouts/events",
            query: [
                "since": formatter.string(from: since),
                "page": "\(page)",
                "pageSize": "\(min(pageSize, 10))"
            ]
        ).value
    }

    // MARK: - Exercise templates

    /// `pageSize` is capped at 100 here, unlike every other list endpoint.
    public func exerciseTemplates(
        page: Int = 1,
        pageSize: Int = 100
    ) async throws -> HevyPage<HevyExerciseTemplate> {
        try await get(
            HevyPage<HevyExerciseTemplate>.self,
            path: "/v1/exercise_templates",
            query: ["page": "\(page)", "pageSize": "\(min(pageSize, 100))"]
        )
    }

    public func exerciseTemplate(id: String) async throws -> HevyExerciseTemplate {
        try await get(HevyExerciseTemplate.self, path: "/v1/exercise_templates/\(id)")
    }

    /// Every template on the account, walking pagination.
    ///
    /// Fetched wholesale rather than per-exercise because a workout touching
    /// eight exercises would otherwise cost eight round trips inside a webhook
    /// window that must ack in five seconds.
    public func allExerciseTemplates() async throws -> [HevyExerciseTemplate] {
        var all: [HevyExerciseTemplate] = []
        var page = 1
        var pageCount = 1

        repeat {
            let result = try await exerciseTemplates(page: page, pageSize: 100)
            all.append(contentsOf: result.items)
            pageCount = result.pageCount
            page += 1
        } while page <= pageCount

        return all
    }

    // MARK: - Routines

    // The two lists are read only while a player waits for them, and the app
    // stops listening after 15 seconds. So a try that ran out of time is not
    // made again: the player is told, and can press Refresh again.

    /// One page of saved routines. `pageSize` is capped at 10 by the API.
    /// The envelope is strict: an unreadable page throws rather than
    /// reading as an empty one.
    public func routines(page: Int = 1, pageSize: Int = 10) async throws -> HevyPage<HevyRoutine> {
        try await get(
            HevyRoutinesPage.self,
            path: "/v1/routines",
            query: ["page": "\(page)", "pageSize": "\(min(pageSize, 10))"],
            isAwaited: true
        ).value
    }

    public func routine(id: String) async throws -> HevyRoutine {
        try await get(HevyRoutineEnvelope.self, path: "/v1/routines/\(id)").routine
    }

    /// One page of routine folders. `pageSize` is capped at 10 by the API.
    public func routineFolders(page: Int = 1, pageSize: Int = 10) async throws -> HevyPage<HevyRoutineFolder> {
        try await get(
            HevyRoutineFoldersPage.self,
            path: "/v1/routine_folders",
            query: ["page": "\(page)", "pageSize": "\(min(pageSize, 10))"],
            isAwaited: true
        ).value
    }

    public func routineFolder(id: Int) async throws -> HevyRoutineFolder {
        try await get(HevyRoutineFolder.self, path: "/v1/routine_folders/\(id)")
    }

    /// Every routine and folder, every page, or a thrown error. Never a
    /// partial library.
    public func routineLibrary(fetchedAt: Date) async throws -> HevyRoutineLibrary {
        try await HevyRoutineLibrary.fetch(
            fetchedAt: fetchedAt,
            routinesPage: { try await self.routines(page: $0) },
            foldersPage: { try await self.routineFolders(page: $0) }
        )
    }

    // MARK: - Transport

    private func get<T: Decodable & Sendable>(
        _ type: T.Type,
        path: String,
        query: [String: String] = [:],
        isAwaited: Bool = false
    ) async throws -> T {
        var url = configuration.baseURL + path
        if !query.isEmpty {
            let encoded = query
                .sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
                .joined(separator: "&")
            url += "?" + encoded
        }

        var request = HTTPClientRequest(url: url)
        request.method = .GET
        request.headers.add(name: "api-key", value: apiKey)
        request.headers.add(name: "accept", value: "application/json")

        let body = try await executeWithRetry(request, isAwaited: isAwaited)

        do {
            return try decoder.decode(T.self, from: body)
        } catch {
            // Loud: a schema change that silently drops workouts is the one
            // failure this app cannot have.
            throw HevyError.decodingFailed(
                underlying: Self.place(of: error),
                body: String(decoding: body.prefix(2048), as: UTF8.self)
            )
        }
    }

    /// Where in Hevy's answer the trouble was, and none of what was there: this
    /// is logged.
    private static func place(of error: any Error) -> String {
        let kind: String
        let context: DecodingError.Context
        switch error as? DecodingError {
        case .keyNotFound(let key, let found)?: (kind, context) = ("no \(key.stringValue)", found)
        case .valueNotFound(_, let found)?: (kind, context) = ("no value", found)
        case .typeMismatch(_, let found)?: (kind, context) = ("another kind of value", found)
        case .dataCorrupted(let found)?: (kind, context) = ("an unreadable value", found)
        default: return String(describing: type(of: error))
        }
        let path = context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        return path.isEmpty ? kind : "\(kind) at \(path)"
    }

    private func executeWithRetry(_ request: HTTPClientRequest, isAwaited: Bool) async throws -> Data {
        var lastError: HevyError?
        let started = ContinuousClock.now

        for attempt in 1...configuration.maxAttempts {
            do {
                return try await execute(request)
            } catch let error as HevyError {
                lastError = error

                // Auth failures and bad requests are never retried. Retrying
                // an expired key just burns quota while levels stop moving.
                guard error.isRetryable, attempt < configuration.maxAttempts else {
                    throw error
                }
                if case .rateLimited = error, !configuration.waitsWhenBusy { throw error }

                let wait = delay(for: error, attempt: attempt)
                if isAwaited, ContinuousClock.now - started + wait > configuration.patience { throw error }
                try await Task.sleep(for: wait)
            }
        }

        throw lastError ?? HevyError.transport(underlying: "retries exhausted")
    }

    private func delay(for error: HevyError, attempt: Int) -> Duration {
        // Honour Hevy's own advice over our backoff curve where it gives any.
        if case .rateLimited(let retryAfter) = error, let retryAfter {
            return .seconds(Int64(retryAfter.rounded(.up)))
        }
        return configuration.baseRetryDelay * (1 << (attempt - 1))
    }

    private func execute(_ request: HTTPClientRequest) async throws -> Data {
        let response: HTTPClientResponse
        do {
            response = try await httpClient.execute(
                request,
                timeout: .seconds(configuration.requestTimeout.components.seconds)
            )
        } catch {
            throw HevyError.transport(underlying: String(describing: error))
        }

        let buffer: ByteBuffer
        do {
            buffer = try await response.body.collect(upTo: 16 * 1024 * 1024)
        } catch {
            throw HevyError.transport(underlying: String(describing: error))
        }
        let data = Data(buffer.readableBytesView)

        switch response.status.code {
        case 200..<300:
            return data

        case 401, 403:
            throw HevyError.unauthorised(status: response.status.code)

        case 429:
            let retryAfter = response.headers.first(name: "retry-after").flatMap(TimeInterval.init)
            throw HevyError.rateLimited(retryAfter: retryAfter)

        case 500...:
            throw HevyError.serverError(
                status: response.status.code,
                body: String(decoding: data.prefix(1024), as: UTF8.self)
            )

        default:
            throw HevyError.badRequest(
                status: response.status.code,
                body: String(decoding: data.prefix(1024), as: UTF8.self)
            )
        }
    }
}
