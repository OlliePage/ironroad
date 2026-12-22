import Foundation
import IronroadCore

/// A server-free XP Forecast for review and screen captures:
/// `--ironroad-xp-forecast-demo` (or `=start`, `=mid`, `=done`, `=missed`, `=repeat`)
/// serves the payloads in `DemoFixtures/<scenario>/`, which
/// `XPForecastDemoFixtureTests` computes with the real engine and server
/// service. Debug builds only; saving a plan answers as the server would but
/// keeps nothing, except in `repeat`: once a plan is saved there it serves
/// `repeat-planned`, the same history with the recorded swim planned for
/// Wednesday evening, as the server would after Add. A plan that is removed
/// leaves the forecast, whose totals stay as they were.
enum XPForecastDemo {
    static let launchArgument = "--ironroad-xp-forecast-demo"
    static let connection = XPForecastPhoneStore.Connection(
        baseURL: URL(string: "https://xp-forecast-demo.invalid")!, readKey: "demo", writeKey: "demo",
        scope: "xp-forecast-demo")

    /// Wednesday 7 October 2026 with nothing planned, Monday 5 before
    /// training, Wednesday 7 with Monday and Tuesday done, the same week read
    /// on Tuesday evening, Friday 9 with Thursday missed, and Wednesday 7 with
    /// a swim recorded on Saturday 3.
    private static let scenarios: [String: String] = [
        "new": "2026-10-07T08:00:00Z",
        "start": "2026-10-05T06:00:00Z",
        "mid": "2026-10-07T08:00:00Z",
        "done": "2026-10-06T19:00:00Z",
        "missed": "2026-10-09T08:00:00Z",
        "repeat": "2026-10-07T08:00:00Z"
    ]

    /// Whether `repeat` has saved its plan yet, and which plans were removed.
    private final class Saved: @unchecked Sendable {
        private let lock = NSLock()
        private var planned = false
        private var removed: Set<String> = []
        func mark() { lock.withLock { planned = true } }
        var isPlanned: Bool { lock.withLock { planned } }
        func remove(_ planID: String) { _ = lock.withLock { removed.insert(planID) } }
        func isRemoved(_ planID: String) -> Bool { lock.withLock { removed.contains(planID) } }
    }

    static func scenario(arguments: [String] = ProcessInfo.processInfo.arguments) -> String? {
        #if DEBUG
        guard let argument = arguments.first(where: { $0.hasPrefix(launchArgument) }) else { return nil }
        let name = argument.split(separator: "=").dropFirst().first.map(String.init) ?? "start"
        return scenarios[name] == nil ? "start" : name
        #else
        return nil
        #endif
    }

    static var isEnabled: Bool { scenario() != nil }

    /// With this too, every change to the plan is answered as a server in
    /// trouble would answer it.
    static let refusalArgument = "--ironroad-xp-forecast-refuses-changes"

    static let nudgeArgument = "--ironroad-xp-forecast-nudge"

    /// `--ironroad-xp-forecast-nudge=trainingDay:2026-10-05:plan-01` acts as
    /// if that planner nudge had just been tapped, so captures can show where
    /// each one lands without driving the system banner. Debug builds only.
    static func tappedNudge(arguments: [String] = ProcessInfo.processInfo.arguments) -> XPForecastNudgePushPayload? {
        #if DEBUG
        guard let argument = arguments.first(where: { $0.hasPrefix(nudgeArgument + "=") }) else { return nil }
        let parts = argument.dropFirst(nudgeArgument.count + 1).split(separator: ":").map(String.init)
        guard parts.count >= 2, let kind = XPForecastNudgeKind(rawValue: parts[0]) else { return nil }
        return XPForecastNudgePushPayload(nudge: kind, day: parts[1], planID: parts.count > 2 ? parts[2] : nil)
        #else
        return nil
        #endif
    }

    @MainActor
    static func makeStore() -> XPForecastPhoneStore? {
        guard let name = scenario(), let instant = scenarios[name],
              let now = ISO8601DateFormatter().date(from: instant) else { return nil }
        // A fresh demo every launch: the block starts closed and the reveal
        // has not been seen.
        UserDefaults.standard.removePersistentDomain(forName: "xp-forecast-demo")
        let store = XPForecastPhoneStore(
            timeZone: TimeZone(identifier: "Europe/London")!, defaults: UserDefaults(suiteName: "xp-forecast-demo") ?? .standard,
            now: { now },
            makeClient: { connection in
                SkillsAPIClient(baseURL: connection.baseURL, readKey: connection.readKey, appWriteKey: connection.writeKey,
                                transport: { try respond(to: $0, scenario: name) })
            })
        store.configure(connection)
        return store
    }

    private static let saved = Saved()

    private static func respond(to request: URLRequest, scenario: String) throws -> (Data, URLResponse) {
        guard let url = request.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw URLError(.badURL)
        }
        let parts = components.path.split(separator: "/").map(String.init)
        let query = Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { first, _ in first }
        let method = request.httpMethod ?? "GET"
        let folder = switch scenario {
        case "repeat" where saved.isPlanned: "repeat-planned"
        case "done": "mid"
        default: scenario
        }
        func file(_ name: String) -> Data? {
            Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "DemoFixtures/\(folder)")
                .flatMap { try? Data(contentsOf: $0) }
        }
        func reply(_ status: Int, _ data: Data = Data()) -> (Data, URLResponse) {
            (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        let path = parts.joined(separator: "/")
        if method != "GET", path != "forecast/routines/refresh", ProcessInfo.processInfo.arguments.contains(refusalArgument) {
            return reply(500)
        }
        if method == "GET", path == "forecast" {
            return try file("forecast-\(query["from"] ?? "")").map { reply(200, try withoutRemoved($0)) } ?? reply(404)
        }
        if path == "forecast/routines" || path == "forecast/routines/refresh" {
            return file("routines").map { reply(200, $0) } ?? reply(404)
        }
        if method == "GET", parts.count == 3, parts[0] == "forecast", parts[1] == "routines" {
            return file("routine-\(parts[2])").map { reply(200, $0) } ?? reply(404)
        }
        if method == "GET", parts.count == 4, parts[0] == "forecast", parts[1] == "plans", parts[3] == "routine" {
            return file("plan-routine-\(parts[2])").map { reply(200, $0) } ?? reply(404)
        }
        if method == "GET", path == "forecast/plans" {
            return file("plans").map { reply(200, $0) } ?? reply(404)
        }
        if method == "GET", path == "forecast/past-sessions" {
            return file("past-sessions").map { reply(200, $0) } ?? reply(404)
        }
        if method == "GET", parts.count == 3, parts[0] == "forecast", parts[1] == "past-sessions" {
            let name = "past-session-" + parts[2].replacingOccurrences(of: ":", with: "_")
            return file(name).map { reply(200, $0) } ?? reply(404)
        }
        if (method == "POST" && path == "forecast/plans") || (method == "PUT" && parts.count == 3 && parts[1] == "plans") {
            // Answers with a saved plan's shape; the demo keeps nothing
            // (`repeat` moves on to its planned state).
            if scenario == "repeat", method == "POST" {
                saved.mark()
                guard let data = Bundle.main.url(forResource: "plans", withExtension: "json",
                                                 subdirectory: "DemoFixtures/repeat-planned").flatMap({ try? Data(contentsOf: $0) }),
                      let list = try? APIJSONCoding.decode(XPForecastPlanListPayload.self, from: data),
                      let first = list.plans.first else { return reply(404) }
                return reply(201, try APIJSONCoding.encode(first))
            }
            guard let data = file("plans"),
                  let list = try? APIJSONCoding.decode(XPForecastPlanListPayload.self, from: data),
                  let first = list.plans.first else { return reply(404) }
            return reply(method == "POST" ? 201 : 200, try APIJSONCoding.encode(first))
        }
        if method == "DELETE", parts.count == 3, parts[1] == "plans" {
            saved.remove(parts[2])
            return reply(204)
        }
        return reply(404)
    }

    private static func withoutRemoved(_ data: Data) throws -> Data {
        guard var forecast = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sessions = forecast["sessions"] as? [[String: Any]] else { return data }
        let left = sessions.filter { !(($0["planID"] as? String).map(saved.isRemoved) ?? false) }
        guard left.count < sessions.count else { return data }
        forecast["sessions"] = left
        return try JSONSerialization.data(withJSONObject: forecast)
    }
}
