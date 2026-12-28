#if DEBUG
import Foundation
import IronroadCore

/// TRAIN on the Watch without a server, a Health store or a gym: for the
/// tests, and for photographs. Every XP figure is worked out by the app's own scorer.
@MainActor
final class WatchTrainPractice {
    enum Answer { case pending, noSignal, alreadyInLog, refusedKey }

    /// 18:04 on the day the boards are drawn for.
    static let instant = Date(timeIntervalSince1970: 1_798_394_640)

    var now = WatchTrainPractice.instant
    var answer = Answer.pending
    var hasSignal = true
    var parts: TrainParts = .init([.lift, .watch])
    var titles = ["push-a": "Push A", "pull-b": "Pull B", "legs": "Legs", "shoulders": "Shoulders, Arms and a Bit of Core"]
    var order = ["push-a", "pull-b", "legs", "shoulders"]
    var obstacle: WatchNotSent?
    var result: ProgressionInboxItem?
    private(set) var sent: [LoggedWorkoutSubmission] = []
    private(set) var haptics: [WatchOutcomeHaptic] = []
    private(set) var claims: Set<String> = []
    private(set) var seen: [String] = []
    private(set) var sleeps: [(until: Date, wake: CheckedContinuation<Void, any Error>)] = []
    let session = ScriptedWatchSession()
    let alert = Alert()
    let files: LiveWorkoutFiles
    private let folder: URL
    private let defaults: UserDefaults

    final class Alert: RestAlerting {
        private(set) var endsAt: Date?
        func set(endsAt: Date, title: String, body: String) { self.endsAt = endsAt }
        func cancel() { endsAt = nil }
    }

    init() {
        let name = "watch-train-practice-" + UUID().uuidString
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        files = LiveWorkoutFiles(directory: folder)
        defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
    }

    /// Made twice from one of these, the second is the app opened again.
    func make() -> WatchTrain {
        let client = SkillsAPIClient(baseURL: URL(string: "https://ironroad-watch-practice.invalid")!, readKey: "practice", appWriteKey: "practice",
                                     transport: { [weak self] request in try await self?.respond(to: request) ?? (Data(), URLResponse()) })
        let session = session
        let alert = WatchRestAlert(local: alert, isAwake: { session.state == .running }, now: { [weak self] in self?.now ?? Date() })
        let store = LiveWorkoutStore(.init(client: { client }, scope: { "practice" }, energy: { nil }, now: { [weak self] in self?.now ?? Date() },
                                           isReady: true, canLog: true, defaults: defaults, files: files, restAlert: alert,
                                           figuresWait: .milliseconds(200)))
        return WatchTrain(store: store, session: session, restAlert: alert, services: .init(
            now: { [weak self] in self?.now ?? Date() },
            sleep: { [weak self] in try await self?.sleep($0) },
            scope: { "practice" },
            haptic: { [weak self] in self?.haptics.append($0) },
            claim: { [weak self] in self?.claims.insert($0) },
            release: { [weak self] in self?.claims.remove($0) },
            find: { [weak self] _ in self?.result },
            markSeen: { [weak self] in self?.seen.append($0.id) },
            obstacle: { [weak self] in self?.obstacle }))
    }

    /// Nothing sleeps for real: the test moves the clock.
    private func sleep(_ duration: Duration) async throws {
        let until = now.addingTimeInterval(duration / .seconds(1))
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { sleeps.append((until, $0)) }
        } onCancel: { Task { @MainActor in self.wake(cancelled: until) } }
    }

    private func wake(cancelled until: Date) {
        guard let index = sleeps.firstIndex(where: { $0.until == until }) else { return }
        sleeps.remove(at: index).wake.resume(throwing: CancellationError())
    }

    /// The time goes on, and whatever slept until then wakes.
    func pass(_ seconds: TimeInterval) async {
        now += seconds
        let due = sleeps.filter { $0.until <= now }
        sleeps.removeAll { $0.until <= now }
        due.forEach { $0.wake.resume() }
        for _ in 0..<40 { await Task.yield() }
    }

    // MARK: - The server

    private func respond(to request: URLRequest) throws -> (Data, URLResponse) {
        guard hasSignal, let url = request.url else { throw URLError(.notConnectedToInternet) }
        let path = url.path.split(separator: "/").map(String.init)
        func reply(_ status: Int, _ data: Data = Data()) -> (Data, URLResponse) {
            (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        if request.httpMethod == "POST", path == ["train", "workouts"] {
            let workout = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: request.httpBody ?? Data())
            switch answer {
            case .noSignal: throw URLError(.notConnectedToInternet)
            case .refusedKey: return reply(401)
            case .alreadyInLog where !workout.keepBoth:
                return try reply(409, APIJSONCoding.encode(AlreadyInLogPayload(
                    error: .init(code: "already_in_log", message: "Already in your Log."), workoutID: "push-a", title: workout.title,
                    startedAt: workout.startedAt, endedAt: workout.endedAt.addingTimeInterval(-60))))
            case .alreadyInLog, .pending:
                sent.append(workout)
                return try reply(200, APIJSONCoding.encode(LoggedWorkoutReceipt(
                    schemaVersion: 1, workoutID: LoggedWorkouts.workoutID(for: workout.id), state: .pending, duplicate: false, resultID: nil)))
            }
        }
        if path == ["train"] { return try reply(200, APIJSONCoding.encode(home)) }
        if path.count == 3, path[1] == "routines" { return try reply(200, APIJSONCoding.encode(start(path[2]))) }
        return reply(404)
    }

    private var home: TrainHomePayload {
        let templates = ["push-a": ["79D0BB3A", "07B38369", "7B8D84E8", "422B08F1", "94B7239B"], "pull-b": ["55E6546F", "6A6C31A5", "F1E57334", "37FCC2BB", "7E3BC8B6"],
                         "legs": ["D04AC939", "B8127AD1", "AA52E8D2"], "shoulders": ["7B8D84E8", "422B08F1", "7E3BC8B6"]]
        let xp = ["push-a": 11_571.0, "pull-b": 11_908]
        let cards = order.map { id in
            TrainRoutineCard(routineID: id, title: titles[id] ?? id, folderTitle: nil, source: "hevy", exerciseCount: templates[id]?.count ?? 1,
                             setCount: 16, minutes: 52, lastXP: xp[id], lastDoneAt: nil, skills: [Skill.chest.rawValue],
                             templateIDs: templates[id] ?? [], inReach: [])
        }
        return TrainHomePayload(schemaVersion: 1, parts: parts, suggested: cards.first, routines: cards, problem: nil, fetchedAt: now)
    }

    private struct Lift {
        let id: String, name: String
        var kind = LiftEntryKind.weighted
        var mark: String?
        var best: Double?
        var shares: [(skill: Skill, share: Double)] = []
        let targets: [LoggedSet]
        var rest = 150
    }

    private static func sets(_ count: Int, _ kilograms: Double?, _ repetitions: Int, kind: String = "normal") -> [LoggedSet] {
        Array(repeating: LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions), count: count)
    }

    private func start(_ id: String) -> TrainStartPayload {
        let push = [
            Lift(id: "79D0BB3A", name: "Bench Press", mark: "BB", best: 101.34, shares: [(.chest, 1.00023), (.triceps, 0.98558), (.shoulders, 0.35733)],
                 targets: Self.sets(1, 40, 10, kind: "warmup") + Self.sets(4, 80, 8)),
            Lift(id: "07B38369", name: "Incline Press", mark: "DB", best: 38.5, shares: [(.chest, 0.79328), (.triceps, 0.78166), (.shoulders, 0.2834)],
                 targets: Self.sets(3, 28, 10)),
            Lift(id: "7B8D84E8", name: "Standing Overhead Press with a Barbell", mark: "BB", best: 59, shares: [(.shoulders, 0.91344), (.triceps, 0.34291)],
                 targets: Self.sets(3, 45, 8)),
        ]
        let every = [
            Lift(id: "C6C9B8A0", name: "Plank", kind: .timed, best: 110, shares: [(.core, 0.70057)],
                 targets: Array(repeating: LoggedSet(kind: "normal", durationSeconds: 45), count: 2), rest: 60),
            Lift(id: "9283BABA", name: "Sprints", kind: .distance, targets: Array(repeating: LoggedSet(kind: "normal", distanceMetres: 400), count: 2)),
            Lift(id: "392887AA", name: "Push Up", kind: .bodyweight, best: 125, shares: [(.chest, 0.80032), (.triceps, 0.7886), (.shoulders, 0.28591)],
                 targets: Self.sets(2, nil, 15)),
        ]
        let lifts = id == "legs" ? every : push
        let player = TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: 9, instant: now, bodyMassKilograms: 82, energyMultiplier: 1, trainingMultiplier: nil,
            comebackMultiplier: nil, drinkMultiplier: nil,
            totalsBefore: Skill.allCases.map { .init(skill: $0.rawValue, earned: Double(LevelCurve.xp(forLevel: 56) - 2_429), granted: 0, decayed: 0, muscleMemory: 0) })
        return TrainStartPayload(
            schemaVersion: 1, routineID: id, title: titles[id] ?? id,
            exercises: lifts.map { .init(templateID: $0.id, title: $0.name, notes: nil, supersetID: nil, restSeconds: $0.rest, targets: $0.targets) },
            figures: .init(player: player, exercises: lifts.map { lift in
                .init(templateID: lift.id, title: lift.name, shortName: lift.name, mark: lift.mark, entryKind: lift.kind,
                      activity: lift.kind == .distance ? .init(type: .running, countsDistance: true) : nil, needsWeight: lift.kind == .weighted,
                      shares: lift.shares.map { .init(skill: $0.skill.rawValue, share: $0.share) },
                      rollingBest: lift.best.map { .init(exerciseID: lift.id, peak: $0, referenceValue: $0, lastObservation: now.addingTimeInterval(-86_400)) },
                      lastSets: lift.targets)
            }), lastXP: 11_571)
    }

    /// What the server would find for it: Chest up a level, and a box.
    static func outcome(workoutID: String, at date: Date) throws -> ProgressionInboxItem {
        let gains: [(Skill, Double)] = [(.chest, 4_078), (.triceps, 5_155), (.shoulders, 3_217)]
        let awards = gains.map { skill, xp in
            let before = Double(LevelCurve.xp(forLevel: 56) - (skill == .chest ? 2_429 : 9_000))
            return WorkoutOutcomeSkillAward(skill: skill, xpAwarded: xp, totalXPBefore: before, totalXPAfter: before + xp,
                                            levelBefore: LevelCurve.level(forXP: before), levelAfter: LevelCurve.level(forXP: before + xp))
        }
        let others = Skill.allCases.count - awards.count
        return .outcome(try WorkoutOutcomePayload(
            id: "watch-practice-result", source: .hevy, sourceWorkoutID: workoutID, workoutID: workoutID, workoutTitle: "Push A",
            occurredAt: date, finalizedAt: date,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: gains.reduce(0) { $0 + $1.1 }, totalLevelBefore: others + awards.reduce(0) { $0 + $1.levelBefore },
            totalLevelAfter: others + awards.reduce(0) { $0 + $1.levelAfter }, skillAwards: awards, reward: .sealed(dropID: workoutID),
            presentation: .init(contentVersion: 3, category: .rewardReady, categoryIdentifier: .rewardReady, title: "Loot found",
                                body: "12,450 XP earned from Push A.", iconToken: .adventureLog, actionIdentifier: .openLoot,
                                actionTitle: "Open loot", route: .workoutOutcome), seenAt: nil).validated())
    }
}

/// `--ironroad-train-state <page>`, beside `--watch-master-proof train`, opens
/// the real screens at that page with their clocks standing. `play` leaves them
/// running, against the practice server.
@MainActor
enum WatchTrainProof {
    private static var practice: WatchTrainPractice?
    static let state: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--ironroad-train-state").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }()

    static func make() -> WatchTrain? {
        guard let state else { return nil }
        let practice = WatchTrainPractice()
        self.practice = practice
        if state == "play" { practice.now = Date() }
        let train = practice.make()
        Task { await arrange(train, practice, state) }
        return train
    }

    private static func arrange(_ train: WatchTrain, _ practice: WatchTrainPractice, _ state: String) async {
        if state == "play" {
            // Its clock is the wall's from here on.
            Task { while true { try? await Task.sleep(for: .milliseconds(100)); await practice.pass(Date().timeIntervalSince(practice.now)) } }
            return await train.becameActive()
        }
        await train.becameActive()
        await train.openedList()
        guard state != "routines", state != "home" else { return train.pose(shown: nil, newRoutines: ["legs"]) }
        await train.start(["hold", "holding", "distance"].contains(state) ? "legs" : "push-a")
        practice.session.latest = .init(beatsPerMinute: 118, at: practice.now)
        guard let workout = train.workout else { return }
        func open(_ index: Int) { if train.workout?.blocks.indices.contains(index) == true { train.open(workout.blocks[index]) } }
        func set() async {
            train.tick()
            await practice.pass(2.1)
        }
        switch state {
        case "overview": train.showOverview()
        case "long": open(2)
        case "hold": open(0)
        case "distance": open(1)
        case "holding":
            open(0)
            train.tick()
            practice.now += 20
        default:
            open(0)
            for _ in 0..<2 { await set(); train.leaveRest(); await practice.pass(60) }
            if state == "weight" { train.lit = .first; train.turn(by: 1) }
            if state == "undo" { train.move(-1) }
            if ["strike", "rest", "restMid", "ready"].contains(state) { train.tick() }
            if state != "strike" { await practice.pass(state == "ready" ? 150.5 : state == "restMid" ? 75 : 2.1) }
        }
        practice.session.latest = .init(beatsPerMinute: 118, at: practice.now)
        let strike = train.strike
        if ["save", "saved", "waiting", "twice", "asking"].contains(state) {
            await train.beginFinish()
            practice.answer = state == "waiting" ? .noSignal : state == "twice" ? .alreadyInLog : .pending
            if state == "saved" { practice.result = try? WatchTrainPractice.outcome(workoutID: "practice", at: practice.now) }
            if state != "save" { Task { await train.save() }; try? await Task.sleep(for: .milliseconds(600)) }
        }
        practice.now += state == "saved" ? 60 : 0
        train.pose(shown: train.shown, strike: strike, result: train.result, resultAt: train.resultAt, pulseAtSet: 120)
    }
}
#endif
