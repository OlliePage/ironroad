import Foundation
import HevyKit
import Logging

/// Hands a copy of a scored workout to the dev server, so a second world
/// exists that Ollie is free to break
/// (`docs/superpowers/specs/2026-09-06-dev-server-design.md`).
///
/// **This is the least important thing production does, and it must behave
/// like it.** Hevy allows five seconds to acknowledge a delivery, and the
/// append-only ledger cannot be rewritten if a workout is lost. So a forward
/// happens only after the scoring transaction has committed, is scheduled on
/// the background runner rather than awaited inline, and swallows every
/// failure. A dev server that is slow, unreachable, misconfigured or on
/// fire must be indistinguishable, from production's side, from one that
/// worked.
///
/// The dev server never calls Hevy — it holds no key and the build fails
/// if its code names Hevy's address — so production sends the workout it has
/// already fetched rather than an id the other end could not resolve.
public protocol DevForwarding: Sendable {
    /// Called after a workout has been scored and its ledger row completed.
    /// Never throws: there is no failure here worth telling ingest about.
    func forward(workoutID: String) async
}

/// The forwarder used when no dev server is configured. Production runs
/// with this unless `DEV_SERVER_URL` and its key are both set, so the
/// forwarding path is off by default and costs a function call.
public struct NoDevServer: DevForwarding {
    public init() {}
    public func forward(workoutID: String) async {}
}

/// Where the dev server is and how to talk to it. Both values are
/// required together: a URL without a key would post a workout to an
/// unauthenticated endpoint, and a key without a URL is dead configuration.
public struct DevServerConfiguration: Sendable, Equatable {
    public let baseURL: URL
    public let devKey: String
    /// The prefix the dev server mounts its dev routes under. Matches
    /// `QADevRoutes.Constants.pathPrefix`, which is configurable there, so it
    /// is configurable here rather than assumed.
    public let devPathPrefix: String
    /// The dev server's own, which nobody has moved. Not this server's
    /// `HEVY_WEBHOOK_PATH`, which can be moved without it.
    static let webhookPath = "/webhooks/hevy"

    public init(baseURL: URL, devKey: String, devPathPrefix: String = "/dev") {
        self.baseURL = baseURL
        self.devKey = devKey
        self.devPathPrefix = devPathPrefix
    }

    /// Reads the pair from the environment, returning nil unless both are
    /// present and the address is a complete HTTPS one. A dev server reached
    /// over plain HTTP would carry a workout and a credential in clear text.
    public static func fromEnvironment(
        _ environment: [String: String]
    ) -> DevServerConfiguration? {
        let value = { (name: String) in environment[name]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        let key = value("DEV_SERVER_KEY"), prefix = value("DEV_SERVER_PREFIX")
        guard let url = ServerConfiguration.httpsAddress(value("DEV_SERVER_URL")),
              // Nothing but an address: what stands before an `@` or after a `?` is where keys get pasted by mistake.
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              !key.isEmpty, !key.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }
        return DevServerConfiguration(baseURL: url, devKey: key, devPathPrefix: prefix.isEmpty ? "/dev" : prefix)
    }

    /// What the server starts with. Log-only, never a boot refusal, like
    /// `ServerConfiguration.healthHeartbeatURL`: half a pair, or a mangled
    /// one, forwards nothing and says so once, without either value.
    public static func atBoot(
        _ environment: [String: String] = ProcessInfo.processInfo.environment,
        logger: Logger
    ) -> DevServerConfiguration? {
        let isAsked = ["DEV_SERVER_URL", "DEV_SERVER_KEY"].contains {
            environment[$0]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        }
        guard isAsked else { return nil }
        guard let configuration = fromEnvironment(environment) else {
            logger.warning("DEV_SERVER_URL must be a complete https address and DEV_SERVER_KEY must be set with it, so no workout is copied to the dev server")
            return nil
        }
        logger.info("Each of the owner's workouts from Hevy is copied to the dev server once it is scored")
        return configuration
    }
}

/// A dev server and the way to reach it. Only `ironroad-server` makes one, so
/// the dev server itself never forwards.
public struct DevServer: Sendable {
    public let configuration: DevServerConfiguration
    public let transport: DevServerClient.Transport

    public init(configuration: DevServerConfiguration, transport: @escaping DevServerClient.Transport) {
        self.configuration = configuration
        self.transport = transport
    }
}

/// The workouts that are being scored, as Hevy sent them, so that a forward
/// needs no second call to Hevy. There is none of this without a dev server.
///
/// It wraps only the fetch that scoring uses. The two importers read Hevy as
/// well, to find out what there is, and hand each new ID to the same ingest,
/// which fetches it once more to score it: that is the body which counts. A
/// changed workout is scored again through the same fetch, but not through the
/// ingest, so nothing would ever take it: only what `begin` named is kept.
actor WorkoutHandOff {
    typealias Fetch = @Sendable (String) async throws -> HevyWorkout

    /// The body is not here: a ledger row was repaired after a crash, the
    /// workout was left out of scoring, or there were too many.
    struct NotHeld: Error {}

    /// One is held for the moment between its score and its forward. They only
    /// add up while the ledger cannot say that a workout is done.
    static let limit = 16

    private var scoring: Set<String> = []
    /// The oldest first.
    private var held: [(id: String, workout: HevyWorkout)] = []

    var count: Int { held.count }

    nonisolated func keeping(_ fetch: @escaping Fetch) -> Fetch {
        { workoutID in
            let workout = try await fetch(workoutID)
            await self.keep(workout, for: workoutID)
            return workout
        }
    }

    func begin(_ workoutID: String) {
        drop(workoutID)
        scoring.insert(workoutID)
    }

    func end(_ workoutID: String) { scoring.remove(workoutID) }

    func drop(_ workoutID: String) {
        scoring.remove(workoutID)
        held.removeAll { $0.id == workoutID }
    }

    /// Once: whoever takes it has the only one.
    func take(_ workoutID: String) throws -> HevyWorkout {
        guard let index = held.firstIndex(where: { $0.id == workoutID }) else { throw NotHeld() }
        return held.remove(at: index).workout
    }

    private func keep(_ workout: HevyWorkout, for workoutID: String) {
        guard scoring.contains(workoutID) else { return }
        // A second try at scoring fetches again, and scores the newer.
        held.removeAll { $0.id == workoutID }
        held.append((workoutID, workout))
        if held.count > Self.limit { held.removeFirst() }
    }
}

/// Keeps a workout for its forward only if it was scored.
struct HandingOffProcessor: WorkoutProcessor {
    let processor: any WorkoutProcessor
    let handOff: WorkoutHandOff

    func process(workoutID: String) async throws {
        await handOff.begin(workoutID)
        do {
            try await processor.process(workoutID: workoutID)
        } catch {
            await handOff.drop(workoutID)
            throw error
        }
        await handOff.end(workoutID)
    }
}
