import Foundation
import IronroadCore
import SwiftUI
import Testing
import XCTest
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

    /// Returns once a week has been asked for, so that what comes next comes second.
    func weekAsked() async throws {
        let limit = ContinuousClock.now + .seconds(10)
        while !requests.contains(where: { !$0.hasSuffix("/forecast/plans") }), ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(5))
        }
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
        try await server.weekAsked()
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
        try await server.weekAsked()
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

    /// The iPad's page reads its routines again whenever this changes.
    @Test("The routines are worked out for the chosen day, and for the start of today once that one is over")
    func dayToPlan() {
        let clock = MovableClock(fixedNow), subject = store(DrivenServer(), clock: clock)
        subject.selectedDay = date("2026-10-09T12:00:00Z")
        #expect(subject.dayToPlan == date("2026-10-08T23:00:00Z"))
        subject.selectedDay = date("2026-10-05T12:00:00Z")
        #expect(subject.dayToPlan == date("2026-10-06T23:00:00Z"))
        clock.now = fixedNow.addingTimeInterval(0.5)
        #expect(subject.dayToPlan == date("2026-10-06T23:00:00Z"))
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
    private(set) var planReads = 0
    private var refused: [String: Int] = [:]
    /// The exercises planned by themselves, and what the next one to be taken out is answered.
    private(set) var plans: [XPForecastPlanPayload] = [], priced: [String: String] = [:]
    private var planCount = 0, deleteAnswer = 204
    func answerDelete(with status: Int) { deleteAnswer = status }
    private var holdsLibrary = false
    private(set) var heldLibrary: CheckedContinuation<Void, Never>?
    /// The routines in the workout app, and those the server last read there.
    private var routines = ["push"], routinesRead = ["push"]

    func changeRoutines(to ids: [String]) { routines = ids }
    /// Why the workout app cannot be read; the server keeps the list it has.
    private var problem: XPForecastLibraryProblem?
    func failToRefresh(_ problem: XPForecastLibraryProblem) { self.problem = problem }

    /// The routine or past session no plan is made of, and what the server answers.
    func refuse(_ id: String, with status: Int = 500) { refused[id] = status }
    func holdNextLibrary() { holdsLibrary = true }
    func releaseLibrary() { heldLibrary?.resume(); heldLibrary = nil }

    init(knowsPastSessions: Bool) { self.knowsPastSessions = knowsPastSessions }

    static let swim = XPForecastPastSessionPayload(
        id: "activity:activity-health-swim", source: .activity, title: "Swimming",
        occurredAt: ISO8601DateFormatter().date(from: "2026-10-03T08:30:00Z")!, exerciseCount: nil, activeSeconds: 2_100,
        distanceMetres: 1_500,
        estimate: .init(xp: 240, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, isComplete: true, notEstimated: []), topSkill: "endurance"))

    func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        func reply(_ status: Int, _ data: Data = Data()) -> (Data, URLResponse) {
            (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        switch (request.httpMethod ?? "GET", components.path) {
        case ("GET", "/forecast/routines"), ("POST", "/forecast/routines/refresh"):
            if holdsLibrary {
                holdsLibrary = false
                await withCheckedContinuation { heldLibrary = $0 }
            }
            if request.httpMethod == "POST", problem == nil { routinesRead = routines }
            return reply(200, try APIJSONCoding.encode(XPForecastRoutineLibraryPayload(
                fetchedAt: fixedNow, problem: request.httpMethod == "POST" ? problem : nil,
                folders: [.init(folderID: 1, title: "Push Pull Legs", routines: routinesRead.map { id in
                    .init(id: id, title: id == "push" ? "Push A" : id, revision: nil, exerciseCount: 5,
                          estimate: .init(xp: 300, coverage: .init(exerciseCount: 5, estimatedExerciseCount: 5, isComplete: true, notEstimated: []),
                                          topSkill: "chest"))
                })],
                // Nothing is planned for next week yet.
                weekXP: query["weekStart"] == nextWeek ? 0 : 1_000, weekKinetics: query["weekStart"] == nextWeek ? 0 : 2,
                weekKineticsRemainderXP: 3_500, takesExercises: true, takesLifts: true)))
        case ("GET", "/forecast/past-sessions"):
            guard knowsPastSessions else { return reply(404) }
            return reply(200, try APIJSONCoding.encode(XPForecastPastSessionListPayload(sessions: [Self.swim], days: 90)))
        case ("GET", "/forecast/exercise"):
            priced = query
            return reply(200, try APIJSONCoding.encode(XPForecastRoutineEstimatePayload(
                xp: 3_070, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, isComplete: true, notEstimated: []), topSkill: "endurance")))
        case ("DELETE", let path):
            let status = deleteAnswer
            deleteAnswer = 204
            // One that is refused stays; one whose answer is lost is gone.
            if !(400..<500).contains(status) { plans.removeAll { path == "/forecast/plans/\($0.id)" } }
            return reply(status)
        case ("POST", "/forecast/plans"):
            let asked = try? APIJSONCoding.decode(XPForecastPlanCreateRequest.self, from: request.httpBody ?? Data())
            if let asked, let exercise = asked.exercise {
                planCount += 1
                let plan = XPForecastPlanPayload(
                    id: "exercise-\(planCount)", routineID: "activity:exercise", routineTitle: exercise.title, folderTitle: nil, sourceRevision: nil,
                    plannedAt: asked.plannedAt, timeZone: asked.timeZone, day: "2026-10-07", overrides: [], source: .current,
                    createdAt: fixedNow, updatedAt: fixedNow, kind: .pastSession, exercise: exercise)
                plans.append(plan)
                return reply(201, try APIJSONCoding.encode(plan))
            }
            let body = (try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
            if let status = body.values.compactMap({ refused[$0] }).first { return reply(status) }
            created.append(body)
            return reply(201, try APIJSONCoding.encode(XPForecastPlanPayload(
                id: "plan-1", routineID: Self.swim.id, routineTitle: "Swimming", folderTitle: nil, sourceRevision: nil,
                plannedAt: fixedNow, timeZone: london.identifier, day: "2026-10-07", overrides: [], source: .current,
                createdAt: fixedNow, updatedAt: fixedNow, kind: .pastSession, sourceDate: Self.swim.occurredAt)))
        case ("GET", "/forecast/plans"):
            planReads += 1
            return reply(200, try APIJSONCoding.encode(XPForecastPlanListPayload(plans: plans)))
        case ("GET", "/forecast"):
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
        #expect(subject.chooser(for: fixedNow).weekKinetics == "+2")
        subject.pickedRoutineIDs = ["push"]
        subject.tick(.pastSession(PlanningServer.swim.id))
        #expect(subject.hasPicked)
        #expect(subject.chooser(for: fixedNow).xp == XPForecastText.estimate(540))
        #expect(subject.chooser(for: fixedNow).week == XPForecastText.estimate(1_540))
        #expect(subject.chooser(for: fixedNow).weekKinetics == "+3")
        #expect(await subject.addPicked(to: fixedNow) == nil)
        let created = await server.created
        #expect(created.count == 2)
        #expect(created.contains { $0["routineID"] == "push" && $0["pastSessionID"] == nil })
        #expect(created.contains { $0["pastSessionID"] == PlanningServer.swim.id && $0["routineID"] == nil })
        #expect(!subject.hasPicked)
    }

    @Test("What was not added is told from what was, and left for the screen beneath the picker to say", arguments: [
        (500, "Some of it may not have been added. The server returned an error (HTTP 500).",
         "It may not have been added. The server returned an error (HTTP 500)."),
        (404, "Not everything was added. That session is no longer in your list.",
         "Nothing was added. That session is no longer in your list.")
    ])
    func someNotAdded(status: Int, besideARoutine: String, alone: String) async throws {
        let server = PlanningServer(knowsPastSessions: true)
        let subject = planningStore(server)
        subject.configure(connection("player-a"))
        await server.refuse(PlanningServer.swim.id, with: status)
        subject.pickedRoutineIDs = ["push"]
        subject.tick(.pastSession(PlanningServer.swim.id))
        #expect(await subject.addPicked(to: fixedNow) == besideARoutine)
        #expect(await server.created.count == 1)
        subject.tick(.pastSession(PlanningServer.swim.id))
        #expect(await subject.addPicked(to: fixedNow) == alone)
        // The screen says it, once the list has gone.
        #expect(subject.actionMessage == nil)
    }

    @Test("A run planned by itself is set to something else in its own place, and the day is never left without it", arguments: [
        (204, [20.0]), (400, [15.0]), (500, [20.0])
    ])
    func exerciseByItself(whenTakenOut status: Int, left: [Double]) async throws {
        let server = PlanningServer(knowsPastSessions: true), subject = planningStore(server)
        subject.configure(connection("player-a"))
        await subject.loadLibrary(for: fixedNow, refresh: false)
        #expect(subject.chooser(for: fixedNow).takesExercises)
        func run(_ minutes: Double) -> PlannedExercisePayload {
            .init(kind: .init(activity: .running, isIndoor: true), target: .seconds(minutes * 60))
        }
        #expect(await subject.estimate(run(15), on: fixedNow)?.xp == 3_070)
        let priced = await server.priced
        #expect(priced["activity"] == "running" && priced["indoor"] == "true" && priced["seconds"] == "900.0" && priced["metres"] == nil)

        #expect(await subject.add(run(15), to: fixedNow) == nil)
        let first = try #require(await server.plans.first)
        #expect(first.exercise == run(15) && first.plannedAt == subject.plannedInstant(for: fixedNow))
        await server.answerDelete(with: status)
        await subject.replan(run(20), planID: first.id)
        let plans = await server.plans
        #expect(plans.compactMap(\.exercise) == left.map(run) && plans.allSatisfy { $0.plannedAt == first.plannedAt })
        #expect((subject.actionMessage == nil) == (status == 204))
    }

    @Test("One lift goes into the week from the list of every exercise, and a run found there opens as one")
    func oneOfEveryExercise() async throws {
        let server = PlanningServer(knowsPastSessions: true), subject = planningStore(server), plan = PlanPlace()
        subject.configure(connection("player-a"))
        await subject.loadLibrary(for: fixedNow, refresh: false)
        #expect(subject.chooser(for: fixedNow).takesLifts)
        func choose(_ id: String) async {
            plan.pick(for: fixedNow, in: subject)
            plan.isEveryExerciseOpen = true
            await plan.choose(TrainExerciseListing(id: id, title: id, entryKind: .weighted, mainSkills: [], otherSkills: []), for: fixedNow, in: subject)
        }
        await choose("243710DE")
        #expect(plan.exercise?.aim.kind == .init(activity: .running, isIndoor: true) && plan.pickerDay != nil && !plan.isEveryExerciseOpen)
        #expect(await server.created.isEmpty)
        plan.exercise = nil
        await choose("BENCH")
        let created = await server.created
        #expect(created.map { $0["templateID"] } == ["BENCH"] && created.first?["routineID"] == nil)
        #expect(plan.pickerDay == nil && !plan.isEveryExerciseOpen && subject.actionMessage == nil)
        await server.refuse("GONE", with: 400)
        await choose("GONE")
        #expect(plan.pickerDay == nil && subject.actionMessage != nil)
    }

    @Test("The picker totals the week being planned, and no other")
    func anotherWeeksTotal() async throws {
        let subject = planningStore(PlanningServer(knowsPastSessions: true))
        subject.configure(connection("player-a"))
        await subject.loadLibrary(for: fixedNow, refresh: false)
        let friday = date("2026-10-09T12:00:00Z"), nextWednesday = date("2026-10-14T12:00:00Z")
        #expect(subject.chooser(for: friday).week == XPForecastText.estimate(1_000))
        #expect(subject.chooser(for: nextWednesday).week == nil)
        #expect(subject.chooser(for: nextWednesday).weekKinetics == nil)
        await subject.loadLibrary(for: nextWednesday, refresh: false)
        #expect(subject.chooser(for: nextWednesday).week == XPForecastText.estimate(0))
        #expect(subject.chooser(for: friday).week == nil)
    }

    @Test("A slow refresh for one day never replaces what was read since for another")
    func slowRefresh() async throws {
        let server = PlanningServer(knowsPastSessions: true)
        let subject = planningStore(server)
        subject.configure(connection("player-a"))
        await server.holdNextLibrary()
        let slow = Task { await subject.loadLibrary(for: fixedNow, refresh: true) }
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while await server.heldLibrary == nil, ContinuousClock.now < deadline { await Task.yield() }
        let nextWednesday = date("2026-10-14T12:00:00Z")
        await subject.loadLibrary(for: nextWednesday, refresh: false)
        await server.releaseLibrary()
        await slow.value
        #expect(subject.chooser(for: nextWednesday).week == XPForecastText.estimate(0))
    }

    /// On iPad the days stay in reach while the routines are read again.
    @Test("A refresh brings in what it read, or says why not, though another day was chosen before it was in", arguments: [false, true])
    func overtakenRefresh(fails: Bool) async throws {
        let server = PlanningServer(knowsPastSessions: true)
        let subject = planningStore(server)
        subject.configure(connection("player-a"))
        await subject.loadLibrary(for: fixedNow, refresh: false)
        await server.changeRoutines(to: ["push", "legs"])
        if fails { await server.failToRefresh(.unavailable) }
        await server.holdNextLibrary()
        let slow = Task { await subject.loadLibrary(for: fixedNow, refresh: true) }
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while await server.heldLibrary == nil, ContinuousClock.now < deadline { await Task.yield() }
        let nextWednesday = date("2026-10-14T12:00:00Z")
        await subject.loadLibrary(for: nextWednesday, refresh: false)
        #expect(subject.library?.folders.first?.routines.map(\.id) == ["push"])
        await server.releaseLibrary()
        await slow.value
        #expect(subject.library?.folders.first?.routines.map(\.id) == (fails ? ["push"] : ["push", "legs"]))
        #expect(subject.library?.problem == (fails ? .unavailable : nil))
        #expect(subject.chooser(for: nextWednesday).week == XPForecastText.estimate(0))
        // A plan says whether its routine has changed since.
        #expect(await server.planReads == 1)
    }

    /// Its row is gone, so nothing could untick it, and every Add would ask for it again.
    @Test("A ticked routine is unticked once the list is read without it")
    func tickedRoutineIsGone() async throws {
        let server = PlanningServer(knowsPastSessions: true)
        let subject = planningStore(server)
        subject.configure(connection("player-a"))
        await subject.loadLibrary(for: fixedNow, refresh: false)
        subject.pickedRoutineIDs = ["push"]
        await subject.loadLibrary(for: fixedNow, refresh: true)
        #expect(subject.pickedRoutineIDs == ["push"])
        await server.changeRoutines(to: ["legs"])
        await subject.loadLibrary(for: fixedNow, refresh: true)
        #expect(!subject.hasPicked)
    }

    /// A plan says whether its routine has changed since.
    @Test("Reading the routines from Hevy again reads the plans again too")
    func refreshReadsThePlans() async throws {
        let server = PlanningServer(knowsPastSessions: true)
        let subject = planningStore(server)
        subject.configure(connection("player-a"))
        await subject.loadLibrary(for: fixedNow, refresh: false)
        #expect(await server.planReads == 0)
        await subject.loadLibrary(for: fixedNow, refresh: true)
        #expect(await server.planReads == 1)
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

/// The phone's clock, moved by the test.
private final class MovableClock {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

/// The period's forecast as a server reads it at `asOf`: today holds one
/// planned session, worth more once its sets were changed, or that session
/// done once it is trained.
private func forecast(from: Date, to: Date, asOf: Date, trained: Bool, changed: Bool = false,
                      session: XPForecastSessionPayload? = nil) -> XPForecastPayload {
    let scenario = XPForecastScenarioPayload(end: standing(500), xpEarned: 0, xpEarnedBySkill: [], atrophy: 0, atrophyBySkill: [],
                                             kineticsForged: 0)
    let planned = XPForecastSessionPayload(
        planID: "plan-today", routineID: "push", title: "Push A", plannedAt: date("2026-10-07T17:00:00Z"), day: "2026-10-07",
        xp: changed ? 950 : 900, skills: [.init(skill: "chest", xp: changed ? 950 : 900)], muscleMemoryXP: 0, powerBefore: 35,
        powerAfter: 35, totalLevelBefore: 500, totalLevelAfter: 500, levelUps: [], nextLevels: [], kineticsForged: 0, topSkill: "chest",
        coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, isComplete: true, notEstimated: []), assumptions: [],
        exercises: [], activities: [], scoringContext: nil)
    let done = XPForecastActualDayPayload(day: "2026-10-07", titles: ["Push A"], xp: 900, skills: [.init(skill: "chest", xp: 900)],
                                          levelUps: [], powerBefore: 35, powerAfter: 35, topSkill: "chest")
    let holdsToday = from <= fixedNow && fixedNow < to
    return XPForecastPayload(asOf: asOf, from: from, to: to, timeZone: london.identifier, periodStart: standing(500),
                             now: standing(500), rest: scenario, plan: scenario,
                             sessions: holdsToday && !trained ? [session ?? planned] : [], actualDays: holdsToday && trained ? [done] : [],
                             nextPower: nil, nextLevellingPlanID: nil, milestone: nil, assumptions: [],
                             kineticsBalance: 0, kineticsRemainderXP: 0)
}

/// Today's planned session as the player saved it, with any changes to its sets.
private func todaysPlan(_ changes: [XPForecastOverridePayload] = [], updatedAt: Date = fixedNow,
                        source: XPForecastPlanSource = .current, revision: String? = nil,
                        plannedAt: Date = date("2026-10-07T17:00:00Z")) -> XPForecastPlanPayload {
    .init(id: "plan-today", routineID: "push", routineTitle: "Push A", folderTitle: nil, sourceRevision: revision,
          plannedAt: plannedAt, timeZone: london.identifier, day: "2026-10-07", overrides: changes,
          source: source, createdAt: fixedNow, updatedAt: updatedAt)
}

/// A visit that gave one of the routine's exercises a new weight.
private func visit(exercise index: Int, kilograms: Double) -> XPForecastSetEdit {
    func set(_ kilograms: Double) -> XPForecastSetEdit.SetInput { .init(weightKilograms: kilograms, repetitions: 8, kind: "normal") }
    let planned = XPForecastPlannedSetPayload(exerciseIndex: index, setIndex: 0, weightKilograms: 60, repetitions: 8, kind: "normal",
                                              xp: 100, isScored: true, message: nil)
    var visit = XPForecastSetEdit(.init(exerciseID: "exercise-\(index)", title: "Press", xp: 100, skills: [], sets: [planned],
                                        previous: nil), sets: [set(60)])
    visit.sets = [set(kilograms)]
    return visit
}

/// A forecast server the test drives: whether today is trained, which
/// periods fail and which read waits. Each answer is fixed when its request
/// arrives, and dated a second after the one before.
private actor DrivenServer {
    /// Today's plan as the server has it now.
    private(set) var plan: XPForecastPlanPayload? = todaysPlan()
    private var savedChanges = 0
    /// The plan's sets are changed on another device.
    func changeElsewhere() {
        plan = todaysPlan([.init(exerciseIndex: 0, setIndex: 0, weightKilograms: 62.5, repetitions: 8, kind: "normal")])
    }
    /// The player has never planned anything, on any device.
    func startWithNoPlan() { plan = nil }
    /// The session is moved to Friday on another device.
    func moveElsewhere() { plan = todaysPlan(plannedAt: date("2026-10-09T17:00:00Z")) }
    /// The plan has the routine as it was at `revision`.
    func plan(at revision: String) { plan = todaysPlan(revision: revision) }
    /// The routine that today's session was planned from is changed in Hevy.
    func changeRoutine() { plan = todaysPlan(source: .newerAvailable) }
    /// What today holds instead of the plan's own session.
    private var session: XPForecastSessionPayload?
    func serve(_ session: XPForecastSessionPayload) { self.session = session }
    /// The key each saved set of changes came with.
    private(set) var changedWith: [String?] = []
    private var refusal: Int?
    private var refusalBody = Data()
    func refuseChanges(with status: Int = 500, code: String? = nil) {
        refusal = status
        refusalBody = Data((code.map { "{\"error\": {\"code\": \"\($0)\", \"message\": \"\"}}" } ?? "").utf8)
    }
    /// The next change is saved, but its answer never reaches the phone.
    private var losesAnswer = false
    func loseTheAnswer() { losesAnswer = true }
    /// Requests other than a forecast read that can be kept waiting.
    enum Other { case plans, save }
    private var holds: Set<Other> = []
    private var waiting: [Other: CheckedContinuation<Void, Never>] = [:]

    func hold(_ other: Other) { holds.insert(other) }
    func letGo(_ other: Other) { waiting.removeValue(forKey: other)?.resume() }
    func waitUntilHeld(_ other: Other) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while waiting[other] == nil {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            await Task.yield()
        }
    }
    private func pause(_ other: Other) async {
        guard holds.remove(other) != nil else { return }
        await withCheckedContinuation { waiting[other] = $0 }
    }

    /// The start of the period each `/forecast` read asked for, in order.
    private(set) var reads: [String] = []
    private(set) var energies: [String?] = []
    private(set) var planReads = 0
    private var isTrained = false
    private var failing: Set<String> = []
    private var holdsNext = false
    private var held: [Int: CheckedContinuation<Void, Never>] = [:]

    func finishWorkout() { isTrained = true }
    func fail(_ from: String) { failing.insert(from) }
    func recover() { failing = [] }
    func holdNext() { holdsNext = true }
    func release(_ read: Int) { held.removeValue(forKey: read)?.resume() }

    func waitForReads(_ expected: Int) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while reads.count < expected {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            await Task.yield()
        }
    }

    func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        func reply(_ status: Int, _ data: Data) -> (Data, URLResponse) {
            (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        switch (request.httpMethod ?? "GET", components.path) {
        case ("GET", "/forecast"):
            break
        case (_, "/forecast/routines"), (_, "/forecast/routines/refresh"):
            return reply(200, try APIJSONCoding.encode(XPForecastRoutineLibraryPayload(
                fetchedAt: fixedNow, problem: nil,
                folders: [.init(folderID: nil, title: "", routines: [
                    .init(id: "push", title: "Push A", revision: nil, exerciseCount: 1, estimate: nil)])],
                weekXP: nil, weekKinetics: nil)))
        case (_, "/forecast/past-sessions"):
            return reply(404, Data())
        case ("GET", _):
            planReads += 1
            let list = try APIJSONCoding.encode(XPForecastPlanListPayload(plans: plan.map { [$0] } ?? []))
            await pause(.plans)
            try Task.checkCancellation()
            return reply(200, list)
        case (_, _) where refusal != nil:
            await pause(.save)
            return reply(refusal ?? 500, refusalBody)
        case ("PUT", _):
            let change = try APIJSONCoding.decode(XPForecastPlanUpdateRequest.self, from: request.httpBody ?? Data())
            savedChanges += 1
            let changed = todaysPlan(change.overrides, updatedAt: fixedNow.addingTimeInterval(Double(savedChanges)),
                                     source: change.refreshSource ? .current : plan?.source ?? .current,
                                     revision: plan?.sourceRevision, plannedAt: change.plannedAt)
            plan = changed
            changedWith.append(request.value(forHTTPHeaderField: "Authorization"))
            if losesAnswer { losesAnswer = false; throw URLError(.timedOut) }
            await pause(.save)
            return reply(200, try APIJSONCoding.encode(changed))
        case ("POST", _):
            plan = todaysPlan()
            await pause(.save)
            return reply(201, try APIJSONCoding.encode(todaysPlan()))
        default:
            plan = nil
            return reply(204, Data())
        }
        let from = query["from"] ?? ""
        reads.append(from)
        energies.append(query["energy"])
        let read = reads.count
        let answer = try APIJSONCoding.encode(forecast(from: date(from), to: date(query["to"] ?? ""),
                                                       asOf: fixedNow.addingTimeInterval(Double(read)), trained: isTrained,
                                                       changed: plan?.overrides.isEmpty == false, session: session))
        let fails = failing.contains(from)
        if holdsNext {
            holdsNext = false
            await withCheckedContinuation { held[read] = $0 }
        }
        // A cancelled request never delivers its answer.
        try Task.checkCancellation()
        return fails ? reply(500, Data()) : reply(200, answer)
    }
}

/// A store that has not read anything yet, connected unless the test does that.
@MainActor
private func store(_ server: DrivenServer, clock: MovableClock = MovableClock(fixedNow), defaults: UserDefaults = freshDefaults(),
                   isConnected: Bool = true) -> XPForecastPhoneStore {
    let subject = XPForecastPhoneStore(timeZone: london, defaults: defaults, now: { clock.now }, makeClient: { connection in
        SkillsAPIClient(baseURL: connection.baseURL, readKey: connection.readKey, appWriteKey: connection.writeKey,
                        transport: { try await server.respond($0) })
    })
    if isConnected { subject.configure(connection("player-a")) }
    return subject
}

/// Where the periods the tests page through start.
private let thisWeek = "2026-10-04T23:00:00Z"
private let lastWeek = "2026-09-27T23:00:00Z"
private let nextWeek = "2026-10-11T23:00:00Z"
private let october = "2026-09-30T23:00:00Z"
private let november = "2026-11-01T00:00:00Z"

@Suite("XP forecast phone store: reading again")
@MainActor
struct XPForecastPhoneStoreRereadTests {

    private func wait(until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while !condition() {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            await Task.yield()
        }
    }

    @Test("A finished workout marks today done without a relaunch")
    func finishedWorkoutMarksTodayDone() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        #expect(subject.selectedTile?.state == .planned)
        await server.finishWorkout()
        await subject.refreshShown()
        #expect(subject.selectedTile?.state == .done)
        #expect(await server.reads == [thisWeek, thisWeek])
    }

    @Test("An older answer that lands late never replaces a newer one")
    func olderAnswerIsDropped() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.holdNext()
        let slow = Task { await subject.refreshWeek() }
        try await server.waitForReads(2)
        await server.finishWorkout()
        await subject.refreshWeek()
        #expect(subject.selectedTile?.state == .done)
        await server.release(2)
        await slow.value
        #expect(subject.selectedTile?.state == .done)
        #expect(subject.thisWeek?.actualDays.map(\.day) == ["2026-10-07"])
    }

    @Test("Home's first read is asked for once, whoever asks while it is out or after it")
    func oneFirstRead() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await server.holdNext()
        let first = Task { await subject.readWeekIfNeeded() }
        try await server.waitForReads(1)
        await subject.readWeekIfNeeded()
        await server.release(1)
        await first.value
        await subject.readWeekIfNeeded()
        #expect(await server.reads == [thisWeek])
    }

    @Test("Nothing asks for a forecast before Home's first read")
    func nothingBeforeTheFirstRead() async throws {
        let server = DrivenServer()
        let subject = store(server)
        subject.energy = .lowEnergy
        await subject.refreshShown()
        await subject.retryMissedRead()
        for _ in 0..<100 { await Task.yield() }
        #expect(await server.reads.isEmpty)
        #expect(subject.weekLoad == .idle)
    }

    @Test("Past midnight on Sunday the new week takes over, whichever week was on show", arguments: [0, 1])
    func sundayToMonday(offset: Int) async throws {
        let clock = MovableClock(date("2026-10-11T22:59:00Z")) // Sunday 23:59 in London
        let server = DrivenServer()
        let subject = store(server, clock: clock)
        await subject.refreshWeek()
        if offset != 0 { await subject.showWeek(offset: offset) }
        subject.selectedDay = date("2026-10-11T12:00:00Z")
        clock.now = date("2026-10-11T23:01:00Z") // Monday 00:01
        await subject.refreshShown()
        #expect(subject.week?.from == date("2026-10-11T23:00:00Z"))
        #expect(subject.weekOffset == 0)
        #expect(subject.thisWeek?.from == date("2026-10-11T23:00:00Z"))
        #expect(subject.selectedTile?.isToday == true)
    }

    @Test("The week ahead that Sunday's nudge opened is this week by Monday, even if Home had read nothing else")
    func sundayNudgeToMonday() async throws {
        let clock = MovableClock(date("2026-10-11T18:05:00Z")) // Sunday 19:05 in London
        let server = DrivenServer()
        let subject = store(server, clock: clock)
        await subject.open(.init(nudge: .weekAhead, day: "2026-10-12", planID: nil))
        #expect(subject.weekOffset == 1)
        clock.now = date("2026-10-12T18:05:00Z")
        await subject.refreshShown()
        #expect(subject.weekOffset == 0)
        #expect(subject.week?.from == date("2026-10-11T23:00:00Z"))
        #expect(subject.thisWeek?.from == date("2026-10-11T23:00:00Z"))
    }

    @Test("A changed Energy tier reads again at that tier; setting the same one does not")
    func energyTier() async throws {
        let server = DrivenServer()
        let subject = store(server)
        subject.energy = .normal
        await subject.refreshWeek()
        subject.energy = .lowEnergy
        try await server.waitForReads(2)
        #expect(await server.energies == ["normal", "lowEnergy"])
        try await wait { (subject.week?.asOf ?? fixedNow) > fixedNow.addingTimeInterval(1.5) }
        subject.energy = .lowEnergy
        for _ in 0..<100 { await Task.yield() }
        #expect(await server.reads.count == 2)
    }

    @Test("A read that fails after a workout is not lost: it is tried again until today turns done")
    func failedReadIsRetried() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.finishWorkout()
        await server.fail(thisWeek)
        await subject.refreshShown()
        await subject.retryMissedRead()
        #expect(await server.reads.count == 3)
        #expect(subject.selectedTile?.state == .planned)
        await server.recover()
        await subject.retryMissedRead()
        #expect(subject.selectedTile?.state == .done)
        await subject.retryMissedRead()
        #expect(await server.reads.count == 4)
    }

    @Test("A past week that fails is never tried again; only a missed read of this week is")
    func failingPastWeek() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.fail(lastWeek)
        await subject.showWeek(offset: -1)
        await server.finishWorkout()
        await subject.refreshShown()
        #expect(await server.reads == [thisWeek, lastWeek, lastWeek, thisWeek])
        await subject.retryMissedRead()
        #expect(await server.reads.count == 4)
        await server.fail(thisWeek)
        await subject.refreshShown()
        await subject.retryMissedRead()
        #expect(await server.reads.dropFirst(4) == [lastWeek, thisWeek, thisWeek])
        #expect(subject.weekOffset == -1)
    }

    @Test("A change while the first read is out queues exactly one more, whether that read lands or fails",
          arguments: [false, true])
    func changeDuringTheFirstRead(firstReadFails: Bool) async throws {
        let server = DrivenServer()
        let subject = store(server)
        if firstReadFails { await server.fail(thisWeek) }
        await server.holdNext()
        let first = Task { await subject.refreshWeek() }
        try await server.waitForReads(1)
        await server.recover()
        await server.finishWorkout()
        await subject.refreshShown()
        subject.energy = .lowEnergy
        await server.release(1)
        await first.value
        #expect(subject.selectedTile?.state == .done)
        #expect(await server.energies == [nil, "lowEnergy"])
    }

    @Test("Coming back and pulling to refresh each read once; asks that arrive during a read share the next one")
    func asksShareAPass() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await subject.refreshShown()
        await subject.refreshShown()
        #expect(await server.reads.count == 3)
        await server.holdNext()
        let out = Task { await subject.refreshShown() }
        try await server.waitForReads(4)
        await server.finishWorkout()
        var asked = 0
        let during = (0..<2).map { _ in
            Task {
                asked += 1
                await subject.refreshShown()
            }
        }
        try await wait { asked == 2 }
        await server.release(4)
        await out.value
        for ask in during { await ask.value }
        #expect(subject.selectedTile?.state == .done)
        #expect(await server.reads.count == 5)
    }

    @Test("An account switch during a read keeps nothing from the old account and asks nothing for the new one")
    func accountSwitchDuringARead() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.holdNext()
        let read = Task { await subject.refreshShown() }
        try await server.waitForReads(2)
        subject.energy = .lowEnergy // One more read is now waiting behind it.
        subject.configure(connection("player-b"))
        await server.release(2)
        await read.value
        #expect(subject.week == nil && subject.thisWeek == nil)
        #expect(subject.weekLoad == .idle)
        #expect(await server.reads.count == 2)
        #expect(await server.planReads == 1)
    }

    @Test("A workout while a past week is on show updates this week behind it and leaves the strip alone")
    func pastWeekOnShow() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await subject.showWeek(offset: -1)
        let thursday = date("2026-10-01T12:00:00Z")
        subject.selectedDay = thursday
        await server.finishWorkout()
        await subject.refreshShown()
        #expect(subject.thisWeek?.actualDays.map(\.day) == ["2026-10-07"])
        #expect(subject.weekOffset == -1)
        #expect(subject.selectedDay == thursday)
        #expect(subject.week?.from == date(lastWeek))
    }

    @Test("A week on its way, or one that cannot be read, shows none of another week's figures")
    func nothingStandsInForAnotherWeek() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.fail(lastWeek)
        await server.holdNext()
        let paging = Task { await subject.showWeek(offset: -1) }
        try await server.waitForReads(2)
        #expect(subject.week == nil && subject.weekLoad == .loading)
        await server.release(2)
        await paging.value
        #expect(subject.week == nil && subject.weekLoad.failureMessage != nil)
    }

    @Test("The day a screen opens on is chosen while its week is still on the way")
    func theChosenDayComesFirst() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await server.holdNext()
        let opening = Task { await subject.showWeek(offset: 1, selecting: date("2026-10-14T12:00:00Z")) }
        try await server.waitForReads(1)
        #expect(subject.week == nil && subject.selectedTile?.day.day == 14)
        await server.release(1)
        await opening.value
        #expect(subject.week?.from == date(nextWeek) && subject.selectedTile?.day.day == 14)
    }

    /// From last week, from next week, or asked for again while it is on show.
    @Test("This week's figures are there at once, whatever becomes of the read", arguments: [-1, 0, 1], [false, true])
    func backToThisWeek(from offset: Int, isCancelled: Bool) async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        if offset != 0 { await subject.showWeek(offset: offset) }
        await server.fail(thisWeek)
        await server.holdNext()
        let read = offset == 0 ? 2 : 3
        let back = Task { await subject.showWeek(offset: 0) }
        try await server.waitForReads(read)
        #expect(subject.week?.from == date(thisWeek))
        if isCancelled { back.cancel() }
        await server.release(read)
        await back.value
        #expect(subject.week?.from == date(thisWeek))
    }

    @Test("Past midnight on Sunday the week that has just ended is not shown as this one")
    func theWeekThatEndedIsNotThisOne() async throws {
        let clock = MovableClock(date("2026-10-11T22:59:00Z")) // Sunday 23:59 in London
        let server = DrivenServer()
        let subject = store(server, clock: clock)
        await subject.refreshWeek()
        await subject.showWeek(offset: -1)
        clock.now = date("2026-10-11T23:01:00Z") // Monday 00:01
        await server.holdNext()
        let back = Task { await subject.showWeek(offset: 0) }
        try await server.waitForReads(3)
        #expect(subject.week == nil)
        await server.release(3)
        await back.value
        #expect(subject.week?.from == date(nextWeek))
    }

    @Test("A month on its way, or one that cannot be read, shows none of another month's figures")
    func nothingStandsInForAnotherMonth() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshMonth()
        await server.fail(november)
        await server.holdNext()
        let paging = Task { await subject.showMonth(offset: 1) }
        try await server.waitForReads(2)
        #expect(subject.month == nil && subject.monthLoad == .loading)
        await server.release(2)
        await paging.value
        #expect(subject.month == nil && subject.monthLoad.failureMessage != nil)
    }

    @Test("The month that has been opened is read again too")
    func openedMonth() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await subject.refreshMonth()
        await server.finishWorkout()
        await subject.refreshShown()
        #expect(subject.month?.actualDays.map(\.day) == ["2026-10-07"])
        #expect(await server.reads == [thisWeek, october, thisWeek, october])
    }

    /// The one first opened, and one paged to.
    @Test("A month that could not be read is read again with the rest", arguments: [0, 1])
    func failedMonth(offset: Int) async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        if offset != 0 { await subject.refreshMonth() }
        let month = [october, november][offset]
        await server.fail(month)
        await subject.showMonth(offset: offset)
        await server.recover()
        await subject.refreshShown()
        #expect(subject.month?.from == date(month))
    }

    @Test("A nudge's session screen closes once its session is no longer planned")
    func nudgeSessionCloses() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.open(.init(nudge: .trainingDay, day: "2026-10-07", planID: "plan-today"))
        #expect(subject.nudgeDestination == .session(planID: "plan-today"))
        await server.finishWorkout()
        await subject.refreshShown()
        #expect(subject.nudgeDestination == nil)
    }

    @Test("A nudge for another week closes the page an earlier one opened")
    func nudgeForAnotherWeek() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.open(.init(nudge: .trainingDay, day: "2026-10-07", planID: "plan-today"))
        try #require(subject.nudgeDestination != nil)
        await server.holdNext()
        let opening = Task { await subject.open(.init(nudge: .weekAhead, day: "2026-10-12", planID: nil)) }
        try await server.waitForReads(2)
        #expect(subject.nudgeDestination == nil)
        await server.release(2)
        await opening.value
        #expect(subject.week?.from == date(nextWeek))
    }

    @Test("A read goes on when the screen that asked for it goes away")
    func readOutlivesItsScreen() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await server.holdNext()
        let first = Task { await subject.refreshWeek() }
        try await server.waitForReads(1)
        first.cancel()
        await server.release(1)
        await first.value
        #expect(subject.weekLoad == .ready && subject.week != nil)
        #expect(subject.plans.map(\.id) == ["plan-today"])
    }

    @Test("A first read that comes back after its week is over is followed by the new week's")
    func firstReadOverMidnight() async throws {
        let clock = MovableClock(date("2026-10-11T22:59:00Z")) // Sunday 23:59 in London
        let server = DrivenServer()
        let subject = store(server, clock: clock)
        await server.holdNext()
        let first = Task { await subject.refreshWeek() }
        try await server.waitForReads(1)
        clock.now = date("2026-10-11T23:01:00Z") // Monday 00:01
        await server.release(1)
        await first.value
        await subject.refreshShown()
        #expect(subject.week?.from == date(nextWeek))
    }

    @Test("The page a nudge opened closes when its week is over, before the new one has been read")
    func nudgePageAtMidnight() async throws {
        let clock = MovableClock(date("2026-10-11T22:59:00Z")) // Sunday 23:59 in London
        let server = DrivenServer()
        let subject = store(server, clock: clock)
        await subject.open(.init(nudge: .trainingDay, day: "2026-10-07", planID: "plan-today"))
        try #require(subject.nudgeDestination != nil)
        clock.now = date("2026-10-11T23:01:00Z") // Monday 00:01
        await server.holdNext()
        let reading = Task { await subject.refreshShown() }
        try await server.waitForReads(2)
        #expect(subject.nudgeDestination == nil)
        await server.release(2)
        await reading.value
    }

    @Test("Another account starts with no page open and no message from the last one")
    func accountSwitchClosesPages() async throws {
        let subject = store(DrivenServer())
        await subject.open(.init(nudge: .trainingDay, day: "2026-10-07", planID: "plan-today"))
        try #require(subject.nudgeDestination != nil)
        subject.actionMessage = "That change could not be saved."
        subject.configure(connection("player-b"))
        #expect(subject.nudgeDestination == nil && subject.actionMessage == nil)
    }

    @Test("The nudge tapped last is the one that opens")
    func secondNudge() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await server.holdNext()
        let first = Task { await subject.open(.init(nudge: .sessionSlipped, day: "2026-10-07", planID: "plan-today")) }
        try await server.waitForReads(1)
        first.cancel() // As the app's root does when another is tapped.
        await subject.open(.init(nudge: .weekAhead, day: "2026-10-12", planID: nil))
        await server.release(1)
        await first.value
        #expect(subject.nudgeDestination == nil)
        #expect(subject.week?.from == date(nextWeek))
    }

    @Test("A nudge tapped while another opens is still waiting once that one has")
    func nudgeRouter() {
        let router = PhoneForecastNudgeRouter()
        let first = XPForecastNudgePushPayload(nudge: .trainingDay, day: "2026-10-07", planID: "plan-today")
        let second = XPForecastNudgePushPayload(nudge: .weekAhead, day: "2026-10-12", planID: nil)
        router.pending = second
        router.finish(first)
        #expect(router.pending == second)
        router.finish(second)
        #expect(router.pending == nil)
    }

    @Test("A nudge whose opening was cut short is opened when the app's root is back")
    func nudgeCutShort() async {
        let router = PhoneForecastNudgeRouter()
        router.pending = .init(nudge: .weekAhead, day: "2026-10-12", planID: nil)
        await Task { await router.open { _ in withUnsafeCurrentTask { $0?.cancel() } } }.value
        #expect(router.pending != nil)
        await router.open { _ in }
        #expect(router.pending == nil)
    }

    @Test("A read missed after a receipt is made up on the coordinator's next pass, and then never again")
    func followsTheCoordinator() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        subject.follow(fixture.coordinator)
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        await server.finishWorkout()
        await server.fail(thisWeek)
        fixture.coordinator.progressionDidChange()
        try await server.waitForReads(2)
        try await wait { subject.missesThisWeek }
        await server.recover()
        await fixture.coordinator.refresh()
        try await wait { subject.selectedTile?.state == .done }
        await fixture.coordinator.refresh()
        for _ in 0..<100 { await Task.yield() }
        #expect(await server.reads.count == 3)
    }
}

/// The iPad's page keeps the routines in view beside the week, so one thing can
/// be under way while the player does another.
@Suite("XP forecast phone store: the iPad's page")
@MainActor
struct XPForecastPadPlanTests {
    @Test("The first forecast waits for what is still being added, which it would play over; no later way out does")
    func firstSaveWaits() async throws {
        let server = DrivenServer(), subject = store(server), plan = PlanPlace()
        await subject.refreshWeek()
        subject.hasSeenReveal = false
        await server.hold(.save)
        let adding = Task { await plan.save(.adding(routineIDs: ["push"], pastSessionIDs: []), to: fixedNow, in: subject) }
        try await server.waitUntilHeld(.save)
        #expect(!plan.canPlayForecast(in: subject))
        subject.hasSeenReveal = true
        #expect(plan.canPlayForecast(in: subject))
        subject.hasSeenReveal = false
        await server.letGo(.save)
        #expect(await adding.value)
        #expect(plan.canPlayForecast(in: subject))
    }

    @Test("What the iPhone's list could not add is told though the window was made wide meanwhile, and a search on iPad stays")
    func refusedOnceWide() {
        let subject = store(DrivenServer()), plan = PlanPlace()
        _ = plan.arriveOnPhone(on: nil, hasPicked: false)
        plan.pick(for: fixedNow, in: subject)
        plan.search = "legs"
        _ = plan.arriveOnPad(scope: nil)
        plan.closePicker(notAdded: "Nothing was added.", in: subject)
        #expect(subject.actionMessage == "Nothing was added." && plan.search == "legs")
    }

    @Test("What was ticked and not added is not ticked when the iPhone's list opens again, whichever way it was left")
    func nothingTickedAtFirst() {
        let subject = store(DrivenServer()), plan = PlanPlace()
        plan.open(on: fixedNow)
        _ = plan.arriveOnPhone(on: nil, hasPicked: false)
        plan.pick(for: fixedNow, in: subject)
        subject.pickedRoutineIDs = ["push"]
        // By its arrow, and then with the whole week left from the list.
        plan.closePicker(notAdded: nil, in: subject)
        #expect(!subject.hasPicked)
        plan.pick(for: fixedNow, in: subject)
        subject.pickedPastSessionIDs = ["swim"]
        plan.close()
        plan.open(on: fixedNow)
        plan.pick(for: fixedNow.addingTimeInterval(86_400), in: subject)
        #expect(!subject.hasPicked && plan.pickerDay != nil)
    }

    @Test("What the iPad's page could not add is told though the window was made narrow meanwhile, and the ticks stay")
    func refusedOnceNarrow() async throws {
        let server = DrivenServer(), subject = store(server), plan = PlanPlace()
        await server.refuseChanges(with: 404)
        await server.hold(.save)
        subject.pickedRoutineIDs = ["push"]
        _ = plan.arriveOnPad(scope: nil)
        let adding = Task { await plan.save(.adding(routineIDs: ["push"], pastSessionIDs: []), to: fixedNow, in: subject) }
        try await server.waitUntilHeld(.save)
        _ = plan.arriveOnPhone(on: fixedNow, hasPicked: subject.hasPicked)
        // The list stands in the week's place, with what was ticked.
        #expect(plan.pickerDay == fixedNow)
        await server.letGo(.save)
        #expect(await adding.value == false)
        #expect(plan.pickerDay == nil && subject.pickedRoutineIDs == ["push"])
        #expect(subject.actionMessage == "Nothing was added. That routine is no longer in your list.")
    }

    @Test("A day shows a routine it is given once: dimmed until the week has it, and then the real thing")
    func shownOnce() async throws {
        let server = DrivenServer(), subject = store(server), plan = PlanPlace()
        let today = subject.calendar.day(containing: fixedNow).start
        func dimmed() throws -> PadPlanCargo? {
            PadPlanCargo(on: try #require(subject.weekModel.tiles.first { $0.day.start == today }), plan: plan, store: subject)
        }
        await server.hold(.save)
        await server.hold(.plans)
        let adding = Task { await plan.save(.adding(routineIDs: ["push"], pastSessionIDs: []), to: today, in: subject) }
        try await server.waitUntilHeld(.save)
        #expect(try dimmed() != nil)
        await server.letGo(.save)
        // The week is in, and the list of plans that is read after it is not.
        try await server.waitUntilHeld(.plans)
        #expect(subject.week != nil && !plan.landings.isEmpty)
        #expect(try dimmed() == nil)
        await server.letGo(.plans)
        #expect(await adding.value)
    }

    @Test("The first forecast is for an account that has never planned, until it has played here")
    func revealOnASecondDevice() async throws {
        let server = DrivenServer(), defaults = freshDefaults()
        await server.startWithNoPlan()
        let first = store(server, defaults: defaults)
        await first.refreshWeek()
        await server.hold(.save)
        let adding = Task { await first.add(routineIDs: ["push"], pastSessionIDs: [], to: fixedNow) }
        try await server.waitUntilHeld(.save)
        // Another week is looked at when the server has it and has not said so yet.
        await first.showWeek(offset: 1)
        await server.letGo(.save)
        #expect(await adding.value == nil)
        #expect(first.showsFirstForecast)
        // The app is opened again before anything was saved.
        let again = store(server, defaults: defaults)
        await again.refreshWeek()
        #expect(again.showsFirstForecast)
        let second = store(server)
        await second.refreshWeek()
        #expect(!second.plans.isEmpty && !second.showsFirstForecast)
    }

    @Test("The first forecast is owed whichever way the week is left, once what was on its way is in it, and plays once")
    func forecastAfterLeaving() async throws {
        let server = DrivenServer(), subject = store(server, defaults: freshDefaults()), plan = PlanPlace()
        await server.startWithNoPlan()
        await subject.refreshWeek()
        plan.open(on: fixedNow)
        await server.hold(.save)
        let adding = Task { await subject.add(routineIDs: ["push"], pastSessionIDs: [], to: fixedNow) }
        try await server.waitUntilHeld(.save)
        // By a swipe or by Back, which close it. Another tab leaves it open behind.
        plan.close()
        plan.weekIsInFront(false, in: subject)
        #expect(!plan.isForecastDue(in: subject))
        await server.letGo(.save)
        #expect(await adding.value == nil)
        #expect(plan.isForecastDue(in: subject))
        plan.playForecast()
        #expect(plan.showsReveal && !plan.isForecastDue(in: subject))
        // Gone back to before it could play, it waits for the next way out.
        plan.weekIsInFront(false, in: subject)
        plan.weekIsInFront(true, in: subject)
        #expect(!plan.isForecastDue(in: subject))
        subject.hasSeenReveal = true
        plan.weekIsInFront(false, in: subject)
        #expect(!plan.isForecastDue(in: subject))
    }

    @Test("A routine ticked while it is being saved from a drag stays ticked, and one ticked before does not", arguments: [false, true])
    func tickedMeanwhile(isTickedFirst: Bool) async throws {
        let server = DrivenServer(), subject = store(server)
        await subject.refreshWeek()
        if isTickedFirst { subject.pickedRoutineIDs = ["push"] }
        await server.hold(.save)
        let adding = Task { await subject.add(routineIDs: ["push"], pastSessionIDs: [], to: fixedNow) }
        try await server.waitUntilHeld(.save)
        subject.pickedRoutineIDs = ["push"]
        await server.letGo(.save)
        #expect(await adding.value == nil)
        #expect(subject.pickedRoutineIDs == (isTickedFirst ? [] : ["push"]))
    }

    /// Left ticked, it would go into the plan again with the next thing added.
    @Test("Only what was certainly refused stays ticked: one whose answer was lost may be in the plan", arguments: [500, 404])
    func whatStaysTicked(status: Int) async throws {
        let server = PlanningServer(knowsPastSessions: true), subject = planningStore(server)
        subject.configure(connection("player-a"))
        await server.refuse("push", with: status)
        subject.pickedRoutineIDs = ["push", "legs"]
        subject.pickedPastSessionIDs = [PlanningServer.swim.id]
        await subject.add(routineIDs: ["push"], pastSessionIDs: [PlanningServer.swim.id], to: fixedNow)
        #expect(subject.pickedPastSessionIDs.isEmpty)
        #expect(subject.pickedRoutineIDs == (status == 404 ? ["push", "legs"] : ["legs"]))
    }
}

@Suite("XP forecast phone store: changing the plan")
@MainActor
struct XPForecastPhoneStoreChangeTests {
    @Test("Two exercises changed one straight after the other both keep their changes")
    func quickChanges() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.hold(.save)
        let first = Task { await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today") }
        try await server.waitUntilHeld(.save)
        let second = Task { await subject.save(visit(exercise: 1, kilograms: 65), planID: "plan-today") }
        for _ in 0..<100 { await Task.yield() }
        await server.letGo(.save)
        await first.value
        await second.value
        #expect(await server.plan?.overrides.map(\.exerciseIndex).sorted() == [0, 1])
    }

    /// The whole plan is sent with each change, so it has to be the plan as it is now.
    @Test("A set changed here takes back nothing that another device changed since the plan was read")
    func changedOnBothDevices() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.changeElsewhere()
        await subject.save(visit(exercise: 1, kilograms: 65), planID: "plan-today")
        #expect(await server.plan?.overrides.map(\.weightKilograms) == [62.5, 65])
        await server.moveElsewhere()
        await subject.save(visit(exercise: 0, kilograms: 70), planID: "plan-today")
        #expect(await server.plan?.plannedAt == date("2026-10-09T17:00:00Z"))
        #expect(subject.actionMessage == nil)
    }

    @Test("A session moved here keeps the sets another device changed since the plan was read")
    func movedAfterAChangeElsewhere() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.changeElsewhere()
        await subject.move(planID: "plan-today", to: date("2026-10-08T12:00:00Z"))
        #expect(await server.plan?.overrides.map(\.weightKilograms) == [62.5])
        #expect(await server.plan?.plannedAt == date("2026-10-08T17:00:00Z"))
    }

    /// The routine's new version can have the same sets in other places.
    @Test("A set changed here is not saved to a plan another device has updated from its routine")
    func updatedOnAnotherDevice() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await server.plan(at: "one")
        await subject.refreshWeek()
        await server.plan(at: "two")
        var answers: [Bool] = []
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today") { answers.append($0) }
        #expect(await server.plan == todaysPlan(revision: "two"))
        #expect(answers == [false])
        #expect(subject.actionMessage == "That change wasn't saved. Its routine was updated on another device. Check the sets, then change them again.")
    }

    /// The plans can be read without the forecast: when that fails, or with the
    /// routines, which can be read again beside an open session on iPad.
    @Test("Nor is it once the plans on hand are newer than the sets it was changed in", arguments: [false, true])
    func plansNewerThanTheSets(byRefreshingTheRoutines: Bool) async throws {
        let server = DrivenServer()
        let subject = store(server)
        await server.plan(at: "one")
        await subject.refreshWeek()
        #expect(subject.versionRead(planID: "plan-today") == "one")
        await server.plan(at: "two")
        await server.fail(thisWeek)
        if byRefreshingTheRoutines { await subject.loadLibrary(for: fixedNow, refresh: true) } else { await subject.refreshWeek() }
        #expect(subject.plan(id: "plan-today")?.sourceRevision == "two")
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today")
        #expect(await server.plan == todaysPlan(revision: "two"))
        #expect(subject.actionMessage?.hasPrefix("That change wasn't saved. Its routine was updated on another device.") == true)
        await server.recover()
        await subject.refreshShown()
        #expect(subject.versionRead(planID: "plan-today") == "two")
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today")
        #expect(await server.plan?.overrides.map(\.weightKilograms) == [62.5])
    }

    @Test("Sets on show follow an update made on another device as soon as the plans tell of it", arguments: [false, true])
    func updateSeenInThePlans(byRefreshingTheRoutines: Bool) async throws {
        let server = DrivenServer()
        let subject = store(server)
        await server.plan(at: "one")
        await subject.refreshWeek()
        await server.plan(at: "two")
        if byRefreshingTheRoutines { await subject.loadLibrary(for: fixedNow, refresh: true) } else { await subject.refreshWeek() }
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while subject.versionRead(planID: "plan-today") != "two", ContinuousClock.now < deadline { await Task.yield() }
        #expect(subject.versionRead(planID: "plan-today") == "two")
        // Once more is enough to know, and nothing goes on asking.
        await subject.refreshShown()
        #expect(await server.reads.count == (byRefreshingTheRoutines ? 3 : 4))
    }

    @Test("A page keeps the version its sets were read in when the account is switched under it")
    func versionOfTheLastAccount() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await server.plan(at: "one")
        await subject.refreshWeek()
        let owner = subject.connection, version = subject.versionRead(planID: "plan-today")
        subject.configure(connection("player-b"))
        await server.plan(at: "two")
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today", version: version, for: owner)
        #expect(await server.plan == todaysPlan(revision: "two"))
    }

    @Test("Sets changed before the plans were ever read are saved all the same")
    func plansNeverRead() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today")
        #expect(await server.plan?.overrides.map(\.weightKilograms) == [62.5])
        #expect(subject.actionMessage == nil)
    }

    @Test("A change to a plan that is no longer there says it was not saved")
    func planIsGone() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "gone")
        #expect(subject.actionMessage == "That change wasn't saved. That session is no longer in your plan.")
        #expect(await server.plan == todaysPlan())
    }

    @Test("A list of plans read before a change never takes it back")
    func olderList() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.hold(.plans)
        let reading = Task { await subject.refreshWeek() }
        try await server.waitUntilHeld(.plans)
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today")
        await server.letGo(.plans)
        await reading.value
        #expect(subject.plan(id: "plan-today")?.overrides.count == 1)
    }

    @Test("A week that cannot be read after its plan changed is not shown as it was")
    func failedReadAfterAChange() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.fail(thisWeek)
        await subject.remove(planID: "plan-today")
        #expect(subject.week == nil && subject.thisWeek == nil)
        #expect(subject.weekLoad.failureMessage == "Your plan was saved, but the week could not be read again.")
        await server.recover()
        await subject.refreshWeek()
        #expect(subject.week != nil && subject.thisWeek != nil)
    }

    @Test("A change that was not saved leaves the week on show as it was")
    func refusedChange() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.refuseChanges()
        await server.fail(thisWeek)
        await subject.remove(planID: "plan-today")
        #expect(subject.week != nil && subject.thisWeek != nil)
        #expect(subject.actionMessage == "That change may not have been saved. The server returned an error (HTTP 500).")
    }

    @Test("Only an answer that turns a change down says it was not saved", arguments: [
        (404, "That change wasn't saved. That session is no longer in your plan."),
        (409, "That change wasn't saved. Your routines have not been read yet. Pull to refresh them."),
        (503, "That change may not have been saved. The XP forecast isn't available right now. Try again shortly.")
    ])
    func whatAnAnswerProves(status: Int, message: String) async {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.refuseChanges(with: status)
        var answers: [Bool] = []
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today") { answers.append($0) }
        #expect(subject.actionMessage == message)
        // The page may only drop what the server is sure not to have.
        #expect(answers == (status == 503 ? [] : [false]))
    }

    @Test("A plan that can hold no more says so, not that the routines have never been read", arguments: [
        ("too_many_plans", "Nothing was added. Your plan is full. Remove something from it first."),
        ("library_unavailable", "Nothing was added. Your routines have not been read yet. Pull to refresh them.")
    ])
    func whyNothingWasAdded(code: String, message: String) async {
        let server = DrivenServer()
        let subject = store(server)
        await server.refuseChanges(with: 409, code: code)
        subject.pickedRoutineIDs = ["push"]
        #expect(await subject.addPicked(to: fixedNow) == message)
    }

    @Test("A page opened again has the changes saved since its session was read, until it is read once more")
    func changesNotWorkedOut() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        #expect(subject.changesNotWorkedOut(planID: "plan-today") == nil)
        await server.holdNext()
        let saving = Task { await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today") }
        try await server.waitForReads(2)
        #expect(subject.changesNotWorkedOut(planID: "plan-today")?.map(\.weightKilograms) == [62.5])
        await server.release(2)
        await saving.value
        #expect(subject.changesNotWorkedOut(planID: "plan-today") == nil)
    }

    /// The routine's new version can have the same sets in other places.
    @Test("A plan that takes its routine's changes in is held until its session has been read again")
    func updateUnderWay() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        #expect(!subject.isUpdating(planID: "plan-today"))
        await server.holdNext()
        let updating = Task { await subject.refreshSource(planID: "plan-today") }
        try await server.waitForReads(2)
        #expect(subject.isUpdating(planID: "plan-today") && !subject.isUpdating(planID: "plan-2"))
        await server.release(2)
        await updating.value
        #expect(!subject.isUpdating(planID: "plan-today"))
    }

    /// This week is then read behind the other one, and nobody waits for it.
    @Test("It is held as long when the player pages to another week")
    func updateBehindAnotherWeek() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await subject.showWeek(offset: 1)
        await server.fail(thisWeek)
        await subject.refreshSource(planID: "plan-today")
        #expect(subject.isUpdating(planID: "plan-today"))
        await server.recover()
        await subject.refreshShown()
        #expect(!subject.isUpdating(planID: "plan-today"))
    }

    /// Its workout comes in while the Update is out, so nothing read from then on has the session.
    @Test("A session that is done by then is waited for only until all on show has been read again")
    func updateOfASessionThatHasGone() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await subject.refreshMonth()
        await server.hold(.save)
        let updating = Task { await subject.refreshSource(planID: "plan-today") }
        try await server.waitUntilHeld(.save)
        await server.finishWorkout()
        await server.holdNext()
        await server.letGo(.save)
        try await server.waitForReads(3)
        await server.holdNext()
        await server.release(3)
        // The week has been read again without it, and the month on show is still the old one.
        try await server.waitForReads(4)
        #expect(subject.isUpdating(planID: "plan-today"))
        await server.release(4)
        await updating.value
        #expect(!subject.isUpdating(planID: "plan-today") && !subject.holds(planID: "plan-today"))
        #expect(subject.session(planID: "plan-today")?.xp == 900)
    }

    /// The server may have the routine's new version, and the phone cannot tell.
    @Test("An Update whose answer never came leaves nothing with the old places to change")
    func updateWithNoAnswer() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.loseTheAnswer()
        await server.fail(thisWeek)
        await server.hold(.plans)
        let updating = Task { await subject.refreshSource(planID: "plan-today") }
        // The plan is read before the change, and all of them again after it.
        try await server.waitUntilHeld(.plans)
        await server.hold(.plans)
        await server.letGo(.plans)
        try await server.waitUntilHeld(.plans)
        #expect(subject.plan(id: "plan-today") == nil)
        #expect(subject.week == nil && subject.thisWeek == nil)
        await server.letGo(.plans)
        await updating.value
        #expect(subject.isUpdating(planID: "plan-today"))
        #expect(subject.weekLoad.failureMessage == "The week could not be read again.")
        #expect(subject.actionMessage == "That change may not have been saved. Couldn't reach the server.")
        await server.recover()
        await subject.refreshWeek()
        #expect(!subject.isUpdating(planID: "plan-today"))
    }

    @Test("An Update that was turned down changes nothing, and says that the routine has gone")
    func updateTurnedDown() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.refuseChanges(with: 404, code: "routine_not_found")
        await server.fail(thisWeek)
        await subject.refreshSource(planID: "plan-today")
        #expect(!subject.isUpdating(planID: "plan-today"))
        #expect(subject.week != nil && subject.thisWeek != nil)
        #expect(subject.actionMessage == "That change wasn't saved. That routine is no longer in your list.")
    }

    @Test("A change whose answer never came may have been saved: it is not called lost, and all on show is read again")
    func answerLost() async {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await subject.refreshMonth()
        await server.loseTheAnswer()
        // The page keeps it, to send it again.
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today") { _ in Issue.record("Called answered") }
        #expect(await server.plan?.overrides.count == 1)
        #expect(subject.actionMessage == "That change may not have been saved. Couldn't reach the server.")
        #expect(await server.reads == [thisWeek, october, thisWeek, october])
    }

    @Test("A change sent once its day is over is not answered with a line about Energy")
    func changeForADayThatIsOver() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.refuseChanges(with: 400)
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today")
        #expect(subject.actionMessage == "That change wasn't saved. The server didn't accept it. The day may already be over.")
    }

    @Test("The picker waits for the week it added to, and for nothing when nothing was added", arguments: [false, true])
    func pickerWaits(isRefused: Bool) async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        if isRefused { await server.refuseChanges() }
        await server.holdNext()
        subject.pickedRoutineIDs = ["push"]
        let adding = Task { await subject.addPicked(to: fixedNow) }
        try await server.waitForReads(2)
        let deadline = ContinuousClock.now + (isRefused ? workoutTestWaitLimit : .milliseconds(200))
        while subject.isSaving, ContinuousClock.now < deadline { await Task.yield() }
        #expect(subject.isSaving == !isRefused)
        await server.release(2)
        let notAdded = await adding.value
        #expect((notAdded != nil) == isRefused)
    }

    @Test("A read that fails late leaves what a newer one brought")
    func lateFailure() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.holdNext()
        await server.fail(thisWeek)
        let first = Task { await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today") }
        try await server.waitForReads(2)
        await server.recover()
        await subject.save(visit(exercise: 1, kilograms: 65), planID: "plan-today")
        try #require(subject.week?.asOf == fixedNow.addingTimeInterval(3))
        await server.release(2)
        await first.value
        #expect(subject.week?.asOf == fixedNow.addingTimeInterval(3) && subject.thisWeek != nil)
        #expect(subject.weekLoad == .ready)
    }

    @Test("An answer from before a change never stands as the week after it")
    func answerFromBeforeTheChange() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.holdNext()
        let pull = Task { await subject.refreshShown() }
        try await server.waitForReads(2)
        await server.fail(thisWeek)
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today")
        try #require(subject.week == nil)
        await server.release(2)
        await pull.value
        #expect(subject.week == nil && subject.thisWeek == nil)
        await server.recover()
        await subject.retryMissedRead()
        #expect(subject.week != nil && subject.thisWeek != nil)
    }

    @Test("The page a nudge opened closes rather than stand empty, once its week cannot be read again")
    func savedChangeOnANudgesPage() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.open(.init(nudge: .trainingDay, day: "2026-10-07", planID: "plan-today"))
        try #require(subject.nudgeDestination != nil)
        await server.fail(thisWeek)
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today")
        #expect(await server.plan?.overrides.count == 1)
        #expect(subject.nudgeDestination == nil)
    }

    @Test("A plan changed in another week has this one read too, which Your progress speaks from", arguments: [false, true])
    func changeInAnotherWeek(fails: Bool) async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await subject.showWeek(offset: 1)
        if fails { await server.fail(thisWeek) }
        await subject.remove(planID: "plan-next")
        try await server.waitForReads(4)
        #expect(await server.reads == [thisWeek, nextWeek, nextWeek, thisWeek])
        #expect(subject.weekOffset == 1 && subject.week?.from == date(nextWeek))
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while subject.thisWeek?.asOf == fixedNow.addingTimeInterval(1), ContinuousClock.now < deadline { await Task.yield() }
        // Read again, or gone: never this week as it was before the change.
        #expect(subject.thisWeek?.asOf == (fails ? nil : fixedNow.addingTimeInterval(4)))
        guard fails else { return }
        await server.recover()
        await subject.retryMissedRead()
        #expect(subject.thisWeek != nil && subject.weekOffset == 1)
    }

    @Test("A set changed before the account was switched is saved to the account it belongs to")
    func changeForTheLastAccount() async throws {
        let server = DrivenServer()
        let subject = store(server)
        let first = try #require(subject.connection)
        await subject.refreshWeek()
        subject.configure(.init(baseURL: first.baseURL, readKey: "read-b", writeKey: "write-b", scope: "player-b"))
        var isSaved = false
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today", for: first) { isSaved = $0 }
        #expect(isSaved)
        #expect(await server.changedWith == [first.writeKey])
        // None of it shows under the new account, not even that it is read.
        #expect(subject.plans.isEmpty && subject.actionMessage == nil)
        #expect(await server.reads == [thisWeek])
    }

    /// The alert for a key that may not write asks for a new one, and entering
    /// it closes the page.
    @Test("A change refused for its key goes out with the account's new one")
    func changeUnderANewKey() async throws {
        let server = DrivenServer()
        let subject = store(server)
        let full = try #require(subject.connection)
        let readOnly = XPForecastPhoneStore.Connection(baseURL: full.baseURL, readKey: full.readKey, writeKey: nil, scope: full.scope)
        subject.configure(readOnly)
        await subject.refreshWeek()
        subject.configure(full)
        var isSaved = false
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today", for: readOnly) { isSaved = $0 }
        #expect(isSaved)
        #expect(await server.changedWith == [full.writeKey])
    }

    @Test("Removing a session that has gone already is done")
    func removedElsewhere() async {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await server.refuseChanges(with: 404)
        await subject.remove(planID: "plan-today")
        #expect(subject.actionMessage == nil)
    }

    @Test("A change is worked into the month too, once it has been opened", arguments: [false, true])
    func changeInTheMonth(fails: Bool) async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        await subject.refreshMonth()
        if fails { await server.fail(october) }
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today")
        try await server.waitForReads(4)
        #expect(await server.reads == [thisWeek, october, thisWeek, october])
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while subject.month?.asOf == fixedNow.addingTimeInterval(2), ContinuousClock.now < deadline { await Task.yield() }
        // Read again, or gone: never the month as it was before the change.
        #expect(subject.month?.asOf == (fails ? nil : fixedNow.addingTimeInterval(4)))
    }

    @Test("A diary push tapped while another opens is still waiting once that one has")
    func diaryRouter() {
        let router = PhoneDiaryPushRouter()
        let first = DiaryTierPushPayload(diary: "legs", tier: .easy, diaryComplete: false)
        let second = DiaryTierPushPayload(diary: "cardio", tier: .medium, diaryComplete: false)
        router.pendingPush = second
        router.finish(first)
        #expect(router.pendingPush == second)
        router.finish(second)
        #expect(router.pendingPush == nil)
    }
}

@MainActor
final class XPForecastWordsTests: XCTestCase {
    /// The server answers 503 while the forecast is off and also whenever it
    /// is in trouble, so the words have to be true of both.
    func testAServerThatCannotAnswerIsNotCalledSwitchedOff() {
        XCTAssertEqual(XPForecastPhoneStore.message(SkillsAPIError.server(status: 503)),
                       "The XP forecast isn't available right now. Try again shortly.")
    }

    func testASessionWithNothingEstimatedSaysSoInsteadOfShowingANought() async throws {
        try ReleaseCheck.leavesOut("reads the words of a plan as it changes")
        let known = try WorkoutViewHost(XPForecastSessionEstimate(session: session(xp: 900, estimated: 1), size: 30))
        defer { known.close() }
        let figure = try await known.renderedText(test: self, name: "forecast-estimate-known", until: { $0.contains("900") })
        XCTAssertTrue(figure.contains("900"), figure)
        XCTAssertFalse(figure.contains("estimated"), figure)

        let unknown = try WorkoutViewHost(XPForecastSessionEstimate(session: session(xp: 0, estimated: 0), size: 30))
        defer { unknown.close() }
        let words = try await unknown.renderedText(test: self, name: "forecast-estimate-unknown", until: { $0.contains("not estimated") })
        XCTAssertTrue(words.contains("not estimated"), words)
        XCTAssertFalse(words.contains("0"), words)
    }

    private func session(xp: Double, estimated: Int) -> XPForecastSessionPayload {
        XPForecastSessionPayload(
            planID: "plan", routineID: "mobility", title: "Mobility", plannedAt: fixedNow, day: "2026-10-07",
            xp: xp, skills: [], muscleMemoryXP: 0, powerBefore: 35, powerAfter: 35, totalLevelBefore: 500, totalLevelAfter: 500,
            levelUps: [], nextLevels: [], kineticsForged: 0, topSkill: nil,
            coverage: .init(exerciseCount: 1, estimatedExerciseCount: estimated, isComplete: estimated == 1, notEstimated: []),
            assumptions: [], exercises: [], activities: [], scoringContext: nil)
    }
}

/// The page an exercise's sets are changed on.
@MainActor
final class XPForecastSetPageTests: XCTestCase {
    @Observable
    final class Shown {
        var session: XPForecastSessionPayload
        init(_ session: XPForecastSessionPayload) { self.session = session }
    }

    private struct Page: View {
        let store: XPForecastPhoneStore
        let shown: Shown
        var body: some View {
            NavigationStack { XPForecastSetScreen(store: store, session: shown.session, exerciseID: "bench") }
        }
    }

    /// Opened again before the last change had been worked out, it shows the change once it has.
    func testAPageLeftAloneFollowsThePlan() async throws {
        try ReleaseCheck.leavesOut("reads the words of a plan as it changes")
        let shown = Shown(try session(kilograms: 60))
        let host = try WorkoutViewHost(Page(store: store(DrivenServer()), shown: shown))
        defer { host.close() }
        let before = try await host.renderedText(test: self, name: "forecast-sets-before", until: { $0.contains("60") })
        XCTAssertTrue(before.contains("60") && !before.contains("85"), before)
        shown.session = try session(kilograms: 85)
        let after = try await host.renderedText(test: self, name: "forecast-sets-after", until: { $0.contains("85") })
        XCTAssertTrue(after.contains("85"), after)
    }

    private struct FromALink: View {
        let store: XPForecastPhoneStore
        let shown: Shown
        var body: some View {
            VStack(spacing: 0) {
                Text("Next: \(shown.session.title)")
                NavigationStack { XPForecastSessionScreen(store: store, session: shown.session) }
            }
        }
    }

    /// Home's links move on to the next session once today's is done. A page
    /// they opened stays with its own, and so do the changes made on it.
    func testAPageStaysWithTheSessionItWasOpenedFor() async throws {
        try ReleaseCheck.leavesOut("reads the words of a plan as it changes")
        let shown = Shown(try session(kilograms: 60))
        let host = try WorkoutViewHost(FromALink(store: store(DrivenServer()), shown: shown))
        defer { host.close() }
        let before = try await host.renderedText(test: self, name: "forecast-session-opened", until: { $0.contains("bench") })
        XCTAssertTrue(before.contains("bench"), before)
        shown.session = try session(kilograms: 60, planID: "plan-next", title: "Legs", exercise: "Squat")
        let after = try await host.renderedText(test: self, name: "forecast-session-link-moved-on", until: { $0.contains("next: legs") })
        XCTAssertTrue(after.contains("next: legs"), after)
        XCTAssertTrue(after.contains("bench") && !after.contains("squat"), after)
    }

    /// Its workout is in, so no forecast holds the session any more.
    func testAPageKeepsTheFiguresItsSessionWasLastReadWith() async throws {
        try ReleaseCheck.leavesOut("reads the words of a plan as it changes")
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        let session = try XCTUnwrap(subject.thisWeek?.sessions.first)
        let host = try WorkoutViewHost(NavigationStack { XPForecastSessionScreen(store: subject, session: session) })
        defer { host.close() }
        func shown(_ name: String, _ words: String) async throws -> String {
            try await host.renderedText(test: self, name: name, until: { $0.contains(words) })
        }
        let before = try await shown("forecast-session-as-opened", "900")
        XCTAssertTrue(before.contains("900"), before)
        await subject.save(visit(exercise: 0, kilograms: 62.5), planID: "plan-today")
        let changed = try await shown("forecast-session-changed", "950")
        XCTAssertTrue(changed.contains("950"), changed)
        await server.finishWorkout()
        await subject.refreshShown()
        XCTAssertFalse(subject.holds(planID: "plan-today"))
        let after = try await shown("forecast-session-finished", "950")
        XCTAssertTrue(after.contains("950") && !after.contains("900"), after)
    }

    /// The row that opened it goes once the exercise has a weight, and the link with it.
    func testASetPageFollowsThePlanWithoutItsLink() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await server.serve(try session(kilograms: 60))
        await subject.refreshWeek()
        let opened = try XCTUnwrap(subject.thisWeek?.sessions.first)
        let host = try WorkoutViewHost(NavigationStack { XPForecastSetScreen(store: subject, session: opened, exerciseID: "bench") })
        defer { host.close() }
        let before = try await host.renderedText(test: self, name: "forecast-sets-as-opened", until: { $0.contains("60") })
        XCTAssertTrue(before.contains("60") && !before.contains("85"), before)
        await server.serve(try session(kilograms: 85))
        await subject.refreshShown()
        let after = try await host.renderedText(test: self, name: "forecast-sets-read-again", until: { $0.contains("85") })
        XCTAssertTrue(after.contains("85"), after)
    }

    /// An iPad's window was made narrow while they were open in the planner's pane.
    func testSetsOpenWhilePlanningAreOpenInTheOtherLayoutToo() async throws {
        try ReleaseCheck.leavesOut("reads the words of a plan as it changes")
        let server = DrivenServer(), subject = store(server), place = ShellPlace()
        await server.serve(try session(kilograms: 60))
        // Home's own pages, as the app draws them.
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let home = PhoneHomeScreen(
            viewModel: .preview(), settings: fixture.settings, energyStore: .preview(snapshot: .initial()),
            history: fixture.history(api: ControlledWorkoutRead(workoutHistoryFixture())),
            syncStatus: PhoneWorkoutSyncStatusViewModel(settings: fixture.settings, cache: .syncStatus(rootURL: fixture.directory),
                                                        request: { _, _ in WorkoutSyncPayload(configured: true) }),
            unseenOutcomeCount: 0, openOutcomeInbox: {}, refreshWorkoutProgress: {}, forecast: subject)
        // Home connects the forecast to its own account, which ends whatever was open.
        home.syncForecast()
        await subject.refreshWeek()
        place.plan.open(on: fixedNow)
        _ = place.plan.arriveOnPad(scope: nil)
        place.plan.dayPage = .sets(planID: "plan-today", exerciseID: "bench")
        let page = HomePage(home: home, place: place.home, plan: place.plan, isOpen: true, openLog: { _ in })
        let host = try WorkoutViewHost(page.environment(place))
        defer { host.close() }
        let open = try await host.renderedText(test: self, name: "forecast-sets-from-planning", until: { $0.contains("your plan only") })
        XCTAssertTrue(open.contains("your plan only"), open)
        // Back leads to the session, not to the week.
        place.plan.dayPage = .session(planID: "plan-today")
        let back = try await host.renderedText(test: self, name: "forecast-session-from-planning", until: { $0.contains("level ups") })
        XCTAssertTrue(back.contains("level ups"), back)
    }

    /// The iPhone's Home opens the next session without choosing its day, and
    /// the iPad's week draws an open session in the day that is chosen.
    func testTheWeekBesideHomeShowsTheDayOfTheOpenSession() async throws {
        let server = DrivenServer(), subject = store(server), place = HomePlace()
        await server.serve(try session(kilograms: 60))
        await subject.refreshWeek()
        let friday = fixedNow.addingTimeInterval(2 * 86_400), today = subject.calendar.day(containing: fixedNow).start
        for path in [[HomeRoute.session(planID: "plan-today")], [.session(planID: "plan-today"), .sets(planID: "plan-today", exerciseID: "bench")]] {
            place.close()
            path.forEach(place.push)
            subject.selectedDay = friday
            place.matchDay(in: subject)
            XCTAssertEqual(subject.selectedDay, today)
            XCTAssertEqual(place.path, path)
        }
        // Friday is chosen while the week is planned: its sets lead back to the session's own day, the session alone gives way.
        subject.selectedDay = friday
        place.matchDay(in: subject, afterPlanning: true)
        XCTAssertEqual(subject.selectedDay, today)
        place.back()
        place.matchDay(in: subject, afterPlanning: true)
        XCTAssertEqual(place.path, [.session(planID: "plan-today")])
        subject.selectedDay = friday
        place.matchDay(in: subject, afterPlanning: true)
        XCTAssertEqual(subject.selectedDay, friday)
        XCTAssertTrue(place.path.isEmpty)
    }

    /// The Reset is in, and its forecast has not been worked out yet.
    func testAPageOpenedRightAfterAResetShowsTheRoutinesSets() async throws {
        let server = DrivenServer()
        let subject = store(server)
        await server.changeElsewhere()
        await server.serve(try session(kilograms: 85, routine: 60))
        await subject.refreshWeek()
        let opened = try XCTUnwrap(subject.thisWeek?.sessions.first)
        let bench = try XCTUnwrap(opened.exercises.first), found = try XCTUnwrap(opened.scoringContext?.exercises.first)
        var visit = XPForecastSetEdit(bench, sets: found.sets, routine: bench.routineSets)
        visit.reset()
        let reset = visit
        await server.holdNext()
        let saving = Task { await subject.save(reset, planID: "plan-today") }
        try await server.waitForReads(2)
        let host = try WorkoutViewHost(NavigationStack { XPForecastSetScreen(store: subject, session: opened, exerciseID: "bench") })
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "forecast-sets-after-reset", until: { $0.contains("60") })
        XCTAssertTrue(text.contains("60") && !text.contains("85"), text)
        await server.release(2)
        await saving.value
    }

    /// The week and the month are read at different times, so either may hold
    /// older figures than the other.
    func testAPageNeverGoesBackToOlderFigures() async throws {
        try ReleaseCheck.leavesOut("reads the words of a plan as it changes")
        for isWeekNewer in [true, false] {
            let server = DrivenServer()
            let subject = store(server)
            await subject.refreshWeek()
            if isWeekNewer { await subject.refreshMonth() }
            await server.changeElsewhere()
            if isWeekNewer { await subject.refreshWeek() } else { await subject.refreshMonth() }
            let session = try XCTUnwrap(subject.thisWeek?.sessions.first)
            let host = try WorkoutViewHost(NavigationStack { XPForecastSessionScreen(store: subject, session: session) })
            defer { host.close() }
            func assertShowsTheNewest(_ moment: String) async throws {
                let name = "forecast-session-\(isWeekNewer ? "week" : "month")-newer-\(moment)"
                let text = try await host.renderedText(test: self, name: name, until: { $0.contains("950") })
                XCTAssertTrue(text.contains("950") && !text.contains("900"), "\(name): \(text)")
            }
            try await assertShowsTheNewest("opened")
            await server.finishWorkout()
            await server.hold(.plans)
            let reread = Task { await subject.refreshShown() }
            // This week has been read again, and the month has not.
            try await server.waitUntilHeld(.plans)
            try await assertShowsTheNewest("week-read")
            await server.letGo(.plans)
            await reread.value
            try await assertShowsTheNewest("finished")
        }
    }

    private func session(kilograms: Double, planID: String = "plan-today", title: String = "Push A",
                         exercise: String = "Bench Press", routine: Double? = nil) throws -> XPForecastSessionPayload {
        let context = """
        {"scoringVersion": 7, "occurredAt": "2026-10-07T17:00:00.000Z", "bodyMassKilograms": 80, "energyMultiplier": 1,
         "totalsBefore": [], "rollingBests": [], "modifiers": [],
         "exercises": [{"id": "bench", "attribution": [{"skill": "chest", "share": 1}],
                        "sets": [{"weightKilograms": \(kilograms), "repetitions": 8, "kind": "normal"}]}]}
        """
        let set = XPForecastPlannedSetPayload(exerciseIndex: 0, setIndex: 0, weightKilograms: kilograms, repetitions: 8, kind: "normal",
                                              xp: 0, isScored: true, message: nil)
        return XPForecastSessionPayload(
            planID: planID, routineID: "push", title: title, plannedAt: fixedNow, day: "2026-10-07",
            xp: 0, skills: [], muscleMemoryXP: 0, powerBefore: 35, powerAfter: 35, totalLevelBefore: 500, totalLevelAfter: 500,
            levelUps: [], nextLevels: [], kineticsForged: 0, topSkill: nil,
            coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, isComplete: true, notEstimated: []), assumptions: [],
            exercises: [.init(exerciseID: "bench", title: exercise, xp: 0, skills: [], sets: [set], previous: nil,
                              routineSets: routine.map { [.init(weightKilograms: $0, repetitions: 8, kind: "normal")] })],
            activities: [], scoringContext: try APIJSONCoding.decode(XPForecastScoringContextPayload.self, from: Data(context.utf8)))
    }
}

/// A session whose routine was changed in Hevy after it was planned.
@MainActor
final class XPForecastChangedRoutineTests: XCTestCase {
    func testItsCardOffersToTakeTheChangesIn() async throws {
        try ReleaseCheck.leavesOut("reads the words of a plan as it changes")
        let server = DrivenServer()
        let subject = store(server)
        let host = try WorkoutViewHost(NavigationStack { XPForecastPlanScreen(store: subject, initialDay: fixedNow) }
            .environment(ShellPlace()))
        defer { host.close() }
        let before = try await host.renderedText(test: self, name: "forecast-plan-current", until: { $0.contains("remove") })
        XCTAssertTrue(before.contains("remove") && !before.contains("update"), before)
        await server.changeRoutine()
        await subject.refreshPlans()
        let behind = try await host.renderedText(test: self, name: "forecast-plan-behind",
                                                 until: { $0.contains("has changed") && $0.contains("update") })
        XCTAssertTrue(behind.contains("has changed") && behind.contains("update"), behind)
        await subject.refreshSource(planID: "plan-today")
        let after = try await host.renderedText(test: self, name: "forecast-plan-updated", until: { !$0.contains("update") })
        XCTAssertTrue(after.contains("remove") && !after.contains("update") && !after.contains("has changed"), after)
    }

    /// Its sets may be about to have other places. Home and the month lead to
    /// this page as well as the card.
    func testItsPageOffersNoSetsWhileTheChangesAreTakenIn() async throws {
        try ReleaseCheck.leavesOut("reads the words of a plan as it changes")
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        let session = try XCTUnwrap(subject.thisWeek?.sessions.first)
        let host = try WorkoutViewHost(NavigationStack { XPForecastSessionScreen(store: subject, session: session) })
        defer { host.close() }
        func shown(_ name: String, _ words: String) async throws -> String {
            let text = try await host.renderedText(test: self, name: name, until: { $0.contains(words) })
            XCTAssertTrue(text.contains(words), text)
            return text
        }
        _ = try await shown("forecast-session-to-update", "900")
        await server.holdNext()
        let updating = Task { await subject.refreshSource(planID: "plan-today") }
        try await server.waitForReads(2)
        let during = try await shown("forecast-session-updating", "working it out")
        XCTAssertFalse(during.contains("900"), during)
        await server.release(2)
        await updating.value
        let after = try await shown("forecast-session-updated", "900")
        XCTAssertFalse(after.contains("working it out"), after)
    }
}

/// What the screens say about a week or a month that is not this one.
@MainActor
final class XPForecastOtherPeriodTests: XCTestCase {
    private let nextWednesday = date("2026-10-14T12:00:00Z")

    // A period that cannot be read keeps its name, and with it the way to
    // another one.

    func testHomeKeepsTheNameOfAWeekItCannotRead() async throws {
        try ReleaseCheck.leavesOut("reads the words of a forecast that could not be read")
        let server = DrivenServer()
        let subject = store(server)
        subject.isHomeBlockOpen = true
        await subject.refreshWeek()
        await server.fail(lastWeek)
        await subject.showWeek(offset: -1)
        try await assertUnavailable(ScrollView { XPForecastHomeBlock(store: subject) }, "last week")
    }

    func testThePlanScreenKeepsTheNameOfAWeekItCannotRead() async throws {
        try ReleaseCheck.leavesOut("reads the words of a forecast that could not be read")
        let server = DrivenServer()
        await server.fail(nextWeek)
        try await assertUnavailable(XPForecastPlanScreen(store: store(server), initialDay: nextWednesday)
            .environment(ShellPlace()), "next week")
    }

    func testTheMonthScreenKeepsTheNameOfAMonthItCannotRead() async throws {
        try ReleaseCheck.leavesOut("reads the words of a forecast that could not be read")
        let server = DrivenServer()
        let subject = store(server)
        await server.fail(november)
        await subject.showMonth(offset: 1)
        try await assertUnavailable(XPForecastMonthScreen(store: subject), "no[vy]ember 2026")
    }

    /// The page as the smallest phone shows it, with a month still on its way.
    func testAMonthBeingReadSaysSoWithoutScrolling() async throws {
        try ReleaseCheck.leavesOut("reads the words of a forecast that could not be read")
        let server = DrivenServer()
        await server.holdNext()
        let page = NavigationStack { XPForecastMonthScreen(store: store(server)) }.frame(width: 335, height: 391)
        let host = try WorkoutViewHost(page.frame(maxHeight: .infinity, alignment: .center))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "forecast-month-on-its-way", until: { $0.contains("working it out") })
        XCTAssertTrue(text.contains("working it out"), text)
        await server.release(1)
    }

    /// The page behind the sets, once they were saved and the week could not
    /// be read again: its figures were worked out before the change.
    func testASessionThatCannotBeReadAgainSaysSoInPlaceOfItsOldFigures() async throws {
        try ReleaseCheck.leavesOut("reads the words of a forecast that could not be read")
        try await assertSaysItCannotBeReadAgain(offset: 0)
    }

    /// Opened from Your progress, while the strip is on another week.
    func testNorDoesOneOfThisWeekWithAnotherOnShow() async throws {
        try ReleaseCheck.leavesOut("reads the words of a forecast that could not be read")
        try await assertSaysItCannotBeReadAgain(offset: 1)
    }

    private func assertSaysItCannotBeReadAgain(offset: Int) async throws {
        let server = DrivenServer()
        let subject = store(server)
        await subject.refreshWeek()
        if offset != 0 { await subject.showWeek(offset: offset) }
        let session = try XCTUnwrap(subject.thisWeek?.sessions.first)
        let host = try WorkoutViewHost(NavigationStack { XPForecastSessionScreen(store: subject, session: session) })
        defer { host.close() }
        func shown(_ name: String, _ words: String) async throws -> String {
            try await host.renderedText(test: self, name: name, until: { $0.contains(words) })
        }
        let before = try await shown("forecast-session-\(offset)", "900")
        XCTAssertTrue(before.contains("900"), before)
        await server.fail(thisWeek)
        await subject.move(planID: "plan-today", to: fixedNow)
        let after = try await shown("forecast-session-not-read-again-\(offset)", "your plan was")
        XCTAssertTrue(after.contains("your plan was"), after)
        XCTAssertFalse(after.contains("900"), after)
        await server.recover()
        await subject.refreshShown()
        let again = try await shown("forecast-session-read-again-\(offset)", "900")
        XCTAssertTrue(again.contains("900") && !again.contains("your plan was"), again)
    }

    private func assertUnavailable(_ screen: some View, _ period: String) async throws {
        let host = try WorkoutViewHost(NavigationStack { screen })
        defer { host.close() }
        // The reader takes this face's V for a y.
        func shows(_ words: String, in text: String) -> Bool { text.range(of: words, options: .regularExpression) != nil }
        let failure = "forecast una[vy]ailable"
        let text = try await host.renderedText(test: self, name: "forecast-unavailable", until: {
            shows(period, in: $0) && shows(failure, in: $0)
        })
        XCTAssertTrue(shows(period, in: text), text)
        XCTAssertTrue(shows(failure, in: text), text)
    }

    /// The picker opens on a day of the week being planned, and its figures are
    /// that week's.
    func testThePickerHeadsTheWeekByTheDayBeingPlanned() async throws {
        try ReleaseCheck.leavesOut("reads the words of a plan as it changes")
        for (day, heading) in [(fixedNow, "this week"), (nextWednesday, "that week")] {
            let subject = planningStore(PlanningServer(knowsPastSessions: true))
            subject.configure(connection("player-a"))
            let host = try WorkoutViewHost(PlanChooser(store: subject, plan: PlanPlace(), day: day, make: nil, open: { _ in }, close: { _ in })
                .environment(\.pageIsInFront, true))
            defer { host.close() }
            let text = try await host.renderedText(test: self, name: "forecast-picker-\(heading)", until: { $0.contains(heading) })
            XCTAssertTrue(text.contains(heading), text)
        }
    }

    /// This week's plan raises Power to 36 on Thursday, and next week's then
    /// raises it to 37.
    func testTheRevealTellsOfTheWeekThatWasPlanned() async throws {
        try ReleaseCheck.leavesOut("waits for a plan's reveal to play")
        func standing(_ power: Int, _ total: Int) -> XPForecastStandingPayload { .init(power: power, totalLevel: total, skills: []) }
        func scenario(_ end: XPForecastStandingPayload) -> XPForecastScenarioPayload {
            .init(end: end, xpEarned: 0, xpEarnedBySkill: [], atrophy: 0, atrophyBySkill: [], kineticsForged: 0)
        }
        let pull = XPForecastSessionPayload(
            planID: "plan-pull", routineID: "pull", title: "Pull A", plannedAt: date("2026-10-14T17:00:00Z"), day: "2026-10-14",
            xp: 900, skills: [.init(skill: "back", xp: 900)], muscleMemoryXP: 0, powerBefore: 36, powerAfter: 37,
            totalLevelBefore: 505, totalLevelAfter: 509, levelUps: [], nextLevels: [], kineticsForged: 0, topSkill: "back",
            coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, isComplete: true, notEstimated: []), assumptions: [],
            exercises: [], activities: [], scoringContext: nil)
        let payload = XPForecastPayload(
            asOf: fixedNow, from: date(nextWeek), to: date("2026-10-18T23:00:00Z"), timeZone: london.identifier,
            periodStart: standing(36, 505), now: standing(35, 500), rest: scenario(standing(35, 500)),
            plan: scenario(standing(37, 509)), sessions: [pull], actualDays: [],
            nextPower: .init(power: 36, reachedAt: date("2026-10-08T17:00:00Z"), planID: "plan-thursday"),
            nextLevellingPlanID: nil, milestone: nil, assumptions: [], kineticsBalance: 0, kineticsRemainderXP: 0)
        let host = try WorkoutViewHost(PlayedReveal(payload: payload))
        defer { host.close() }
        // Its steps take a little over two seconds, and each picture that is read
        // holds them up.
        try await Task.sleep(for: .seconds(3))
        let text = try await host.renderedText(test: self, name: "forecast-reveal-next-week", until: {
            $0.contains("next wednesday") && $0.contains("36") && $0.contains("37")
        })
        XCTAssertNotNil(text.range(of: "power[,.]?\\s*next wednesday", options: .regularExpression), text)
        XCTAssertTrue(text.contains("36") && text.contains("37"), text)
        XCTAssertFalse(text.contains("35"), text)
    }

    /// What an iPad was still adding can reach the week while it plays out.
    func testTheRevealPlaysOnWhenItsWeekGainsADay() async throws {
        try ReleaseCheck.leavesOut("waits for a plan's reveal to play")
        let week = GrowingWeek(training: ["2026-10-07"])
        let host = try WorkoutViewHost(GrowingReveal(week: week))
        defer { host.close() }
        func played(_ step: Int) async throws {
            let deadline = ContinuousClock.now + workoutTestWaitLimit
            while week.step < step {
                guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        try await played(3)
        week.payload = GrowingWeek.payload(training: ["2026-10-07", "2026-10-09"])
        // Continue lights up two steps after the last of the days.
        try await played(4)
    }

    @MainActor @Observable
    final class GrowingWeek {
        var payload: XPForecastPayload
        var step = 0

        init(training days: [String]) { payload = Self.payload(training: days) }

        static func payload(training days: [String]) -> XPForecastPayload {
            let still = XPForecastScenarioPayload(end: standing(500), xpEarned: 0, xpEarnedBySkill: [], atrophy: 0, atrophyBySkill: [],
                                                  kineticsForged: 0)
            let sessions = days.map { day in
                XPForecastSessionPayload(
                    planID: "plan-\(day)", routineID: "push", title: "Push A", plannedAt: date("\(day)T17:00:00Z"), day: day, xp: 900,
                    skills: [.init(skill: "chest", xp: 900)], muscleMemoryXP: 0, powerBefore: 35, powerAfter: 35, totalLevelBefore: 500,
                    totalLevelAfter: 500, levelUps: [], nextLevels: [], kineticsForged: 0, topSkill: "chest",
                    coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, isComplete: true, notEstimated: []), assumptions: [],
                    exercises: [], activities: [], scoringContext: nil)
            }
            return XPForecastPayload(asOf: fixedNow, from: date(thisWeek), to: date(nextWeek), timeZone: london.identifier,
                                     periodStart: standing(500), now: standing(500), rest: still, plan: still, sessions: sessions,
                                     actualDays: [], nextPower: nil, nextLevellingPlanID: nil, milestone: nil, assumptions: [],
                                     kineticsBalance: 0, kineticsRemainderXP: 0)
        }
    }

    private struct GrowingReveal: View {
        @Bindable var week: GrowingWeek

        var body: some View {
            XPForecastRevealScreen(payload: week.payload, calendar: .init(timeZone: london), step: $week.step, finish: {})
        }
    }

    /// The page it covers keeps how far it has played.
    private struct PlayedReveal: View {
        let payload: XPForecastPayload
        @State private var step = 0

        var body: some View {
            XPForecastRevealScreen(payload: payload, calendar: .init(timeZone: london), step: $step, finish: {})
        }
    }
}

@Suite("Rival training in the forecast")
struct RivalForecastTests {
    @Test("A preview never promises a race, a completed day uses past tense and a pause hides both")
    func schedule() throws {
        let calendar = XPForecastCalendar(timeZone: london)
        let career = RivalCareer(seed: 12, daysPerWeek: 7, weeklyXP: 0, levels: [], difficulty: .normal)
        var season = career.season
        season.plan = career.forecast(from: fixedNow, days: 42)
        let entry = try #require(season.plan?.first(where: { $0.activity != nil }))
        let activity = try #require(entry.activity)
        let week = calendar.week(containing: entry.date)[0].start
        func day(_ count: Int, state: RivalSettings.State = .active, now: Date = fixedNow,
                 confirmed: Date? = nil) -> RivalForecastDay? {
            var profile = RivalProfile(settings: .init(state: state, name: "Flint", weeklyLimit: 1),
                                       weekStart: week, trainingDays: [], meetingsThisWeek: count, season: season)
            profile.confirmedTrainingDay = confirmed
            return RivalForecastDay(profile, date: entry.date, today: now, calendar: calendar)
        }
        func outing(_ kind: ActivityType?) -> XPForecastSessionPayload {
            .init(planID: "outing", routineID: nil, title: "Run", plannedAt: entry.date, day: "",
                  xp: 100, skills: [], muscleMemoryXP: 0, powerBefore: 1, powerAfter: 1,
                  totalLevelBefore: 15, totalLevelAfter: 15, levelUps: [], nextLevels: [], kineticsForged: 0,
                  topSkill: nil, coverage: .init(exerciseCount: 0, estimatedExerciseCount: 0, isComplete: true,
                                                notEstimated: []), assumptions: [], exercises: [],
                  activities: [.init(title: "Run", xp: 100, skills: [], activity: kind)], scoringContext: nil)
        }
        #expect(day(0)?.suggestion(for: outing(activity)) == nil)
        #expect(day(0)?.suggestion(for: outing(.yoga)) == nil)
        #expect(day(0)?.suggestion(for: outing(nil)) == nil)
        #expect(day(1)?.headline.hasPrefix("Flint trains") == true)
        #expect(day(1)?.suggestion(for: outing(activity)) == nil)
        #expect(day(0, state: .paused) == nil)
        #expect(day(0, now: entry.date.addingTimeInterval(90000)) == nil)
        #expect(day(1, confirmed: entry.date)?.headline == "Trained with Flint")
    }
}
