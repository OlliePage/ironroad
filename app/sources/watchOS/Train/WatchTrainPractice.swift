#if DEBUG
import Foundation
import IronroadCore

/// TRAIN on the Watch without a server, a Health store or a gym: for the
/// tests, and for photographs. Every XP figure is worked out by the app's own scorer.
@MainActor
final class WatchTrainPractice {
    enum Answer { case pending, needsWeight, noSignal, alreadyInLog, refusedKey }

    /// 18:04 on the day the boards are drawn for.
    static let instant = Date(timeIntervalSince1970: 1_798_394_640)

    var now = WatchTrainPractice.instant
    var answer = Answer.pending
    var hasSignal = true
    var parts: TrainParts = .init([.lift, .watch])
    var titles = ["push-a": "Push A", "pull-a": "Pull A", "day-1": "Day 1: Upper (Strength)", "shoulders": "Shoulders"]
    var order = ["push-a", "pull-a", "day-1", "shoulders"]
    var planned: [TrainPlannedToday]?
    var obstacle: WatchNotSent?
    var result: ProgressionInboxItem?
    var scope = "practice"
    var heartReference = WatchHeartReference(maximum: 190, resting: 55)
    /// The medals switched on on the iPhone.
    var medals: Set<Medal> = []
    /// The trial record as each sending took it to the iPhone.
    private(set) var records: [String] = []
    /// What the server says and has heard of a run.
    let runs = WatchRunServer()
    private(set) var sent: [LoggedWorkoutSubmission] = []
    private(set) var haptics: [WatchOutcomeHaptic] = []
    private(set) var claims: Set<String> = []
    private(set) var seen: [String] = []
    private var sleeps: [UUID: (until: Date, wake: CheckedContinuation<Void, any Error>)] = [:]
    /// Longer for a photograph, which must not lose its Undo.
    var undoWait: Duration = .seconds(6)
    /// How long Health is given, at START and at the end.
    var healthWait: Duration = .seconds(10)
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
        let session = session, trial = TrialRecordFile(directory: folder)
        let alert = WatchRestAlert(local: alert, isAwake: { session.state == .running }, now: { [weak self] in self?.now ?? Date() })
        let store = LiveWorkoutStore(.init(client: { client }, scope: { [weak self] in self?.scope ?? "" }, energy: { nil }, now: { [weak self] in self?.now ?? Date() },
                                           isReady: true, canLog: true, defaults: defaults, files: files, restAlert: alert,
                                           figuresWait: .milliseconds(200), undoWait: undoWait, trial: trial))
        let train = WatchTrain(store: store, session: session, restAlert: alert, services: .init(
            now: { [weak self] in self?.now ?? Date() },
            sleep: { [weak self] in try await self?.sleep($0) },
            scope: { [weak self] in self?.scope ?? "" },
            haptic: { [weak self] in self?.haptics.append($0) },
            claim: { [weak self] in self?.claims.insert($0) },
            release: { [weak self] in self?.claims.remove($0) },
            find: { [weak self] _ in self?.result },
            markSeen: { [weak self] in self?.seen.append($0.id) },
            obstacle: { [weak self] in self?.obstacle }, healthWait: healthWait))
        train.run = makeRun(client, trial) { [weak store] in store?.workout != nil }
        return train
    }

    private func makeRun(_ client: SkillsAPIClient, _ trial: TrialRecordFile, isLifting: @escaping () -> Bool) -> WatchRun {
        let session = session
        let record = WatchTrialRecordSending(trial, folder: folder.appendingPathComponent("records", isDirectory: true)) { [weak self] copy in
            self?.records.append((try? String(contentsOf: copy, encoding: .utf8)) ?? "")
            return true
        }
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
            sendRecord: record.send,
            isLifting: isLifting,
            healthIsOff: { session.isRefused },
            medals: { [weak self] _ in self?.medals ?? [] }), session: session, live: .init(
            client: { client }, scope: { [weak self] in self?.scope ?? "" }, now: { [weak self] in self?.now ?? Date() }, defaults: defaults, files: files,
            recorder: recorder,
            distance: { [weak self] _, _ in WatchDistanceSource(session: session, now: { self?.now ?? Date() }) },
            heart: { WatchHeartRateSource(session: session) },
            heartReference: { [weak self] in self?.heartReference?.scale },
            claim: { [weak self] in self?.claims.insert($0) }, release: { [weak self] in self?.claims.remove($0) },
            recorded: RecordedRuns(defaults: defaults), trial: trial, healthWait: healthWait, followsTime: WatchTrainProof.runState == .play))
        place.run = run
        return run
    }

    /// Nothing sleeps for real: the test moves the clock. Each sleeper has a name of its own, because a page may set its clock twice for one instant.
    private func sleep(_ duration: Duration) async throws {
        let id = UUID(), until = now.addingTimeInterval(duration / .seconds(1))
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { wake.resume(throwing: CancellationError()) } else { sleeps[id] = (until, wake) }
            }
        } onCancel: {
            Task { @MainActor in self.sleeps.removeValue(forKey: id)?.wake.resume(throwing: CancellationError()) }
        }
    }

    /// The time goes on, and whatever slept until then wakes.
    func pass(_ seconds: TimeInterval) async {
        // What has just begun to wait is asleep before the clock moves, or it would sleep from the later time.
        for _ in 0..<40 { await Task.yield() }
        now += seconds
        let due = sleeps.filter { $0.value.until <= now }.sorted { $0.value.until < $1.value.until }
        for sleeper in due {
            sleeps[sleeper.key] = nil
            sleeper.value.wake.resume()
        }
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
            case .alreadyInLog, .pending, .needsWeight:
                sent.append(workout)
                return try reply(200, APIJSONCoding.encode(LoggedWorkoutReceipt(
                    schemaVersion: 1, workoutID: LoggedWorkouts.workoutID(for: workout.id), state: .pending, duplicate: false, resultID: nil,
                    needsWeight: answer == .needsWeight ? true : nil)))
            }
        }
        if path == ["train"] { return try reply(200, APIJSONCoding.encode(home)) }
        if path.count == 3, path[1] == "routines" { return try reply(200, APIJSONCoding.encode(start(path[2]))) }
        if path == ["train", "exercises"] { return try reply(200, APIJSONCoding.encode(TrainExerciseListPayload(schemaVersion: 1, exercises: exercises))) }
        // A run asks for the player's alone, and names no exercise. The run's own answers have those.
        if path == ["train", "figures"],
           let ids = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "ids" })?.value?.split(separator: ",").map(String.init) {
            let asked = exercises.filter { ids.contains($0.id) }
            // The finish asks for all of the workout's own, and one left out has no XP there.
            let own = start("push-a").figures.exercises.filter { lift in
                ids.contains(lift.templateID) && !asked.contains { $0.id == lift.templateID }
            }
            return try reply(200, APIJSONCoding.encode(TrainFiguresPayload(player: player, exercises: asked.map(figures) + own)))
        }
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
        return TrainHomePayload(schemaVersion: 1, parts: parts, suggested: cards.first, routines: cards, problem: nil, fetchedAt: now, planned: planned)
    }

    /// What a workout may take besides its own.
    private var exercises: [TrainExerciseListing] {
        func one(_ id: String, _ title: String, _ main: Skill, _ other: [Skill], days: Double? = nil, _ kilograms: Double? = nil, _ count: Int = 10,
                 kind: LiftEntryKind = .weighted) -> TrainExerciseListing {
            .init(id: id, title: title, entryKind: kind, mainSkills: [main], otherSkills: other,
                  last: days.map { .init(at: Self.instant.addingTimeInterval(-$0 * 86_400), sets: Self.sets(3, kilograms, count)) })
        }
        let press: [Skill] = [.triceps, .shoulders], pull: [Skill] = [.biceps, .forearms]
        return [
            one("79D0BB3A", "Bench Press", .chest, press, days: 7, 80, 8), one("7EB3F7C3", "Chest Press Machine", .chest, press, days: 9, 65),
            one("07B38369", "Incline Press", .chest, press, days: 12, 28), one("12017185", "Chest Fly", .chest, [.shoulders], days: 20, 14, 12),
            one("D53F2886", "Floor Press", .chest, press), one("6A6C31A5", "Lat Pulldown", .back, pull, days: 3, 60),
            one("55E6546F", "Bent Over Row (Barbell)", .back, pull, days: 4, 70, 8), one("1B2B1E7C", "Pull Up", .back, pull, days: 5, nil, 8, kind: .bodyweight),
        ]
    }

    private func figures(_ listing: TrainExerciseListing) -> TrainExerciseFigures {
        typealias Share = XPForecastScoringContextPayload.Share
        let main = listing.mainSkills.map { Share(skill: $0.rawValue, share: 0.8) }, other = listing.otherSkills.map { Share(skill: $0.rawValue, share: 0.3) }
        return TrainExerciseFigures(
            templateID: listing.id, title: listing.title, entryKind: listing.entryKind, needsWeight: listing.entryKind == .weighted, shares: main + other,
            rollingBest: .init(exerciseID: listing.id, peak: 90, referenceValue: 90, lastObservation: now.addingTimeInterval(-86_400)),
            lastSets: listing.last?.sets ?? [], restSeconds: 120)
    }

    private var player: TrainPlayerFigures {
        TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: 9, instant: now, bodyMassKilograms: 82, energyMultiplier: 1, trainingMultiplier: nil,
            comebackMultiplier: nil, drinkMultiplier: nil,
            totalsBefore: Skill.allCases.map { .init(skill: $0.rawValue, earned: Double(LevelCurve.xp(forLevel: 56) - 2_429), granted: 0, decayed: 0, muscleMemory: 0) })
    }

    private struct Lift {
        let id: String, name: String
        var kind = LiftEntryKind.weighted
        var mark: String?
        var best: Double?
        var shares: [(skill: Skill, share: Double)] = []
        let targets: [LoggedSet]
        var rest = 150

        /// Its best single and what it did last time.
        var marks: TrainRecordMarks? {
            guard kind == .weighted, let best else { return nil }
            let before = targets.map { LiftRecordSet(type: $0.kind, weightKilograms: $0.weightKilograms, repetitions: $0.repetitions.map { Double($0) }) }
            let single = LiftRecordSet(type: "normal", weightKilograms: best, repetitions: 1)
            return TrainRecordMarks(standing: LiftRecordMarks(group: id, sets: [single] + before))
        }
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
        return TrainStartPayload(
            schemaVersion: 1, routineID: id, title: titles[id] ?? id,
            exercises: lifts.map { .init(templateID: $0.id, title: $0.name, notes: nil, supersetID: nil, restSeconds: $0.rest, targets: $0.targets) },
            figures: .init(player: player, exercises: lifts.map { lift in
                .init(templateID: lift.id, title: lift.name, shortName: lift.name, mark: lift.mark, entryKind: lift.kind,
                      activity: lift.kind == .distance ? .init(type: .running, countsDistance: true) : nil, needsWeight: lift.kind == .weighted,
                      shares: lift.shares.map { .init(skill: $0.skill.rawValue, share: $0.share) },
                      rollingBest: lift.best.map { .init(exerciseID: lift.id, peak: $0, referenceValue: $0, lastObservation: now.addingTimeInterval(-86_400)) },
                      lastSets: lift.targets,
                      marks: lift.marks)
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
        case change = "WatchChange", removed = "WatchRemoved", resting = "WatchSetResting"
        case strike = "WatchStrike", medal = "WatchMedal", swap = "WatchSwap", add = "WatchAdd", rest = "WatchRest", save = "WatchSave", saved = "WatchSaved"
        case play, undo, weight, ready, hold, holding, distance, running, bodyweight, waiting, twice, empty

        /// The boards of a workout whose sixteen sets are all done.
        var isWhole: Bool { [.discard, .save, .saved, .waiting, .twice].contains(self) }
    }

    private static let asked: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--ironroad-train-state").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }()
    static let state = asked.flatMap(Page.init(rawValue:))
    static let runState = asked.flatMap(WatchRunBoards.Page.init(rawValue:))
    static let besideState = asked.flatMap(WatchBesideBoards.Page.init(rawValue:))

    static func make() -> WatchTrain? {
        if let runState {
            let practice = WatchTrainPractice()
            practice.parts = .init([.lift, .run, .watch, .watchRun])
            let train = practice.make()
            Task { await WatchRunBoards.arrange(train, practice, runState) }
            kept = practice
            return train
        }
        if let besideState {
            let practice = WatchTrainPractice()
            kept = practice
            return WatchBesideBoards.make(besideState, practice)
        }
        guard let state else { return nil }
        let practice = WatchTrainPractice()
        if state == .play { practice.now = Date() }
        if state == .removed { practice.undoWait = .seconds(86_400) }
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
        // The launcher itself opens turned down (`WatchWorkoutDashboard`).
        case .home, .homeDown: return
        case .routines, .routinesNew: return train.pose(shown: nil, newRoutines: ["pull-a"])
        case .routinesTurn: return train.pose(shown: nil, refresh: .turning)
        default: break
        }
        await train.start([.hold, .holding, .distance, .running, .bodyweight].contains(state) ? "every" : state == .long ? "pull-a" : "push-a")
        guard let blocks = train.workout?.blocks else { return }
        func set() async {
            train.tick()
            await practice.pass(WatchTrain.strikeSeconds + 0.1)
            if train.record != nil { await practice.pass(RecordPopUpTimeline.length + 0.1) }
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
            // The boards of a whole workout, and of the workout's own page, count one set of nine. Those of one set have it still to come.
            if state.isWhole || state == .overview || state == .actions { train.turn(by: 1) }
            await set()
            guard !state.isWhole else {
                while train.workout?.setsDone ?? 16 < 15 { await set() }
                train.tick()
                await practice.pass(2.1)
                break
            }
            await set()
            if state == .undo { train.move(-1) }
            if state == .change || state == .removed {
                await set()
                await set()
                // The last of its four is the newest of all, and has Undo.
                train.move(-1)
                train.move(-1)
            }
            if state == .removed { train.removeSet() }
            if state == .weight { train.lit = .first; train.turn(by: 1) }
            if state == .medal { train.turn(by: 1) }
            if [.strike, .medal, .rest, .resting, .ready].contains(state) { train.tick() }
            if state == .medal { await practice.pass(WatchTrain.strikeSeconds + 0.1) }
            if state == .rest || state == .ready { await practice.pass(state == .rest ? 54 : 150.5) }
            if state == .resting {
                await practice.pass(54)
                train.lookAtSet()
            }
        }
        // The board of a record is as the light has gone.
        let strike = train.strike, record = train.record.map { WatchTrain.Record(line: $0.line, since: practice.now.addingTimeInterval(-2.95)) }
        if state == .overview || state == .actions {
            train.showOverview()
            if let started = train.workout?.startedAt { practice.now = started + 1_122 }
        }
        if state.isWhole || state == .empty {
            await train.beginFinish()
            practice.answer = state == .waiting ? .noSignal : state == .twice ? .alreadyInLog : .pending
            if state == .waiting && ProcessInfo.processInfo.arguments.contains("--ironroad-weight-needed") {
                practice.answer = .needsWeight
            }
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
        if state == .swap || state == .add { train.showOverview() }
        train.pose(shown: [.overview, .actions, .swap, .add].contains(state) ? nil : train.shown, strike: strike, record: record, result: train.result,
                   resultAt: train.resultAt, pulseAtSet: 114)
        await train.store.exerciseList.refresh()
        if state == .add { train.openList(.add) } else if state == .swap, let block = train.swappable { train.openList(.swap(block)) }
        train.opensAtActions = state == .actions
    }
}
#endif
