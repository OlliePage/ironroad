#if DEBUG
import Foundation
import IronroadCore

/// The boards of the one routine screen (`design/concepts/2026-12-28-one-routine-screen`):
/// the same routines for TRAIN and for the week, with what each is drawn as
/// worth. The screens are the app's own, and so are their readers: only the
/// answers of the server are written here.
enum ChooserBoards {
    /// 18:04 on Monday 28 December 2026, the day they are drawn for, and that day's beginning.
    static let instant: TimeInterval = 1_798_481_040
    static let monday = Date(timeIntervalSince1970: 1_798_416_000)
    private static let evening = Date(timeIntervalSince1970: instant + 60)

    private static let board = TrainFixture.board
    static let isOn = board?.isOfRoutines == true

    // MARK: - The routines

    private struct Row {
        let id: String, title: String
        /// Its exercises, and how many of them the forecast knows.
        let count: Int, known: Int
        let xp: Double
        var skills: [Skill] = []
        let sets: Int, minutes: Int
        /// When it was last done and what it paid then.
        var done: (at: String, xp: Double)?

        var estimate: XPForecastRoutineEstimatePayload {
            .init(xp: xp, coverage: .init(exerciseCount: count, estimatedExerciseCount: known, isComplete: known == count, notEstimated: []),
                  topSkill: known == 0 ? nil : skills.first?.rawValue)
        }
    }

    private static let legs = Row(id: "d6", title: "Day 6: Legs (Size)", count: 7, known: 0, xp: 0, skills: [.quads, .hamstrings, .calves], sets: 24, minutes: 78)
    private static let pull = Row(id: "d5", title: "Day 5: Pull (Size)", count: 8, known: 4, xp: 13_010, skills: [.back, .biceps, .forearms], sets: 26, minutes: 71)
    private static let reintro = Row(id: "re", title: "Reintro – Full Body A (4 to 6 weeks)", count: 6, known: 6, xp: 42_646,
                                     skills: [.back, .shoulders, .glutes], sets: 18, minutes: 57, done: (at: "2026-12-22T17:30:00Z", xp: 42_646))

    /// In the order of the list.
    private static let rows: [Row] = {
        var rows = [
            legs, pull,
            Row(id: "d4", title: "Day 4: Push (Size)", count: 6, known: 2, xp: 4_902, skills: [.chest, .shoulders, .triceps], sets: 20, minutes: 62),
            Row(id: "d3", title: "Day 3: Zone 2 Cardio", count: 3, known: 0, xp: 0, skills: [.endurance], sets: 3, minutes: 45),
            Row(id: "d2", title: "Day 2: Lower (Strength)", count: 5, known: 5, xp: 22_104, skills: [.glutes, .quads, .hamstrings], sets: 17, minutes: 64),
            Row(id: "d1", title: "Day 1: Upper (Strength)", count: 7, known: 6, xp: 19_983, skills: [.back, .chest, .shoulders], sets: 23, minutes: 75),
            Row(id: "pw", title: "Pre-Workout Dynamic Stretches", count: 6, known: 1, xp: 2_550, skills: [.back], sets: 6, minutes: 10),
            reintro,
            Row(id: "fb", title: "Full Body", count: 9, known: 9, xp: 48_210, skills: [.quads, .back, .chest], sets: 27, minutes: 90, done: (at: "2026-12-26T10:00:00Z", xp: 48_210)),
        ]
        guard isAfterUpdate else { return rows }
        rows.insert(Row(id: "a1", title: "Day 7: Arms (Size)", count: 5, known: 5, xp: 14_870, skills: [.biceps, .triceps, .forearms], sets: 18, minutes: 52), at: 0)
        rows.insert(Row(id: "a2", title: "Deload: Full Body", count: 6, known: 6, xp: 21_300, skills: [.quads, .back, .chest], sets: 12, minutes: 38), at: 8)
        return rows
    }()

    private static var isAfterUpdate: Bool { board == .update || board == .padUpdate }
    /// Hevy has a newer version of `newerID`, and the player's own is another by now.
    static let hasNewer = [TrainFixture.Board.update, .padUpdate, .newer, .hevysVersion, .padNewer, .padHevysVersion].contains(board)
    static let newerID = reintro.id
    /// What reading Hevy again brings.
    static let update = RoutineUpdate(added: ["a1", "a2"], updated: 1, newer: 1)

    static let folders: [(id: Int, title: String)] = [(7, "Opus 5.5"), (-1, "Winter block")]
    static let places: [String: Int] = {
        var places = Dictionary(uniqueKeysWithValues: ["a1", "d6", "d5", "d4", "d3", "d2", "d1", "pw"].map { ($0, 7) })
        // Only where a routine is moved is there anything in the other folder.
        if board == .folders || board == .padFolders { places["fb"] = -1 }
        return places
    }()

    /// What is planned for the Monday.
    private static let planned: Row? = switch board {
    case .trainRoutines, .noSignal, .routineInTrain, .padTrainRoutines, .padRecord, .planAdded: pull
    case .update, .padUpdate, .padHevysVersion: reintro
    default: nil
    }

    // MARK: - What each brings

    /// Of the two whose pages are opened. Back and Biceps reach their next levels by both.
    private static let gains: [String: [Skill: Double]] = [
        pull.id: [.back: 7_400, .biceps: 3_900, .forearms: 1_710],
        reintro.id: [.back: 9_800, .shoulders: 8_600, .glutes: 7_400, .quads: 5_000, .chest: 4_600, .triceps: 3_000, .hamstrings: 2_000, .biceps: 1_500, .core: 746],
        "hevys": [.back: 9_800, .shoulders: 8_600, .glutes: 8_400, .quads: 6_200, .chest: 4_600, .triceps: 3_000, .hamstrings: 2_000, .biceps: 1_520],
    ]
    private static let inReach: [XPForecastLevelUpPayload] = [.init(skill: Skill.back.rawValue, from: 58, to: 59), .init(skill: Skill.biceps.rawValue, from: 41, to: 42)]

    private static let record = TrainRecordInReach(templateID: "6A6C31A5", title: "Lat Pulldown", weightKilograms: 60, repetitions: 11)

    static let levels: [(skill: Skill, level: Int, xpLeft: Int)] = {
        let drawn: [(skill: Skill, level: Int, xpLeft: Int)] = [(.back, 58, 1_997), (.biceps, 41, 1_454), (.endurance, 61, 30_300), (.chest, 50, 9_000),
                                                                (.quads, 52, 9_500), (.glutes, 51, 9_000)]
        return drawn + Skill.allCases.filter { skill in !drawn.contains { $0.skill == skill } }.map { ($0, 45, 5_000) }
    }()

    private static func lift(_ id: String, _ name: String, _ count: Int, _ kilograms: Double, _ repetitions: Int, _ skills: [Skill]) -> TrainBoards.Lift {
        // The first is what it is for.
        let shares = skills.enumerated().map { (skill: $0.element, share: $0.offset == 0 ? 1.0 : 0.4) }
        return TrainBoards.Lift(id: id, name: name, best: kilograms * 1.4, shares: shares, targets: TrainBoards.sets(count, kilograms, repetitions))
    }

    private static let pullLifts: [TrainBoards.Lift] = [
        lift("55E6546F", "Bent Over Row", 4, 70, 8, [.back, .biceps, .forearms]),
        lift("6A6C31A5", "Lat Pulldown", 4, 60, 10, [.back, .biceps, .forearms]),
        lift("F1D60854", "Seated Cable Row - Bar Grip", 3, 55, 10, [.back, .biceps, .forearms]),
        lift("D2387AB1", "Straight Arm Lat Pulldown", 3, 25, 12, [.back]),
        lift("BE640BA0", "Face Pull", 3, 20, 15, [.back]),
        lift("A5AC6449", "Bicep Curl", 3, 30, 10, [.biceps, .forearms]),
        lift("7E3BC8B6", "Hammer Curl", 3, 14, 10, [.biceps, .forearms]),
        lift("112FC6B7", "Reverse Curl", 3, 20, 12, [.forearms, .biceps]),
    ]

    private static func reintroLifts(gobletSets: Int = 3) -> [TrainBoards.Lift] {
        [
            lift("3D0C7C75", "Goblet Squat", gobletSets, 24, 10, [.quads, .glutes]),
            lift("79D0BB3A", "Bench Press", 3, 60, 8, [.chest, .triceps, .shoulders]),
            lift("6A6C31A5", "Lat Pulldown", 3, 55, 10, [.back, .biceps]),
            lift("72CFFAD5", "Romanian Deadlift", 3, 24, 10, [.hamstrings, .glutes]),
            lift("878CD1D0", "Shoulder Press", 3, 18, 10, [.shoulders, .triceps]),
        ]
    }

    /// START's answer for a routine, whose shares are set so that the app's own
    /// scorer comes to what each skill is drawn as worth.
    private static func start(_ row: Row, _ lifts: [TrainBoards.Lift], worth: [Skill: Double], minutes: Int? = nil) -> TrainStartPayload {
        func made(_ lifts: [TrainBoards.Lift]) -> TrainStartPayload {
            TrainBoards.payload(lifts, id: row.id, title: row.title, lastXP: row.done?.xp, levels: levels, recentSeconds: [Double(minutes ?? row.minutes) * 60])
        }
        var lifts = lifts
        // Once would do, but for a skill that is so far behind that it is paid more until it has caught up.
        for _ in 0..<2 {
            let start = made(lifts), plan = RoutinePlan(start, document: start.routine, at: start.figures.player.instant)
            var scale: [Skill: Double] = [:]
            for (skill, xp) in plan.skills where xp > 0 { scale[skill] = (worth[skill] ?? 0) / xp }
            for index in lifts.indices {
                lifts[index].shares = lifts[index].shares.map { (skill: $0.skill, share: $0.share * (scale[$0.skill] ?? 1)) }
            }
        }
        return made(lifts)
    }

    /// Hevy's own, as it came.
    static let dayFive = start(pull, pullLifts, worth: gains[pull.id] ?? [:])
    static let fullBody: TrainStartPayload = {
        let hold = LoggedSet(kind: "normal", durationSeconds: 45)
        let plank = TrainBoards.Lift(id: "C6C9B8A0", name: "Plank", kind: .timed, best: 110, shares: [(.core, 1)], targets: [hold, hold, hold])
        return start(reintro, reintroLifts() + [plank], worth: gains[reintro.id] ?? [:])
    }()
    /// Hevy's newer version of it: a set more of the first, and curls for the hold.
    static let hevys = start(reintro, reintroLifts(gobletSets: 4) + [lift("37FCC2BB", "Bicep Curl", 3, 12, 12, [.biceps])], worth: gains["hevys"] ?? [:], minutes: 60)

    // MARK: - TRAIN's answers

    /// Nil for any of those with no page on a board.
    static func start(routine id: String) -> TrainStartPayload? { [dayFive, fullBody].first { $0.routineID == id } }

    static func start(plan id: String) -> TrainStartPayload? {
        guard let planned, id == planID(planned), let whole = start(routine: planned.id) else { return nil }
        return TrainStartPayload(schemaVersion: whole.schemaVersion, routineID: whole.routineID, title: whole.title, exercises: whole.exercises,
                                 figures: whole.figures, lastXP: whole.lastXP, recentSeconds: whole.recentSeconds, planID: id)
    }

    private static func planID(_ row: Row) -> String { "plan-\(row.id)" }

    static let home: TrainHomePayload = {
        let cards = rows.map { row -> TrainRoutineCard in
            TrainRoutineCard(routineID: row.id, title: row.title, folderTitle: nil, source: hasNewer && row.id == newerID ? "ironroad" : "hevy",
                             exerciseCount: row.count, setCount: row.sets, minutes: row.minutes, lastXP: row.done?.xp,
                             lastDoneAt: row.done.flatMap { date($0.at) }, skills: row.skills.map(\.rawValue),
                             templateIDs: start(routine: row.id)?.exercises.map(\.templateID) ?? [], inReach: gains[row.id] == nil ? [] : inReach,
                             recordInReach: board == .padRecord && row.id == pull.id ? record : nil)
        }
        let plans = planned.map { [TrainPlannedToday(planID: planID($0), routineID: $0.id, title: $0.title, xp: $0.xp, plannedAt: evening)] }
        return TrainHomePayload(schemaVersion: 1, parts: .init(TrainFixture.photograph?.isOnPad == true ? [.lift, .run, .machines] : [.lift, .run]), suggested: nil, routines: cards, problem: nil, fetchedAt: TrainFixture.instant,
                                planned: plans ?? [])
    }()

    private static func date(_ words: String) -> Date? { ISO8601DateFormatter().date(from: words) }

    // MARK: - The week's answers

    /// The week's own store, with the routines, the plan and the past sessions of
    /// a board. Nil for any other. Nothing of it is kept from one launch to the next.
    @MainActor
    static func makeWeek() -> XPForecastPhoneStore? {
        guard isOn, let london = TimeZone(identifier: "Europe/London") else { return nil }
        let name = "ironroad-train-fixture-week", connection = XPForecastDemo.connection
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defaults.set(true, forKey: XPForecastPhoneStore.hasPlannedKey(scope: connection.scope))
        let store = XPForecastPhoneStore(timeZone: london, defaults: defaults, now: { TrainFixture.instant }, makeClient: { connection in
            SkillsAPIClient(baseURL: connection.baseURL, readKey: connection.readKey, appWriteKey: connection.writeKey,
                            transport: { try respond(to: $0) })
        })
        store.configure(connection)
        store.hasSeenReveal = true
        // Both are drawn with the folder open: one with a tick in it, one with the list part way down.
        if board == .planRoutines { store.pickedRoutineIDs = [pull.id] }
        if board == .planRoutines || board == .trainLongest { store.toggleFolder(XPForecastFolderFolding.key(forFolderID: 7)) }
        return store
    }

    /// Planning is a page over Home, open from the first.
    @MainActor
    static func arrange(_ plan: PlanPlace) {
        guard let board, board.plansTheDay else { return }
        plan.open(on: monday)
        guard board != .planAdded else { return }
        // Its tick is there from the first (`makeWeek`).
        plan.pick(for: monday, in: nil)
        guard board != .planRoutines else { return }
        plan.list = .exercises
        if board == .planBike {
            var aim = RunAim()
            aim.kind = .init(activity: .cycling, isIndoor: true)
            (aim.choice, aim.target) = (.time, .seconds(1_200))
            plan.exercise = PlanPlace.OpenExercise(aim: aim, day: monday)
        }
    }

    private static func respond(to request: URLRequest) throws -> (Data, URLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func asked(_ name: String) -> Date? { query.first { $0.name == name }?.value.flatMap(date) }
        let path = url.path.split(separator: "/").joined(separator: "/")
        let body: Data? = switch path {
        case "forecast":
            if let from = asked("from"), let to = asked("to") { try APIJSONCoding.encode(week(from: from, to: to)) } else { nil }
        case "forecast/routines", "forecast/routines/refresh": try APIJSONCoding.encode(library)
        case "forecast/plans" where request.httpMethod == "GET": try APIJSONCoding.encode(XPForecastPlanListPayload(plans: plans))
        case "forecast/past-sessions": try APIJSONCoding.encode(XPForecastPastSessionListPayload(sessions: past, days: 90))
        // By the time alone, for this bike has never told how hard it was ridden.
        case "forecast/exercise":
            try APIJSONCoding.encode(XPForecastRoutineEstimatePayload(
                xp: 3_070, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, isComplete: true, notEstimated: []), topSkill: Skill.endurance.rawValue))
        default: nil
        }
        return (body ?? Data(), HTTPURLResponse(url: url, statusCode: body == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!)
    }

    private static var library: XPForecastRoutineLibraryPayload {
        func shelf(_ id: Int?, _ title: String) -> XPForecastRoutineFolderPayload {
            XPForecastRoutineFolderPayload(folderID: id, title: title, routines: rows.filter { places[$0.id] == id }.map { row in
                .init(id: row.id, title: row.title, revision: "one", exerciseCount: row.count, estimate: row.estimate, isFromHevy: true,
                      isNewerInHevy: hasNewer && row.id == newerID)
            })
        }
        let xp = planned?.xp ?? 0, shelves = folders.map { shelf($0.id, $0.title) } + [shelf(nil, "No folder")]
        return XPForecastRoutineLibraryPayload(
            // A minute ago, but for the two on which Hevy has just been read.
            fetchedAt: TrainFixture.instant.addingTimeInterval(isAfterUpdate ? 0 : -60), problem: nil, folders: shelves.filter { !$0.routines.isEmpty },
            weekXP: xp, weekKinetics: Int64(xp / 4_000), weekKineticsRemainderXP: 0, update: isAfterUpdate ? update : nil, takesExercises: true, takesLifts: true)
    }

    private static var plans: [XPForecastPlanPayload] {
        planned.map { row in
            [XPForecastPlanPayload(id: planID(row), routineID: row.id, routineTitle: row.title, folderTitle: folders.first { $0.id == places[row.id] }?.title,
                                   sourceRevision: "one", plannedAt: evening, timeZone: "Europe/London", day: "2026-12-28", overrides: [], source: .current,
                                   createdAt: TrainFixture.instant, updatedAt: TrainFixture.instant)]
        } ?? []
    }

    private static var past: [XPForecastPastSessionPayload] {
        func session(_ id: String, _ title: String, _ at: String, xp: Double, _ skill: Skill, exercises: Int? = nil, seconds: Double? = nil,
                     metres: Double? = nil) -> XPForecastPastSessionPayload {
            let count = exercises ?? 1
            return XPForecastPastSessionPayload(
                id: (exercises == nil ? "activity:" : "workout:") + id, source: exercises == nil ? .activity : .workout, title: title, occurredAt: date(at) ?? monday,
                exerciseCount: exercises, activeSeconds: seconds, distanceMetres: metres,
                estimate: .init(xp: xp, coverage: .init(exerciseCount: count, estimatedExerciseCount: count, isComplete: true, notEstimated: []), topSkill: skill.rawValue))
        }
        return [
            session("p1", "Full Body", "2026-12-26T10:00:00Z", xp: 48_210, .quads, exercises: 9),
            session("p2", "Running", "2026-12-24T07:00:00Z", xp: 6_120, .endurance, seconds: 1_860, metres: 5_200),
            session("p3", reintro.title, "2026-12-22T17:30:00Z", xp: 42_646, .back, exercises: 6),
            session("p4", "Swimming", "2026-12-21T18:00:00Z", xp: 5_480, .endurance, seconds: 1_680, metres: 1_200),
        ]
    }

    /// Any week or month: Power stays at 40, and the Monday has what is planned.
    private static func week(from: Date, to: Date) -> XPForecastPayload {
        let total = levels.reduce(0) { $0 + $1.level }
        func standing(raised: Int) -> XPForecastStandingPayload {
            XPForecastStandingPayload(power: 40, totalLevel: total + raised, skills: levels.map { level in
                let floor = Double(LevelCurve.xp(forLevel: level.level)), goal = Double(LevelCurve.xp(forLevel: level.level + 1))
                let xp = goal - Double(level.xpLeft)
                return .init(skill: level.skill.rawValue, level: level.level, xp: xp, xpToNextLevel: Double(level.xpLeft), progress: (xp - floor) / (goal - floor))
            })
        }
        let sessions = planned.map { [session($0, total: total)] } ?? [], isIn = (from..<to).contains(evening), xp = isIn ? planned?.xp ?? 0 : 0
        func scenario(_ xp: Double, raised: Int) -> XPForecastScenarioPayload {
            .init(end: standing(raised: raised), xpEarned: xp, xpEarnedBySkill: [], atrophy: 0, atrophyBySkill: [], kineticsForged: Int64(xp / 4_000))
        }
        return XPForecastPayload(
            asOf: TrainFixture.instant, from: from, to: to, timeZone: "Europe/London", periodStart: standing(raised: 0), now: standing(raised: 0),
            rest: scenario(0, raised: 0), plan: scenario(xp, raised: xp > 0 ? inReach.count : 0), sessions: isIn ? sessions : [], actualDays: [], nextPower: nil,
            nextLevellingPlanID: isIn ? sessions.first?.planID : nil, milestone: nil, assumptions: [], kineticsBalance: 12, kineticsRemainderXP: 0)
    }

    private static func session(_ row: Row, total: Int) -> XPForecastSessionPayload {
        let raised = (gains[row.id] ?? [:]).sorted { ($1.value, $0.key.rawValue) < ($0.value, $1.key.rawValue) }
        // Back goes 1,997 XP to its next level, and the rest of what it is given towards the one after.
        let span = Double(LevelCurve.xp(forLevel: 60) - LevelCurve.xp(forLevel: 59)), beyond = (raised.first?.value ?? 0) - 1_997
        return XPForecastSessionPayload(
            planID: planID(row), routineID: row.id, title: row.title, plannedAt: evening, day: "2026-12-28", xp: row.xp,
            skills: raised.map { .init(skill: $0.key.rawValue, xp: $0.value) }, muscleMemoryXP: 0, powerBefore: 40, powerAfter: 40, totalLevelBefore: total,
            totalLevelAfter: total + inReach.count, levelUps: inReach, nextLevels: [.init(skill: Skill.back.rawValue, level: 60, xpRemaining: span - beyond, repeats: nil)],
            kineticsForged: Int64(row.xp / 4_000), topSkill: Skill.back.rawValue, coverage: row.estimate.coverage, assumptions: [], exercises: [], activities: [],
            scoringContext: nil)
    }
}

extension TrainFixture.Board {
    /// Its routines and its week are in `ChooserBoards`.
    var isOfRoutines: Bool {
        plansTheDay || [.trainRoutines, .noSignal, .trainLongest, .routineInTrain, .padTrainRoutines, .padRecord, .update, .padUpdate, .newer, .hevysVersion, .folders,
                        .padNewer, .padHevysVersion, .padFolders, .exercises, .padExercises].contains(self)
    }

    /// Opened from the Monday in the week, and not from TRAIN.
    var plansTheDay: Bool { [.planRoutines, .planAdded, .planExercises, .planBike].contains(self) }
}
#endif
