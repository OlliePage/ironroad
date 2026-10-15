import Foundation
import IronroadCore
import Testing
@testable import Ironroad

private let london = TimeZone(identifier: "Europe/London")!
// Wednesday 7 October 2026, 09:00 London.
private let fixedNow = ISO8601DateFormatter().date(from: "2026-10-07T08:00:00Z")!

private func standing(_ total: Int) -> XPForecastStandingPayload { .init(power: 35, totalLevel: total, skills: []) }

private func forecast(from: Date, to: Date, total: Int) -> XPForecastPayload {
    let scenario = XPForecastScenarioPayload(end: standing(total), xpEarned: 0, xpEarnedBySkill: [], atrophy: 0,
                                             atrophyBySkill: [], kineticsForged: 0)
    return XPForecastPayload(asOf: fixedNow, from: from, to: to, timeZone: london.identifier, periodStart: standing(total),
                             now: standing(total), rest: scenario, plan: scenario, sessions: [], actualDays: [],
                             nextPower: nil, nextLevellingPlanID: nil, milestone: nil, assumptions: [],
                             kineticsBalance: 0, kineticsRemainderXP: 0)
}

/// Answers `/forecast` with a payload for the requested period, after a
/// delay chosen per period, so a test can make an older request finish last.
private actor ScriptedServer {
    var delays: [String: UInt64] = [:]
    var totals: [String: Int] = [:]
    var requests: [String] = []

    func set(delay: UInt64, total: Int, for from: String) {
        delays[from] = delay
        totals[from] = total
    }

    func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let path = components.path
        requests.append(path)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        if path.hasSuffix("/forecast/plans") {
            return (try APIJSONCoding.encode(XPForecastPlanListPayload(plans: [])), response)
        }
        let fromText = query["from"] ?? ""
        let iso = ISO8601DateFormatter()
        let from = iso.date(from: fromText)!
        let to = iso.date(from: query["to"] ?? "")!
        let delay = delays[fromText] ?? 0
        let total = totals[fromText] ?? 1
        if delay > 0 { try await Task.sleep(nanoseconds: delay) }
        return (try APIJSONCoding.encode(forecast(from: from, to: to, total: total)), response)
    }
}

@MainActor
private func store(server: ScriptedServer, defaults: UserDefaults) -> XPForecastPhoneStore {
    XPForecastPhoneStore(timeZone: london, defaults: defaults, now: { fixedNow }, makeClient: { connection in
        SkillsAPIClient(baseURL: connection.baseURL, readKey: connection.readKey, appWriteKey: connection.writeKey,
                        transport: { try await server.respond($0) })
    })
}

private func connection(_ scope: String) -> XPForecastPhoneStore.Connection {
    .init(baseURL: URL(string: "https://ironroad.example")!, readKey: "read", writeKey: "write", scope: scope)
}

private func freshDefaults() -> UserDefaults {
    let name = "xp-forecast-tests-\(UUID().uuidString)"
    return UserDefaults(suiteName: name)!
}

@Suite("XP forecast phone store")
@MainActor
struct XPForecastPhoneStoreTests {

    @Test("A slow answer for an earlier week never replaces the week now on show")
    func staleWeek() async throws {
        let server = ScriptedServer()
        let subject = store(server: server, defaults: freshDefaults())
        subject.configure(connection("player-a"))
        let thisWeek = ISO8601DateFormatter().string(from: subject.calendar.week(containing: fixedNow)[0].start)
        let nextWeek = ISO8601DateFormatter().string(from: subject.calendar.week(containing: fixedNow, offset: 1)[0].start)
        await server.set(delay: 300_000_000, total: 100, for: thisWeek)
        await server.set(delay: 0, total: 200, for: nextWeek)
        async let slow: Void = subject.showWeek(offset: 0)
        try await Task.sleep(nanoseconds: 20_000_000)
        await subject.showWeek(offset: 1)
        _ = await slow
        #expect(subject.weekOffset == 1)
        #expect(subject.week?.periodStart.totalLevel == 200)
    }

    @Test("Switching account clears everything and drops answers meant for the old one")
    func accountSwitch() async throws {
        let server = ScriptedServer()
        let subject = store(server: server, defaults: freshDefaults())
        subject.configure(connection("player-a"))
        let thisWeek = ISO8601DateFormatter().string(from: subject.calendar.week(containing: fixedNow)[0].start)
        await server.set(delay: 300_000_000, total: 100, for: thisWeek)
        async let slow: Void = subject.refreshWeek()
        try await Task.sleep(nanoseconds: 20_000_000)
        subject.configure(connection("player-b"))
        _ = await slow
        #expect(subject.week == nil)
        #expect(subject.plans.isEmpty)
    }

    @Test("Home's open or closed block is remembered per player")
    func rememberedPerPlayer() {
        let defaults = freshDefaults()
        let subject = store(server: ScriptedServer(), defaults: defaults)
        subject.configure(connection("player-a"))
        #expect(!subject.isHomeBlockOpen)
        subject.isHomeBlockOpen = true
        subject.configure(connection("player-b"))
        #expect(!subject.isHomeBlockOpen)
        subject.configure(connection("player-a"))
        #expect(subject.isHomeBlockOpen)
        #expect(!subject.hasSeenReveal)
    }

    @Test("A routine added to a day is planned for that evening, or straight away if it is later")
    func plannedInstant() {
        let subject = store(server: ScriptedServer(), defaults: freshDefaults())
        let friday = ISO8601DateFormatter().date(from: "2026-10-09T12:00:00Z")!
        #expect(subject.plannedInstant(for: friday) == ISO8601DateFormatter().date(from: "2026-10-09T17:00:00Z")!)
        #expect(subject.plannedInstant(for: fixedNow) == ISO8601DateFormatter().date(from: "2026-10-07T17:00:00Z")!)
    }

    @Test("The forecast is on for players, off in UI test runs unless asked for, and the default can turn it off")
    func flag() {
        let defaults = freshDefaults()
        #expect(XPForecastFeature.isEnabled(arguments: [], defaults: defaults))
        #expect(!XPForecastFeature.isEnabled(arguments: [XPForecastFeature.uiSmokeArgument], defaults: defaults))
        #expect(XPForecastFeature.isEnabled(arguments: [XPForecastFeature.uiSmokeArgument, XPForecastFeature.launchArgument],
                                            defaults: defaults))
        defaults.set(false, forKey: XPForecastFeature.defaultsKey)
        #expect(!XPForecastFeature.isEnabled(arguments: [], defaults: defaults))
        #expect(XPForecastFeature.isEnabled(arguments: [XPForecastFeature.launchArgument], defaults: defaults))
        defaults.set(true, forKey: XPForecastFeature.defaultsKey)
        #expect(XPForecastFeature.isEnabled(arguments: [XPForecastFeature.uiSmokeArgument], defaults: defaults))
    }

    @Test("A tapped week-ahead nudge opens Home's block on the week it names, and stops there")
    func nudgeWeekAhead() async throws {
        let subject = store(server: ScriptedServer(), defaults: freshDefaults())
        subject.configure(connection("player-a"))
        await subject.open(.init(nudge: .weekAhead, day: "2026-10-12", planID: nil))
        #expect(subject.isHomeBlockOpen)
        #expect(subject.weekOffset == 1)
        #expect(subject.selectedTile?.day.day == 12)
        #expect(subject.nudgeDestination == nil)
    }

    @Test("A tapped slipped-session nudge lands on planning today")
    func nudgeSlipped() async throws {
        let subject = store(server: ScriptedServer(), defaults: freshDefaults())
        subject.configure(connection("player-a"))
        await subject.open(.init(nudge: .sessionSlipped, day: "2026-10-07", planID: "plan-02"))
        #expect(subject.weekOffset == 0)
        #expect(subject.nudgeDestination == .plan(day: subject.calendar.day(containing: fixedNow).start))
    }

    @Test("A training-day nudge for a session no longer planned lands on its day, not a missing screen")
    func nudgeMissingSession() async throws {
        let subject = store(server: ScriptedServer(), defaults: freshDefaults())
        subject.configure(connection("player-a"))
        await subject.open(.init(nudge: .trainingDay, day: "2026-10-08", planID: "gone"))
        #expect(subject.selectedTile?.day.day == 8)
        #expect(subject.nudgeDestination == nil)
    }
}

/// A planning server with one routine and, unless `knowsPastSessions` is
/// false (a server from before past sessions), one past swim. Records each
/// plan it is asked to create.
private actor PlanningServer {
    let knowsPastSessions: Bool
    var created: [[String: String]] = []

    init(knowsPastSessions: Bool) { self.knowsPastSessions = knowsPastSessions }

    static let swim = XPForecastPastSessionPayload(
        id: "activity:activity-health-swim", source: .activity, title: "Swimming",
        occurredAt: ISO8601DateFormatter().date(from: "2026-10-03T08:30:00Z")!, exerciseCount: nil, activeSeconds: 2_100,
        distanceMetres: 1_500,
        estimate: .init(xp: 240, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, isComplete: true, notEstimated: []), topSkill: "endurance"))

    func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let path = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.path
        func reply(_ status: Int, _ data: Data = Data()) -> (Data, URLResponse) {
            (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        switch (request.httpMethod ?? "GET", path) {
        case ("GET", "/forecast/routines"):
            return reply(200, try APIJSONCoding.encode(XPForecastRoutineLibraryPayload(
                fetchedAt: fixedNow, problem: nil,
                folders: [.init(folderID: 1, title: "Push Pull Legs", routines: [
                    .init(id: "push", title: "Push A", revision: nil, exerciseCount: 5,
                          estimate: .init(xp: 300, coverage: .init(exerciseCount: 5, estimatedExerciseCount: 5, isComplete: true, notEstimated: []),
                                          topSkill: "chest"))])],
                weekXP: 1_000, weekKinetics: 2)))
        case ("GET", "/forecast/past-sessions"):
            guard knowsPastSessions else { return reply(404) }
            return reply(200, try APIJSONCoding.encode(XPForecastPastSessionListPayload(sessions: [Self.swim], days: 90)))
        case ("POST", "/forecast/plans"):
            let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any] ?? [:]
            created.append(body.compactMapValues { $0 as? String })
            return reply(201, try APIJSONCoding.encode(XPForecastPlanPayload(
                id: "plan-1", routineID: Self.swim.id, routineTitle: "Swimming", folderTitle: nil, sourceRevision: nil,
                plannedAt: fixedNow, timeZone: london.identifier, day: "2026-10-07", overrides: [], source: .current,
                createdAt: fixedNow, updatedAt: fixedNow, kind: .pastSession, sourceDate: Self.swim.occurredAt)))
        case ("GET", "/forecast/plans"):
            return reply(200, try APIJSONCoding.encode(XPForecastPlanListPayload(plans: [])))
        case ("GET", "/forecast"):
            let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
                .queryItems ?? []).map { ($0.name, $0.value ?? "") })
            let iso = ISO8601DateFormatter()
            return reply(200, try APIJSONCoding.encode(forecast(from: iso.date(from: query["from"]!)!, to: iso.date(from: query["to"]!)!,
                                                                total: 1)))
        default:
            return reply(404)
        }
    }
}

@MainActor
private func planningStore(_ server: PlanningServer) -> XPForecastPhoneStore {
    XPForecastPhoneStore(timeZone: london, defaults: freshDefaults(), now: { fixedNow }, makeClient: { connection in
        SkillsAPIClient(baseURL: connection.baseURL, readKey: connection.readKey, appWriteKey: connection.writeKey,
                        transport: { try await server.respond($0) })
    })
}

@Suite("XP forecast phone store: past sessions")
@MainActor
struct XPForecastPhoneStorePastSessionTests {

    @Test("A ticked past session counts in the tally and is added as a past session, not a routine")
    func addsPastSession() async throws {
        let server = PlanningServer(knowsPastSessions: true)
        let subject = planningStore(server)
        subject.configure(connection("player-a"))
        await subject.loadLibrary(for: fixedNow, refresh: false)
        #expect(subject.pastSessions?.sessions.map(\.id) == [PlanningServer.swim.id])
        subject.pickedRoutineIDs = ["push"]
        subject.togglePastSession(PlanningServer.swim.id)
        #expect(subject.hasPicked)
        #expect(subject.pickedEstimate.xp == 540)
        #expect(subject.pickedEstimate.weekXP == 1_540)
        #expect(await subject.addPicked(to: fixedNow))
        let created = await server.created
        #expect(created.count == 2)
        #expect(created.contains { $0["routineID"] == "push" && $0["pastSessionID"] == nil })
        #expect(created.contains { $0["pastSessionID"] == PlanningServer.swim.id && $0["routineID"] == nil })
        #expect(!subject.hasPicked)
    }

    @Test("A server from before past sessions still serves the routines, with no past sessions offered")
    func olderServer() async throws {
        let subject = planningStore(PlanningServer(knowsPastSessions: false))
        subject.configure(connection("player-a"))
        await subject.loadLibrary(for: fixedNow, refresh: false)
        #expect(subject.libraryLoad == .ready)
        #expect(subject.library?.folders.first?.routines.first?.id == "push")
        #expect(subject.pastSessions == nil)
    }
}
