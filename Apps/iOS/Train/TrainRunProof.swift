#if DEBUG
import Foundation
import IronroadCore
import Observation

/// A run without a recorder, for the contract's photographs and for looking at
/// the pages as they move. A board's figures stand still. With
/// `--ironroad-train-run` beside `--ironroad-train-fixture` the Run tile is
/// there, and a run goes by itself at 3 m/s, or at the metres a second that follow.
@MainActor @Observable
final class RunProof: RunSource {
    private(set) var stage: RunStage?
    private(set) var result: PhoneClaimedResult?
    private(set) var win: MedalWin?
    private(set) var owesClimb = false
    private var body: RunBody?
    private var signal: DistanceReading.Signal?
    private var heart: Double?
    private var before: RunHistoryItem?
    @ObservationIgnored private var refused: [String] = []
    @ObservationIgnored private var going: Task<Void, Never>?
    @ObservationIgnored private let speed: Double

    init(speed: Double) { self.speed = speed }

    func refusals(for kind: WorkoutRecordingKind) -> [String] { refused }

    func reading(at now: Date) -> RunReading? {
        body.map { body in
            let zone = heart.map { $0 >= 150 ? 4 : 3 }
            return RunReading(body: body, now: now, signal: signal, heart: heart.map { HeartRateReading(beats: $0, at: now) }, heartZone: zone,
                              worth: body.stretches != nil ? Self.worth(held: body, at: now)
                                  : body.distance.map { Self.worth($0, body.activity, isDone: body.finishPressedAt != nil) }, before: before)
        }
    }

    func climbStarted() { owesClimb = false }

    // MARK: - One that goes by itself

    var actions: RunActions {
        RunActions(
            pause: { self.body?.clock.pause(at: .now); self.body?.pauseRace(at: .now); self.stage = .paused },
            resume: goOn,
            finish: {
                self.body?.finishPressedAt = .now
                self.body?.clock.pause(at: .now)
                self.stage = .finish(.no)
            },
            keepGoing: {
                self.body?.finishPressedAt = nil
                self.goOn()
            },
            type: { self.body?.typedMetres = $0 }, typeWatts: { self.body?.typedWatts = $0 },
            save: {
                self.stage = .finish(.waiting)
                Task {
                    try? await Task.sleep(for: .seconds(0.4))
                    self.win = MedalClimbReview.value(after: "--ironroad-train-medal").flatMap(MedalClimbReview.win)
                    self.owesClimb = self.win != nil
                    try? await Task.sleep(for: .seconds(0.8))
                    if let body = self.body { self.result = .init(outcome: RunBoards.result(body, carried: 1_500, hasChest: true), pours: true) }
                }
            },
            discard: end, leave: end,
            skipHold: { self.changeHold { $0.skip(at: $1) } }, holdLonger: { self.changeHold { $0.holdLonger(at: $1) } })
    }

    private func goOn() {
        let now = Date.now
        body?.clock.resume(at: now)
        if let active = body?.clock.activeSeconds(at: now) { body?.stretches?.getReady(at: active) }
        body?.resumeRace(at: now)
        stage = .going
    }

    private func changeHold(_ change: (inout StretchSession, Double) -> Void) {
        followStretches()
        guard stage == .going, let active = body?.clock.activeSeconds(at: .now), var stretches = body?.stretches else { return }
        change(&stretches, active)
        body?.stretches = stretches
        followStretches()
    }

    /// On to the next hold by itself, and to the finish after the last.
    private func followStretches() {
        guard stage == .going, body?.stretches != nil else { return }
        _ = body?.followStretches(to: .now)
        guard let over = body?.stretchesEndedAt else { return }
        body?.clock.pause(at: over)
        body?.finishPressedAt = over
        stage = .finish(.no)
    }

    func startStretches() async {
        body = RunBody(runID: UUID(), activity: .stretching, isIndoor: true, plannedMetres: nil, startedAt: .now, distanceSource: .typed,
                       figures: RunBoards.figures(.stretching))
        body?.stretches = StretchSession()
        stage = .going
        going = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.25))
                followStretches()
            }
        }
    }

    var race: RaceActions {
        RaceActions(step: { self.body?.stepRace(isFaster: $0, at: .now) }, choose: { self.body?.race($0, at: .now) }, medals: { self.body?.race(medals: $0) })
    }

    var measures: Bool { DeviceWords.kind == "iPhone" }

    func runsToRace(_ activity: ActivityType) -> RunsToRace? {
        let swim = RunHistoryItem(id: "swim", recordID: nil, title: "Swimming", startedAt: TrainFixture.instant.addingTimeInterval(-86_400 * 7),
                                  activeSeconds: 1_680, raceSeconds: 1_740, distanceMetres: 1_200, hasTrack: false, source: "ironroad", isIndoor: true)
        return RunsToRace(activity: activity, target: .none,
                          written: activity == .running ? WrittenRace.pastRuns(TrainFixture.instant) : activity == .swimming ? [swim] : [], now: TrainFixture.instant)
    }

    private func end() {
        going?.cancel()
        (stage, body, result, win, owesClimb) = (nil, nil, nil, nil, false)
    }

    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost]) async {
        let isMeasured = aim.kind.isMeasured && measures
        body = RunBody(runID: UUID(), activity: aim.kind.activity, isIndoor: aim.kind.isIndoor, plannedMetres: aim.target.metres, plannedSeconds: aim.target.seconds,
                       startedAt: .now,
                       distanceSource: isMeasured ? .gps : .typed, figures: RunBoards.figures(aim.kind.activity))
        body?.race = RaceState(activity: aim.kind.activity, plannedMetres: aim.target.metres, ghost: isMeasured ? ghost : nil,
                               medals: isMeasured ? medals : [])
        signal = isMeasured ? .looking : nil
        stage = .going
        going = Task { [speed] in
            var metres = 0.0, seconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard stage == .going else { continue }
                seconds += 1
                if !isMeasured { body?.reachRace(at: .now) }
                if seconds > 4 { body?.zones.add(1, zone: seconds < 20 ? 2 : 3); heart = 128 + Double(seconds % 9) }
                guard isMeasured, seconds > 3 else { continue }
                signal = .good
                metres += speed
                body?.reach(metres, at: .now)
                body?.reachRace(at: .now)
            }
        }
    }

    func answer(_ answer: ActivityAnswer) { stage = .finish(.waiting) }

    private static func worth(_ metres: Double, _ activity: ActivityType, isDone: Bool) -> RunWorth {
        let awards = RunBoards.awards(activity), whole = RunBoards.metres(activity)
        // The board's figures at the board's distance, and in proportion elsewhere.
        let share = metres / whole
        if activity == .running, !isDone, abs(metres - RunBoards.running) < 1 {
            return RunWorth(total: 25_377, bySkill: [:], next: .init(level: 62, metres: 820))
        }
        return RunWorth(total: RunBoards.total(activity) * share, bySkill: Dictionary(uniqueKeysWithValues: awards.map { ($0.skill, $0.xp * share) }),
                        next: .init(level: 62, metres: max(10, 5_000 - metres)))
    }

    /// By the app's own scorer: a stretch has no board's figures to go by.
    private static func worth(held body: RunBody, at now: Date) -> RunWorth? {
        guard case .figures(let figures) = RunPreview.read(body, at: now) else { return nil }
        return RunWorth(total: figures.total, bySkill: figures.bySkill, next: nil)
    }

    // MARK: - A board's

    /// 28 seconds into the fourth hold, 2 after it, and at the end of the list.
    private func stretch(_ board: TrainFixture.Board, at now: Date) {
        let active: Double = board == .stretchSides ? 202 : board == .stretchDone ? 400 : 183
        let end = board == .stretchPaused ? now.addingTimeInterval(-48) : now
        var made = RunBody(runID: UUID(uuidString: "00000000-0000-0000-0000-000000000021")!, activity: .stretching, isIndoor: true, plannedMetres: nil,
                           startedAt: end.addingTimeInterval(-active), distanceSource: .typed, figures: RunBoards.figures(.stretching))
        made.stretches = StretchSession()
        _ = made.followStretches(to: end)
        if [.stretchPaused, .stretchDone].contains(board) { made.clock.pause(at: end) }
        if board == .stretchDone { made.finishPressedAt = end }
        body = made
        stage = board == .stretchDone ? .finish(.no) : board == .stretchPaused ? .paused : .going
    }

    init(_ board: TrainFixture.Board, at now: Date) {
        speed = 0
        typealias B = TrainFixture.Board
        if [B.runPickRefused].contains(board) { refused = [RunCopy.locationIsOff(on: DeviceWords.kind), RunCopy.healthIsOff] }
        guard !board.setsUpRun, !board.listsStretches else { return }
        guard !board.isStretch else {
            stretch(board, at: now)
            return
        }

        let isWalk = [B.runDoneWalk, .runSavedWalk].contains(board), isRow = board.isRow, isRide = board.isRide
        let activity: ActivityType = isRide ? .cycling : isRow ? .rowing : isWalk ? .walking : .running
        let isTyped = board.isTypedRow || [B.runClock, .runDoneAsk, .padRunPlain, .padRunHeart, .padRunTall, .padRunNarrow, .padRunTallHeart,
                                           .padRunNarrowHeart, .padRunHeld, .padRunDoneAsk, .rideClock, .rideDoneAsk].contains(board)
        let isDone = board.endsRun
        // To the end where it is one, and how far that is.
        let whole: (metres: Double, seconds: Double) = switch activity {
        case .cycling: (20_000, 2_372)
        case .rowing: (5_000, 1_360)
        case .walking: (4_400, 3_010)
        default: (6_000, 2_008)
        }
        let seconds: Double = isDone || isWalk ? whole.seconds : isRide ? 1_665 : 1_408
        let isShort = isRow || [B.runDoneAsk, .padRunDoneAsk].contains(board), planned: Double = isRide ? 20_000 : isShort ? 5_000 : 6_000
        let measures: ActivityDistanceSource = isTyped ? .typed : isRow || isRide ? .machine : .gps
        let hold: Double = [B.runHeld, .padRunHeld].contains(board) ? 48 : 0
        let start = now.addingTimeInterval(-seconds - hold)
        var made = RunBody(runID: UUID(uuidString: "00000000-0000-0000-0000-000000000006")!, activity: activity, isIndoor: isRow || isRide,
                           plannedMetres: planned, startedAt: start, distanceSource: measures, figures: RunBoards.figures(activity))
        if board == .runLooking {
            made = RunBody(runID: made.runID, activity: activity, isIndoor: false, plannedMetres: 6_000, startedAt: now.addingTimeInterval(-9),
                           distanceSource: .gps, figures: made.figures)
        } else if isTyped {
            // The finish types the distance that was set.
        } else {
            for (metres, second) in isDone || isWalk ? [(whole.metres, whole.seconds)] : RunBoards.track {
                made.reach(metres, at: start.addingTimeInterval(second))
            }
        }
        for (zone, time) in [226.0, 384, 723, 75, 0].enumerated() { made.zones.add(time, zone: zone + 1) }
        made.race = RaceState(activity: activity, plannedMetres: made.plannedMetres, ghost: nil)
        made.reachRace(at: start.addingTimeInterval(seconds))
        if hold > 0 { made.clock.pause(at: start.addingTimeInterval(seconds)) }
        if isDone { made.finishPressedAt = now; made.clock.pause(at: now) }
        // Both are paid for 201 W over 39:32. The bike of `RideDone` told them, and that of
        // `RideDoneAsk` told nothing, so there both figures were typed.
        if board == .rideDoneAsk {
            made.typedWatts = 201
        } else if isRide, !isTyped {
            var power = PowerAverage()
            for second in [0.0, 1] { power.take(MachineReading(watts: 201), at: start.addingTimeInterval(second), paused: false) }
            made.power = power
        }
        body = made
        signal = isTyped ? nil : board == .runLooking ? .looking : .good
        heart = [B.runPlain, .padRunHeart, .padRunTallHeart, .padRunNarrowHeart, .runHeld].contains(board) ? 159 : nil
        if isDone {
            let ahead: Double = isRide ? 232 : isWalk ? 140 : isRow ? 44 : 58
            before = RunHistoryItem(id: "before", recordID: nil, title: "Run", startedAt: start.addingTimeInterval(-86_400 * 5), activeSeconds: seconds,
                                    raceSeconds: seconds, distanceMetres: (isTyped && !isRide ? 5_000 : RunBoards.metres(activity)) - ahead, hasTrack: true, source: "ironroad")
        }
        if board.isPaidRun { result = .init(outcome: RunBoards.result(made, carried: board == .runDonePlain ? nil : 1_500, hasChest: board != .runDonePlain), pours: true) }
        win = board.medal.flatMap(MedalClimbReview.win)
        owesClimb = win != nil && !board.isPaidRun
        stage = switch board {
        case .runHeld, .padRunHeld: .paused
        case .runDoneNoSignal, .padRunDoneNoSignal:
            .finish(.kept(words: WorkoutLogCopy.saved(on: DeviceWords.kind), note: WorkoutLogCopy.sendsWithSignal))
        case .runDoneSame, .padRunDoneSame: .finish(.asks(RunBoards.question))
        default: isDone ? .finish(board.isPaidRun || win != nil ? .waiting : .no) : .going
        }
    }
}

extension TrainFixture.Board {
    var isPad: Bool { rawValue.hasPrefix("Pad") }
    /// The page before START.
    var setsUpRun: Bool { [.runPick, .runPickNone, .runPickRefused, .padRunPick, .exerciseSwim, .ridePick].contains(self) || picksGhost }
    /// A row by itself.
    var isRow: Bool { isTypedRow || isRowOnItsWay || isRowOfAMachine }
    /// Its distance is typed.
    var isTypedRow: Bool { [.rowClock, .rowDoneAsk, .padRowClock].contains(self) }
    /// On a machine, and not at its end.
    var isRowOnItsWay: Bool { [.row, .rowBehind, .rowPause, .rowGhost, .rowPlain, .padRow, .padRowPause, .padRowPlain].contains(self) }
    /// On a bicycle: a gym's, but for `ridePick`.
    var isRide: Bool { rawValue.hasPrefix("Ride") || rawValue.hasPrefix("PadRide") }
    /// The finish of one that a machine measured.
    private var isRowOfAMachine: Bool { [.rowDone, .runDoneRow, .runSavedRow, .padRowDone].contains(self) }
    /// A guided one. `stretch` is a hold in a workout.
    var isStretch: Bool { listsStretches || [.stretchSides, .stretchHold, .stretchPaused, .stretchDone, .padStretch].contains(self) }
    /// Before one is begun.
    var listsStretches: Bool { [.stretchList, .stretchReady, .padStretchReady].contains(self) }
    /// 21:36 before it, 21:40 and 21:41 on the way, 21:43 at the end.
    private var stretchInstant: TimeInterval {
        switch self {
        case .stretchList, .stretchReady, .padStretchReady: 1_798_407_360
        case .stretchSides, .stretchPaused: 1_798_407_660
        case .stretchDone: 1_798_407_780
        default: 1_798_407_600
        }
    }
    var picksGhost: Bool { [.pickDone, .pickFast, .pickHistory, .pickNear, .pickPace, .medalHistory, .medalPick, .medalTwo, .medalOne, .medalNear, .medalNone, .medalNew].contains(self) }
    /// Somebody can be raced on it.
    var isRace: Bool { [.runPick, .runPlain, .run, .runBehind, .runFar, .runPass, .runPause, .runGhost, .pickNobody, .pickRun, .medalRun, .medalNumbers, .medalPause,
                               .ridePick, .ride, .rideBehind, .rideLevel, .ridePause, .rideGhost, .ridePlain].contains(self) || picksGhost }
    var isPaidRun: Bool { [.runSavedRun, .runSavedWalk, .runSavedRow, .runDonePlain, .padRunSaved, .medalDone, .padMedalDone].contains(self) }
    /// What it wins, in `MedalClimbReview`'s words.
    var medal: String? {
        switch self {
        case .medalBronze: "bronze"
        case .medalSilver, .medalDone, .padMedalDone: "silver"
        case .medalGold, .padMedalGold: "gold"
        case .medalFirst: "first"
        default: nil
        }
    }
    var endsRun: Bool {
        isPaidRun || medal != nil || [.rowDoneAsk, .rowDone, .runDoneRow, .padRowDone, .rideDone, .rideDoneAsk, .padRideDone,
                      .runDoneRun, .runDoneWalk, .runDoneAsk, .runDoneNoSignal, .runDoneSame, .runDoneDiscard, .padRunDone, .padRunDoneAsk, .padRunDoneNoSignal,
                      .padRunDoneSame].contains(self)
    }
    var isRun: Bool {
        setsUpRun || endsRun || isRace || isRow || isRide || isStretch || [.runPlain, .runBare, .runLooking, .runClock, .runHeld, .padRunPlain, .padRunHeart, .padRunTall, .padRunNarrow,
                                 .padRunTallHeart, .padRunNarrowHeart, .padRunHeld].contains(self)
    }
    /// 06:58 before it, 07:21 on the way, 07:32 at the end.
    var runInstant: TimeInterval { isStretch ? stretchInstant : setsUpRun ? 1_798_354_680 : endsRun ? 1_798_356_720 : 1_798_356_060 }
}

/// The figures the boards of a run are drawn with.
enum RunBoards {
    static let running = 4_180.0
    static func metres(_ activity: ActivityType) -> Double { activity == .cycling ? 20_000 : activity == .walking ? 4_400 : activity == .rowing ? 5_000 : 6_000 }

    /// 5:40, 5:43, 5:43 and 5:26, then the last half minute at 4:55.
    static let track: [(Double, Double)] = [(1_000, 340), (2_000, 683), (3_000, 1_026), (4_000, 1_352), (4_078.3, 1_378), (4_180, 1_408)]

    typealias Award = (skill: Skill, xp: Double, level: Int, have: Double)
    static func awards(_ activity: ActivityType) -> [Award] {
        if activity == .stretching { return [(.flexibility, 1_037.8, 41, 2_995.5)] }
        if activity == .cycling { return [(.endurance, 13_036, 61, 18_490), (.quads, 4_302, 55, 3_500), (.glutes, 4_302, 51, 4_100)] }
        guard activity != .rowing else {
            return [(.endurance, 12_167, 61, 18_490), (.back, 4_013, 56, 21_300), (.hamstrings, 4_014, 49, 1_450), (.core, 4_014, 44, 2_300)]
        }
        return activity == .walking
            ? [(.endurance, 8_602, 61, 18_490), (.calves, 2_839, 47, 5_905), (.quads, 2_839, 55, 3_500), (.glutes, 2_840, 51, 4_100)]
            : [(.endurance, 15_701, 61, 18_490), (.conditioning, 5_181, 58, 7_000), (.calves, 5_181, 47, 5_905), (.quads, 5_181, 55, 3_500),
               (.hamstrings, 5_181, 49, 1_450)]
    }
    static func total(_ activity: ActivityType) -> Double { activity == .cycling ? 21_640 : activity == .walking ? 17_120 : activity == .rowing ? 24_208 : activity == .stretching ? 1_037.8 : 36_426 }

    static func figures(_ activity: ActivityType) -> TrainPlayerFigures {
        // A stretch is paid by the scorer itself, and so by rules that know one.
        TrainPlayerFigures(schemaVersion: 1, scoringVersion: activity == .stretching ? ScoringVersion.v9.id : 1, instant: TrainFixture.instant, bodyMassKilograms: nil, energyMultiplier: 1,
                           trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: awards(activity).map {
                               .init(skill: $0.skill.rawValue, earned: Double(LevelCurve.xp(forLevel: $0.level)) + $0.have, granted: 0, decayed: 0,
                                     muscleMemory: 0)
                           })
    }

    static func result(_ body: RunBody, carried: Double?, hasChest: Bool) -> WorkoutOutcomePayload {
        let all = awards(body.activity)
        let share = body.stretches != nil ? body.paidSeconds(at: body.end(at: .now)) / 360 : (body.distance ?? 0) / metres(body.activity)
        // The total is made before the rows are rounded, so the five do not add up to it.
        let rest = (total(body.activity) - all.reduce(0) { $0 + $1.xp }) / Double(all.count)
        return TrainLogBoards.result(body.kind.name, hasChest: hasChest, all.map {
            let xp = ($0.xp + rest) * share
            return ($0.skill, xp, Double(LevelCurve.xp(forLevel: $0.level)) + $0.have + xp)
        }, carried: carried)
    }

    static let question = ActivityQuestionPayload(
        recordID: "run", source: .health, prompt: "Same activity?",
        detail: "Two apps recorded a run at about 07:00. Count them once or twice?", sameLabel: "Same run", separateLabel: "Two runs")
}
#endif
