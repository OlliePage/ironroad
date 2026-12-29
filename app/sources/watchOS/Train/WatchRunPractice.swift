#if DEBUG
import Foundation
import IronroadCore

/// The server as a run knows it, for the tests and for photographs.
@MainActor
final class WatchRunServer {
    /// `pending` waits beside another app's outing, and `pendingInWorkout` beside one in a Hevy workout.
    enum Answer { case ok, pending, pendingInWorkout, another, conflict, keyMayNot }

    var answer = Answer.ok
    /// The status a track is answered with.
    var track = 201
    /// The status an outing is answered with. Nil while the server has no diaries.
    var outing: Int?
    var hasFigures = true
    var player = WatchRunServer.newcomer
    /// What every run sent here is said to have won, but for one that is asked about.
    var medal: MedalWin?
    /// The newest first.
    var history: [RunHistoryItem] = []
    private(set) var runs: [Data] = []
    private(set) var tracks: [Data] = []
    private(set) var outings: [Data] = []
    private(set) var answers: [ActivityAnswer] = []

    /// What a record of a run, a walk, or an answer to "Same activity?" comes to.
    static func activityID(_ sent: HealthActivitySubmission) -> String { ActivityAwards.activityID(foundingRecordID: sent.submissionID) }
    func submissions() throws -> [HealthActivitySubmission] { try runs.map { try APIJSONCoding.decode(HealthActivitySubmission.self, from: $0) } }
    func sentTracks() throws -> [ActivityTrackSubmission] { try tracks.map { try APIJSONCoding.decode(ActivityTrackSubmission.self, from: $0) } }
    func answered(_ answer: ActivityAnswer) { answers.append(answer) }

    /// Nil for anything that is not a run's.
    func respond(_ method: String, _ path: [String], _ body: Data) throws -> (status: Int, body: Data)? {
        switch (method, path.first ?? "", path.dropFirst().first ?? "") {
        case ("GET", "train", "figures"):
            guard hasFigures else { return (500, Data()) }
            return try (200, APIJSONCoding.encode(TrainFiguresPayload(player: player, exercises: [])))
        case ("GET", "activities", "history"):
            return try (200, APIJSONCoding.encode(RunHistoryPayload(items: history, next: nil)))
        case ("GET", "activities", "track"):
            guard let run = history.first(where: { $0.recordID == path.last && $0.hasTrack }) else { return (404, Data()) }
            // As even as a run can be.
            let points = Int(run.raceSeconds / 10)
            return try (200, APIJSONCoding.encode(ActivityTrackPayload(
                activeSeconds: run.activeSeconds, raceSeconds: run.raceSeconds, distanceMetres: run.distanceMetres, stepSeconds: 10,
                metres: (1...max(1, points)).map { min(run.distanceMetres, Double($0) * 10 * run.distanceMetres / run.raceSeconds) })))
        case ("POST", "activities", "health"):
            runs.append(body)
            let sent = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
            if answer == .keyMayNot { return (403, Data()) }
            if answer == .conflict { return (409, Data(#"{"error":{"code":"health_activity_conflict","message":"No."}}"#.utf8)) }
            let id = switch answer {
            case .another, .pending: Self.others
            case .pendingInWorkout: Self.inWorkout
            default: Self.activityID(sent)
            }
            var receipt = HealthActivityReceiptPayload(
                submissionID: sent.submissionID, activityID: id,
                linkState: [.pending, .pendingInWorkout].contains(answer) ? .pending : .founding, method: .performanceDistance, explanation: "", baseXP: [],
                duplicate: answer == .another)
            if receipt.linkState != .pending { receipt.medal = medal }
            return try (200, APIJSONCoding.encode(receipt))
        case ("POST", "activities", "track"):
            tracks.append(body)
            return (track, Data())
        case ("POST", "diaries", "outings"):
            outings.append(body)
            if let outing { return (outing, Data(#"{"recorded":1,"duplicates":0,"conflicts":[],"newlyCompleted":[]}"#.utf8)) }
            // This server has no diaries. A 503 without that word means it is away, and then the outing waits (`RunSender`).
            return (503, Data(#"{"error":{"code":"diaries_unavailable","message":"No."}}"#.utf8))
        case ("GET", "workouts", _):
            // The Log's entries are sent with plain dates.
            guard let id = path.last, let found = logEntry(id) else { return (404, Data()) }
            return try (200, JSONEncoder().encode(found))
        default: return nil
        }
    }

    static let question = ActivityQuestionPayload(
        recordID: "run", source: .health, prompt: "Same activity?",
        detail: "Two apps recorded a run at about 07:00. Count them once or twice?", sameLabel: "Same run", separateLabel: "Two runs")

    private static let others = ActivityAwards.activityID(foundingRecordID: "health-other")
    private static let inWorkout = ActivityAwards.activityID(foundingRecordID: ActivityAwards.hevyRecordID(workoutID: "legs-and-run", exerciseIndex: 2))

    /// An outing's own entry has its question, but not when it came in a workout: that is on the workout's.
    private func logEntry(_ id: String) -> WorkoutDetailPayload? {
        func receipt(_ id: String) -> ActivityReceiptPayload {
            ActivityReceiptPayload(activityID: id, activity: .running, title: "Outdoor run", method: .performanceDistance, explanation: "", evidenceLabel: "",
                                   speedFactor: nil, credited: [], sources: [], sourcesLine: "", revisions: [], question: Self.question, settled: false, finds: [])
        }
        func detail(_ own: ActivityReceiptPayload?, _ inside: [ActivityReceiptPayload]?) -> WorkoutDetailPayload {
            WorkoutDetailPayload(id: id, title: "Outdoor run", startedAt: nil, endedAt: WatchTrainPractice.instant, attributions: [], exercises: [],
                                 detailsAvailable: true, detailMessage: nil, activity: own, activities: inside)
        }
        return switch (answer, id) {
        case (.pending, Self.others): detail(receipt(id), nil)
        case (.pendingInWorkout, Self.inWorkout): detail(nil, nil)
        case (.pendingInWorkout, "legs-and-run"): detail(nil, [receipt(Self.inWorkout)])
        default: nil
        }
    }

    // MARK: - What the boards are drawn with

    static let newcomer = player([:])

    /// What each skill has. The others are at the start of level 40.
    static func player(_ totals: [Skill: Double]) -> TrainPlayerFigures {
        TrainPlayerFigures(schemaVersion: 1, scoringVersion: ScoringVersion.current.id, instant: WatchRunBoards.startedAt, bodyMassKilograms: 82, energyMultiplier: 1,
                           trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: Skill.allCases.map {
                               .init(skill: $0.rawValue, earned: totals[$0] ?? Double(LevelCurve.xp(forLevel: 40)), granted: 0, decayed: 0, muscleMemory: 0)
                           })
    }

    /// Six kilometres at 5:38 five days ago, and two before it.
    static let past = done([(5, 6_000, 2_028), (8, 5_000, 1_735), (12, 10_400, 3_661)])
    /// Board `MedalWatch`: 5:38 again, which holds silver, with 5:33 and 5:41 round it.
    static let medals = done([(5, 6_000, 2_028), (19, 6_000, 1_998), (26, 6_000, 2_046), (33, 6_000, 2_100)])
    /// Board `MedalWatchWon`: 5:38 held bronze until today.
    static let beforeSilver = done([(5, 6_000, 2_028), (19, 6_000, 1_980), (26, 6_000, 1_926), (33, 6_000, 2_100)])

    /// How many days ago, how far, and in how many seconds.
    private static func done(_ runs: [(day: Int, metres: Double, seconds: Double)]) -> [RunHistoryItem] {
        runs.map { day, metres, seconds in
            RunHistoryItem(id: "run-\(day)", recordID: "health-\(day)", title: "Outdoor run",
                           startedAt: WatchRunBoards.startedAt.addingTimeInterval(-86_400 * Double(day)),
                           activeSeconds: seconds, raceSeconds: seconds, distanceMetres: metres, hasTrack: true, source: "ironroad")
        }
    }
}

/// The run on the boards: 6:57:32 to 7:21, and on to 7:32.
@MainActor
enum WatchRunBoards {
    nonisolated static let startedAt = Date(timeIntervalSince1970: 1_798_356_060 - 1_408)
    /// Metres at a second from START: 5:40, 5:43, 5:43 and 5:26, then 4:55.
    private static let track: [(seconds: Double, metres: Double)] = [(0, 0), (340, 1_000), (683, 2_000), (1_026, 3_000), (1_352, 4_000), (1_378, 4_078.3),
                                                                     (1_408, 4_180), (1_950, 6_000)]
    /// Board `MedalWatch` is 36 seconds further on, and those go a little quicker.
    private static let further: [(seconds: Double, metres: Double)] = Array(track.dropLast()) + [(1_414, 4_199.6), (1_444, 4_302)]

    static func metres(at seconds: Double, isFurther: Bool = false) -> Double {
        let way = isFurther ? further : track
        let next = max(1, way.firstIndex { $0.seconds >= seconds } ?? way.count - 1), from = way[next - 1], to = way[next]
        return from.metres + (to.metres - from.metres) * min(1, (seconds - from.seconds) / (to.seconds - from.seconds))
    }

    /// 3:46, 6:24, 12:03 and 1:15 in the first four zones.
    static func beats(at seconds: Double) -> Int { seconds <= 225 ? 106 : seconds <= 609 ? 134 : seconds <= 1_332 ? 147 : 159 }
    /// By which 159 is in the fourth zone.
    static let heart = WatchHeartReference(maximum: 180, resting: 55)
    /// Far enough into its level that this run reaches no other.
    private static let conditioning = Double(LevelCurve.xp(forLevel: 55))

    /// What this player must have for Calves 50 to come at 2.3 km and Endurance
    /// 62 at 5 km, by the app's own scorer.
    static func player(at metres: Double = 4_180, _ seconds: Double = 1_408) -> TrainPlayerFigures {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: 6_000, startedAt: startedAt, distanceSource: .watch,
                           figures: WatchRunServer.player([.endurance: Double(LevelCurve.xp(forLevel: 61)), .calves: Double(LevelCurve.xp(forLevel: 49)),
                                                                 .conditioning: conditioning]))
        body.reach(metres, at: startedAt + seconds)
        guard case .figures(let paid) = RunPreview.read(body, at: startedAt + seconds) else { return WatchRunServer.newcomer }
        func before(_ skill: Skill, _ level: Int, at place: Double) -> Double {
            Double(LevelCurve.xp(forLevel: level)) - (paid.bySkill[skill] ?? 0) * place / metres
        }
        return WatchRunServer.player([.endurance: before(.endurance, 62, at: 5_000), .calves: before(.calves, 50, at: 2_300), .conditioning: conditioning])
    }

    /// As the server would pay it. The app's own scorer worked the figures out.
    static func result(_ body: RunBody, workoutID: String, at date: Date) throws -> ProgressionInboxItem {
        guard case .figures(let paid) = RunPreview.read(body, at: date), let player = body.figures else { throw CancellationError() }
        let awards = Skill.allCases.compactMap { skill -> WorkoutOutcomeSkillAward? in
            paid.bySkill[skill].flatMap { xp -> WorkoutOutcomeSkillAward? in
                guard xp > 0 else { return nil }
                let before = player.totalsBefore.first { $0.skill == skill.rawValue }?.earned ?? 0
                return WorkoutOutcomeSkillAward(skill: skill, xpAwarded: xp, totalXPBefore: before, totalXPAfter: before + xp,
                                                levelBefore: LevelCurve.level(forXP: Int(before)), levelAfter: LevelCurve.level(forXP: Int(before + xp)))
            }
        }
        let total = awards.reduce(0) { $0 + $1.xpAwarded }, others = Skill.allCases.count - awards.count, title = body.activity == .walking ? "Outdoor walk" : "Outdoor run"
        return .outcome(try WorkoutOutcomePayload(
            id: WatchTrainPractice.resultID, source: .healthKit, sourceWorkoutID: workoutID, workoutID: workoutID, workoutTitle: title, occurredAt: date, finalizedAt: date,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: total, totalLevelBefore: others + awards.reduce(0) { $0 + $1.levelBefore },
            totalLevelAfter: others + awards.reduce(0) { $0 + $1.levelAfter }, skillAwards: awards, reward: .sealed(dropID: workoutID),
            presentation: .init(contentVersion: 3, category: .rewardReady, categoryIdentifier: .rewardReady, title: "Loot found",
                                body: "\(XPFormat.whole(total)) XP earned from \(title).", iconToken: .adventureLog, actionIdentifier: .openLoot,
                                actionTitle: "Open loot", route: .workoutOutcome), seenAt: nil,
            kinetics: try Kinetics.forge(xp: total, bankedUnits: 1_500 * Kinetics.unitsPerXP)).validated())
    }

    /// What the server would say 6 km in this time had won.
    static func win(_ seconds: Double, after runs: [RunHistoryItem]) -> MedalWin? {
        let before = runs.map { MedalEffort(id: $0.id, workoutID: $0.id, startedAt: $0.startedAt, raceSeconds: $0.raceSeconds, metres: $0.distanceMetres) }
        let today = MedalEffort(id: "today", workoutID: "today", startedAt: startedAt, raceSeconds: seconds, metres: 6_000)
        return Medals(before + [today], kind: .running).win(ofWorkout: "today")
    }

    /// The boards of a run, and the pages that have none.
    enum Page: String {
        case run = "WatchRun", plain = "WatchRunPlain", pause = "WatchPause"
        case routines = "WatchRunRoutines", setUp = "WatchRunSetUp", with = "WatchRunWith", looking = "WatchRunLooking", clock = "WatchRunClock"
        case front = "WatchRunFront", far = "WatchRunFar", fireworks = "WatchRunFireworks", held = "WatchRunHeld", touched = "WatchRunTouched"
        case done = "WatchRunDone", ask = "WatchRunDoneAsk", discard = "WatchRunDiscard", saved = "WatchRunSaved", kinetics = "WatchRunKinetics", waiting = "WatchRunWaiting"
        case same = "WatchRunSame", play = "WatchRunPlay"
        case medals = "MedalWatch", won = "MedalWatchWon"
        /// `needs-one` of `WatchRunDoneAsk`, whose picture is at 6.00 km: here the drum is at 0.00.
        case askNone = "WatchRunDoneAskNone"

        /// Seconds from START, by which time it is drawn.
        var seconds: Double {
            switch self {
            case .looking: 9
            case .front: 1_381
            case .far: 1_026
            // As the stone of Calves 50 goes by.
            case .fireworks: 850
            case .done, .discard, .saved, .kinetics, .waiting, .same, .won: 1_950
            case .medals: 1_444
            default: 1_408
            }
        }
    }

    static func arrange(_ train: WatchTrain, _ practice: WatchTrainPractice, _ page: Page) async {
        guard let run = train.run else { return }
        practice.runs.history = page == .medals ? WatchRunServer.medals : page == .won ? WatchRunServer.beforeSilver : WatchRunServer.past
        practice.runs.player = page == .medals ? player(at: 4_302, 1_444) : player()
        practice.medals = page == .medals ? Set(Medal.allCases) : []
        practice.heartReference = heart
        practice.now = startedAt
        await train.becameActive()
        await train.openedList()
        await run.readRuns()
        train.pose(shown: nil)
        if page == .routines { return }
        run.open(.running)
        while run.aim?.metres != 6_000 { run.turnAim(by: Int((6_000 - (run.aim?.metres ?? 0)) / 1_000)) }
        if page == .with { run.isChoosing = true }
        guard ![.setUp, .with].contains(page) else { return }
        let isBlind = page == .clock || page == .ask || page == .askNone
        await run.start()
        if page == .play { return play(run, practice) }
        for second in stride(from: 5.0, through: page.seconds, by: 1) {
            practice.now = startedAt + second
            practice.session.latest = .init(beatsPerMinute: second > 1_408 && page == .medals ? 160 : beats(at: second), at: practice.now)
            // The wrist's own figure comes every few seconds.
            if page != .looking, !isBlind, second.truncatingRemainder(dividingBy: 3) == 1 || second == page.seconds {
                practice.session.measure(metres(at: second, isFurther: page == .medals), at: practice.now)
            }
            for _ in 0..<12 { await Task.yield() }
            run.live.tick()
            if page == .fireworks, run.live.body?.race?.stones.passed.isEmpty == false { break }
        }
        if isBlind { practice.session.measure(0, at: practice.now, signal: .refused) }
        for _ in 0..<50 { await Task.yield() }
        var isPosed = practice.now
        switch page {
        case .plain: run.showsNumbers = true
        case .touched: run.showsPause = true
        case .pause, .held:
            run.live.pause()
            practice.now += 42
            if page == .pause { run.turnGhost(by: 3) }
            isPosed = practice.now + 1
        case .front, .fireworks: isPosed += 1
        case .done, .discard, .saved, .kinetics, .waiting, .same, .ask, .askNone, .won:
            await run.finish()
            if page == .askNone { run.turnTyped(by: -60) }
            run.isAskingToDiscard = page == .discard
            isPosed = practice.now
            guard [.saved, .kinetics, .waiting, .same, .won].contains(page) else { break }
            practice.hasSignal = page != .waiting
            practice.runs.answer = page == .same ? .pending : .ok
            if page == .won { practice.runs.medal = win(1_950, after: WatchRunServer.beforeSilver) }
            if [.saved, .kinetics, .won].contains(page), let body = run.live.body { practice.result = try? result(body, workoutID: "practice", at: practice.now) }
            Task { await run.save() }
            try? await Task.sleep(for: .milliseconds(700))
            // Continue, on the page of who won the race. The medal comes after it.
            if page == .won { run.raceIsSeen() }
            // The end of the pour.
            isPosed = practice.now + 60
            run.hasPoured = page == .kinetics || page == .won
        default: break
        }
        run.pose(at: isPosed)
    }

    /// Against the wall's clock, a run that goes by itself.
    private static func play(_ run: WatchRun, _ practice: WatchTrainPractice) {
        let from = Date()
        Task {
            var second = 0.0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                await practice.pass(Date().timeIntervalSince(from) + startedAt.timeIntervalSince1970 - practice.now.timeIntervalSince1970)
                guard run.page == .going else { continue }
                second += 1
                practice.session.latest = .init(beatsPerMinute: beats(at: second), at: practice.now)
                if second > 4, Int(second) % 3 == 0 { practice.session.measure(metres(at: second), at: practice.now) }
            }
        }
    }
}
#endif
