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
    var titles = ["push-a": "Push A", "pull-a": "Pull A", "day-1": "Day 1: Upper (Strength)", "shoulders": "Shoulders"]
    var order = ["push-a", "pull-a", "day-1", "shoulders"]
    var obstacle: WatchNotSent?
    var result: ProgressionInboxItem?
    var scope = "practice"
    var heartReference = WatchHeartReference(maximum: 190, resting: 55)
    /// What the server says and has heard of a run.
    let runs = WatchRunServer()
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
        let store = LiveWorkoutStore(.init(client: { client }, scope: { [weak self] in self?.scope ?? "" }, energy: { nil }, now: { [weak self] in self?.now ?? Date() },
                                           isReady: true, canLog: true, defaults: defaults, files: files, restAlert: alert,
                                           figuresWait: .milliseconds(200)))
        let train = WatchTrain(store: store, session: session, restAlert: alert, services: .init(
            now: { [weak self] in self?.now ?? Date() },
            sleep: { [weak self] in try await self?.sleep($0) },
            scope: { [weak self] in self?.scope ?? "" },
            haptic: { [weak self] in self?.haptics.append($0) },
            claim: { [weak self] in self?.claims.insert($0) },
            release: { [weak self] in self?.claims.remove($0) },
            find: { [weak self] _ in self?.result },
            markSeen: { [weak self] in self?.seen.append($0.id) },
            obstacle: { [weak self] in self?.obstacle }))
        train.run = makeRun(client)
        return train
    }

    private func makeRun(_ client: SkillsAPIClient) -> WatchRun {
        let session = session
        final class Place { weak var run: WatchRun? }
        let place = Place()
        let recorder = WatchRunRecorder(session: session) { place.run?.live.body.map { ($0.runID.uuidString.lowercased(), $0.clock.isPaused) } }
        let run = WatchRun(.init(
            now: { [weak self] in self?.now ?? Date() },
            sleep: { [weak self] in try await self?.sleep($0) },
            client: { client }, defaults: defaults, racesFolder: folder,
            haptic: { [weak self] in self?.haptics.append($0) },
            find: { [weak self] _ in self?.result },
            markSeen: { [weak self] in self?.seen.append($0.id) },
            answer: { [weak self] in self?.runs.answered($1) },
            obstacle: { [weak self] in self?.obstacle },
            healthIsOff: { session.isRefused }), session: session, live: .init(
            client: { client }, scope: { [weak self] in self?.scope ?? "" }, now: { [weak self] in self?.now ?? Date() }, defaults: defaults, files: files,
            recorder: recorder,
            distance: { [weak self] _, _ in WatchDistanceSource(session: session, now: { self?.now ?? Date() }) },
            heart: { WatchHeartRateSource(session: session) },
            heartReference: { [weak self] in self?.heartReference?.scale },
            claim: { [weak self] in self?.claims.insert($0) }, release: { [weak self] in self?.claims.remove($0) },
            recorded: RecordedRuns(defaults: defaults), followsTime: WatchTrainProof.runState == .play))
        place.run = run
        return run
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
        // What has just begun to wait is asleep before the clock moves, or it would sleep from the later time.
        for _ in 0..<40 { await Task.yield() }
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
        if let answer = try runs.respond(request.httpMethod ?? "GET", path, request.httpBody ?? Data()) { return reply(answer.status, answer.body) }
        return reply(404)
    }

    private var home: TrainHomePayload {
        let templates = ["push-a": ["79D0BB3A", "07B38369", "7B8D84E8", "422B08F1", "94B7239B"], "pull-a": ["F1E57334", "6A6C31A5", "55E6546F", "37FCC2BB", "7E3BC8B6", "94B7239B"],
                         "day-1": ["0393F233", "79D0BB3A", "6A6C31A5", "7B8D84E8", "422B08F1", "37FCC2BB", "94B7239B"],
                         "shoulders": ["7B8D84E8", "422B08F1", "7E3BC8B6", "94B7239B"]]
        let xp = ["push-a": 12_627.0]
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
            Lift(id: "79D0BB3A", name: "Bench Press", mark: "BB", best: 101.34, shares: [(.chest, 1.19911), (.triceps, 1.0844), (.shoulders, 0.38849)],
                 targets: Self.sets(4, 80, 8)),
            Lift(id: "07B38369", name: "Incline Press", mark: "DB", best: 38.5, shares: [(.chest, 0.79328), (.triceps, 0.78166), (.shoulders, 0.2834)],
                 targets: Self.sets(3, 28, 10)),
            Lift(id: "7B8D84E8", name: "Overhead Press", mark: "BB", best: 59, shares: [(.shoulders, 0.91344), (.triceps, 0.34291)],
                 targets: Self.sets(3, 45, 8)),
            Lift(id: "422B08F1", name: "Lateral Raise", mark: "DB", best: 16, shares: [(.shoulders, 0.79982)], targets: Self.sets(3, 10, 15)),
            Lift(id: "94B7239B", name: "Rope Pushdown", best: 40, shares: [(.triceps, 0.88475)], targets: Self.sets(3, 27.5, 12)),
        ]
        let pull = [Lift(id: "F1E57334", name: "Chest Supported Incline Row (Dumbbell)", mark: "DB", best: 101.34, shares: [(.back, 1.2), (.biceps, 0.6)],
                         targets: Self.sets(4, 80, 8))]
        let every = [
            Lift(id: "C6C9B8A0", name: "Plank", kind: .timed, best: 110, shares: [(.core, 0.70057)],
                 targets: Array(repeating: LoggedSet(kind: "normal", durationSeconds: 45), count: 2), rest: 60),
            Lift(id: "9283BABA", name: "Sprints", kind: .distance, targets: Array(repeating: LoggedSet(kind: "normal", distanceMetres: 400), count: 2)),
            Lift(id: "392887AA", name: "Push Up", kind: .bodyweight, best: 125, shares: [(.chest, 0.80032), (.triceps, 0.7886), (.shoulders, 0.28591)],
                 targets: Self.sets(2, nil, 15)),
        ]
        let lifts = id == "every" ? every : id == "pull-a" ? pull : push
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

    /// Shaped like the server's own, which are the only ones the app takes.
    static let resultID = "evt_" + String(repeating: "0", count: 31) + "1"

    /// What the server would find for it: Chest up a level, and a box.
    static func outcome(workoutID: String, at date: Date) throws -> ProgressionInboxItem {
        let gains: [(Skill, Double)] = [(.chest, 4_078), (.shoulders, 3_217), (.triceps, 5_155)]
        let awards = gains.map { skill, xp in
            func total(_ level: Int) -> Double { Double(LevelCurve.xp(forLevel: level)) }
            let before = switch skill {
            case .chest: total(56) - 2_429
            case .triceps: total(51) - 4_900
            default: total(54) + (total(55) - total(54)) * 0.5 - xp
            }
            return WorkoutOutcomeSkillAward(skill: skill, xpAwarded: xp, totalXPBefore: before, totalXPAfter: before + xp,
                                            levelBefore: LevelCurve.level(forXP: Int(before)), levelAfter: LevelCurve.level(forXP: Int(before + xp)))
        }
        let others = Skill.allCases.count - awards.count
        return .outcome(try WorkoutOutcomePayload(
            id: resultID, source: .hevy, sourceWorkoutID: workoutID, workoutID: workoutID, workoutTitle: "Push A",
            occurredAt: date, finalizedAt: date,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: gains.reduce(0) { $0 + $1.1 }, totalLevelBefore: others + awards.reduce(0) { $0 + $1.levelBefore },
            totalLevelAfter: others + awards.reduce(0) { $0 + $1.levelAfter }, skillAwards: awards, reward: .sealed(dropID: workoutID),
            presentation: .init(contentVersion: 3, category: .rewardReady, categoryIdentifier: .rewardReady, title: "Loot found",
                                body: "12,450 XP earned from Push A.", iconToken: .adventureLog, actionIdentifier: .openLoot,
                                actionTitle: "Open loot", route: .workoutOutcome), seenAt: nil).validated())
    }
}

/// `--ironroad-train-state <board>` opens the real screens at that board of the
/// contract, with its figures and its clocks standing. Pages without a board
/// have names of their own (`Page`). `play` leaves everything running, against
/// the practice server.
@MainActor
enum WatchTrainProof {
    enum Page: String {
        case home = "WatchHome", homeDown = "WatchHomeDown", routines = "WatchRoutines", routinesNew = "WatchRoutinesNew", routinesTurn = "WatchRoutinesTurn"
        case overview = "WatchOverview", actions = "WatchActions", discard = "WatchDiscard", set = "WatchSet", long = "WatchLong"
        case strike = "WatchStrike", rest = "WatchRest", save = "WatchSave", saved = "WatchSaved"
        case play, undo, weight, ready, hold, holding, distance, running, bodyweight, waiting, twice, empty

        /// The boards of a workout whose sixteen sets are all done.
        var isWhole: Bool { [.actions, .discard, .save, .saved, .waiting, .twice].contains(self) }
    }

    private static let asked: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--ironroad-train-state").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }()
    static let state = asked.flatMap(Page.init(rawValue:))
    static let runState = asked.flatMap(WatchRunBoards.Page.init(rawValue:))

    static func make() -> WatchTrain? {
        if let runState {
            let practice = WatchTrainPractice()
            practice.parts = .init([.lift, .run, .watch, .watchRun])
            let train = practice.make()
            Task { await WatchRunBoards.arrange(train, practice, runState) }
            kept = practice
            return train
        }
        guard let state else { return nil }
        let practice = WatchTrainPractice()
        if state == .play { practice.now = Date() }
        if state == .routinesTurn { practice.order.removeAll { $0 == "pull-a" } }
        let train = practice.make()
        // The boards' own figures for the sets on them. Everything else is scored.
        if state != .play { train.store.asDrawn = drawn }
        Task {
            await arrange(train, practice, state)
            withExtendedLifetime(practice) {}
        }
        kept = practice
        return train
    }
    private static var kept: WatchTrainPractice?

    private static func drawn(_ templateID: String, _ kilograms: Double?, _ count: Int) -> Double? {
        switch (templateID, kilograms, count) {
        case ("79D0BB3A", 80, 8): 1_747
        case ("79D0BB3A", 80, 9): 2_014
        case ("07B38369", 28, 10): 919
        case ("7B8D84E8", 45, 8): 560
        case ("422B08F1", 10, 15): 100
        case ("94B7239B", 27.5, 12): 458.0 / 3
        default: nil
        }
    }

    private static func arrange(_ train: WatchTrain, _ practice: WatchTrainPractice, _ state: Page) async {
        if state == .play {
            // Its clock is the wall's from here on.
            Task { while true { try? await Task.sleep(for: .milliseconds(100)); await practice.pass(Date().timeIntervalSince(practice.now)) } }
            return await train.becameActive()
        }
        await train.becameActive()
        await train.openedList()
        switch state {
        case .home, .homeDown: return
        case .routines, .routinesNew: return train.pose(shown: nil, newRoutines: ["pull-a"])
        case .routinesTurn: return train.pose(shown: nil, refresh: .turning)
        default: break
        }
        await train.start([.hold, .holding, .distance, .running, .bodyweight].contains(state) ? "every" : state == .long ? "pull-a" : "push-a")
        guard let blocks = train.workout?.blocks else { return }
        func set() async {
            train.tick()
            await practice.pass(2.1)
            train.leaveRest()
            await practice.pass(60)
        }
        func beat(_ beats: Int) { practice.session.latest = .init(beatsPerMinute: beats, at: practice.now) }
        train.open(blocks[state == .distance || state == .running ? 1 : state == .bodyweight ? 2 : 0])
        switch state {
        case .long, .hold, .distance, .bodyweight, .empty: break
        case .holding:
            train.tick()
            practice.now += 20
        case .running:
            train.tick()
            practice.now += 47
        default:
            train.turn(by: 1)
            await set()
            guard !state.isWhole else {
                while train.workout?.setsDone ?? 16 < 15 { await set() }
                train.tick()
                await practice.pass(2.1)
                break
            }
            await set()
            if state == .undo { train.move(-1) }
            if state == .weight { train.lit = .first; train.turn(by: 1) }
            if [.strike, .rest, .ready].contains(state) { train.tick() }
            if state == .rest || state == .ready { await practice.pass(state == .rest ? 54 : 150.5) }
        }
        let strike = train.strike
        if state == .overview || state == .actions {
            train.showOverview()
            if state == .actions { for _ in 0..<100 where train.store.finish == nil { try? await Task.sleep(for: .milliseconds(10)) }; train.keepGoing() }
            if let started = train.workout?.startedAt { practice.now = started + 1_122 }
        }
        if state.isWhole || state == .empty, state != .actions {
            await train.beginFinish()
            practice.answer = state == .waiting ? .noSignal : state == .twice ? .alreadyInLog : .pending
            if state == .saved { practice.result = try? WatchTrainPractice.outcome(workoutID: "practice", at: practice.now) }
            if [.saved, .waiting, .twice].contains(state) {
                Task { await train.save() }
                try? await Task.sleep(for: .milliseconds(600))
                // The end of the pour.
                practice.now += 60
            }
        }
        beat(121)
        train.isAskingToDiscard = state == .discard
        train.pose(shown: state == .overview || state == .actions ? nil : train.shown, strike: strike, result: train.result,
                   resultAt: train.resultAt, pulseAtSet: 114)
        train.opensAtActions = state == .actions
    }
}
#endif
