import Foundation
import IronroadCore

/// A server-free XP Forecast for review and screen captures:
/// `--ironroad-xp-forecast-demo` (or `=start`, `=mid`, `=done`, `=missed`, `=repeat`)
/// serves the payloads in `DemoFixtures/<scenario>/`, which
/// `XPForecastDemoFixtureTests` computes with the real engine and server
/// service. Debug builds only; saving a plan answers as the server would but
/// keeps nothing but an Update, except in `repeat`: once a plan is saved there
/// it serves `repeat-planned`, the same history with the recorded swim planned
/// for Wednesday evening, as the server would after Add.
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

    /// Whether something has been saved yet: `repeat`'s plan, or an Update.
    private final class Saved: @unchecked Sendable {
        private let lock = NSLock()
        private var isMarked = false
        func mark() { lock.withLock { isMarked = true } }
        var isDone: Bool { lock.withLock { isMarked } }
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

    static var isEnabled: Bool {
        #if DEBUG
        if ChooserBoards.isOn { return true }
        #endif
        return scenario() != nil
    }

    /// With this too, every change to the plan is answered as a server in
    /// trouble would answer it.
    static let refusalArgument = "--ironroad-xp-forecast-refuses-changes"

    /// `--ironroad-xp-forecast-changed-routine=plan-03`: the routine of that
    /// session has changed in Hevy since it was planned, until Update takes
    /// the changes in.
    static let changedRoutineArgument = "--ironroad-xp-forecast-changed-routine"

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
        #if DEBUG
        if let week = ChooserBoards.makeWeek() { return week }
        #endif
        guard let name = scenario(), let instant = scenarios[name],
              let now = ISO8601DateFormatter().date(from: instant) else { return nil }
        // A fresh demo every launch: the block starts closed and the reveal
        // has not been seen, though its plan was made here.
        UserDefaults.standard.removePersistentDomain(forName: "xp-forecast-demo")
        let defaults = UserDefaults(suiteName: "xp-forecast-demo") ?? .standard
        defaults.set(true, forKey: XPForecastPhoneStore.hasPlannedKey(scope: connection.scope))
        let store = XPForecastPhoneStore(
            timeZone: TimeZone(identifier: "Europe/London")!, defaults: defaults,
            now: { now },
            makeClient: { connection in
                SkillsAPIClient(baseURL: connection.baseURL, readKey: connection.readKey, appWriteKey: connection.writeKey,
                                transport: { try respond(to: $0, scenario: name) })
            })
        store.configure(connection)
        return store
    }

    private static let saved = Saved(), updated = Saved()

    /// The fixture's plans, but for the one whose routine has changed.
    private static func savedPlans(_ data: Data) throws -> [XPForecastPlanPayload] {
        let changed = ProcessInfo.processInfo.arguments.first { $0.hasPrefix(changedRoutineArgument + "=") }
            .map { String($0.dropFirst(changedRoutineArgument.count + 1)) }
        return try APIJSONCoding.decode(XPForecastPlanListPayload.self, from: data).plans.map { plan in
            guard plan.id == changed, !updated.isDone else { return plan }
            return XPForecastPlanPayload(
                id: plan.id, routineID: plan.routineID, routineTitle: plan.routineTitle, folderTitle: plan.folderTitle,
                sourceRevision: plan.sourceRevision, plannedAt: plan.plannedAt, timeZone: plan.timeZone, day: plan.day,
                overrides: plan.overrides, source: .newerAvailable, createdAt: plan.createdAt, updatedAt: plan.updatedAt,
                kind: plan.kind, sourceDate: plan.sourceDate)
        }
    }

    private static func respond(to request: URLRequest, scenario: String) throws -> (Data, URLResponse) {
        guard let url = request.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw URLError(.badURL)
        }
        let parts = components.path.split(separator: "/").map(String.init)
        let query = Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { first, _ in first }
        let method = request.httpMethod ?? "GET"
        let folder = switch scenario {
        case "repeat" where saved.isDone: "repeat-planned"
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
            return file("forecast-\(query["from"] ?? "")").map { reply(200, $0) } ?? reply(404)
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
            guard let data = file("plans") else { return reply(404) }
            return reply(200, try APIJSONCoding.encode(XPForecastPlanListPayload(plans: try savedPlans(data))))
        }
        if method == "GET", path == "forecast/past-sessions" {
            return file("past-sessions").map { reply(200, $0) } ?? reply(404)
        }
        if method == "GET", parts.count == 3, parts[0] == "forecast", parts[1] == "past-sessions" {
            let name = "past-session-" + parts[2].replacingOccurrences(of: ":", with: "_")
            return file(name).map { reply(200, $0) } ?? reply(404)
        }
        if (method == "POST" && path == "forecast/plans") || (method == "PUT" && parts.count == 3 && parts[1] == "plans") {
            // Answers with a saved plan's shape; the demo keeps nothing (but
            // `repeat` moves on to its planned state, and Update is kept).
            if scenario == "repeat", method == "POST" {
                saved.mark()
                guard let data = Bundle.main.url(forResource: "plans", withExtension: "json",
                                                 subdirectory: "DemoFixtures/repeat-planned").flatMap({ try? Data(contentsOf: $0) }),
                      let list = try? APIJSONCoding.decode(XPForecastPlanListPayload.self, from: data),
                      let first = list.plans.first else { return reply(404) }
                return reply(201, try APIJSONCoding.encode(first))
            }
            let change = try? APIJSONCoding.decode(XPForecastPlanUpdateRequest.self, from: request.httpBody ?? Data())
            if method == "PUT", change?.refreshSource == true { updated.mark() }
            guard let plans = try file("plans").map(savedPlans),
                  let plan = plans.first(where: { $0.id == parts.last }) ?? plans.first else { return reply(404) }
            return reply(method == "POST" ? 201 : 200, try APIJSONCoding.encode(plan))
        }
        if method == "DELETE", parts.count == 3, parts[1] == "plans" {
            return reply(204)
        }
        return reply(404)
    }
}
