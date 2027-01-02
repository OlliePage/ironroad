#if DEBUG
import Foundation
import IronroadCore
import Observation

/// A row on a machine that was written down, on the real pages, as `WrittenRace`
/// is of a run: held at its board, or going on from there with `--ironroad-race-plays`.
@MainActor @Observable
final class WrittenRow: RunSource {
    /// 2:18 for each 500 m of the first two, and quicker from there: 2:14 at the
    /// 2,750 m of `RowBehind`, and 2:02 at the 3,483 m of the others.
    private static let points: [(seconds: Double, metres: Double)] = [(0, 0), (276, 1_000), (552, 2_000), (731, 2_638), (761, 2_750.2), (828, 3_000), (923, 3_360.4),
                                                                      (953, 3_483.4), (1_323, 5_000)]

    /// `MedalRow` is six seconds before them, at 2:03.
    private static let medalPoints: [(seconds: Double, metres: Double)] = [(0, 0), (276, 1_000), (552, 2_000), (731, 2_638), (761, 2_750.2), (828, 3_000),
                                                                           (923, 3_361), (947, 3_458.4), (1_323, 5_000)]

    /// Ten minutes: slow after the first two, and stopped at 5:43. The other gets to the end.
    private static let timed: [(seconds: Double, metres: Double)] = [(0, 0), (139, 360), (227, 524), (343.7, 865), (600, 1_500), (3_600, 9_000)]
    private static let timedWon: [(seconds: Double, metres: Double)] = [(0, 0), (600, 2_050), (3_600, 12_300)]
    private static let isTimed = TrainFixture.photograph == .rowTimed || TrainFixture.photograph == .rowTimedWon

    /// Hold the same 5,000 m at four points. Both finishes follow the same row until 3,458 m.
    private enum RivalFrame: String, CaseIterable {
        case arrival, race, win, loss

        var seconds: Double {
            switch self {
            case .arrival: 681
            case .race: 929
            case .win: 1_324
            case .loss: 1_331
            }
        }

        var finished: Bool { self == .win || self == .loss }
    }

    private let rivalFrame: RivalFrame?
    let runs: RunsToRace
    private let points: [(seconds: Double, metres: Double)]
    private var body: RunBody?
    private var began = Date.distantPast
    private var stood = 0.0
    private var last = Date.distantPast
    private let isBehind: Bool
    private let strokes: Double
    private let before: RunHistoryItem?
    /// The row was over, and five minutes later somebody rowed 640 m on it.
    private(set) var unclaimed: Double?

    init(_ board: TrainFixture.Board, at instant: Date, moment: Double) {
        isBehind = board == .rowBehind
        let arguments = ProcessInfo.processInfo.arguments
        let frame = board == .row || board == .padRow ? RivalFrame.allCases.first { arguments.contains("--ironroad-rival-\($0.rawValue)") } : nil
        rivalFrame = frame
        let isOfMedals = board.isOfMedals, scored = Self.isTimed || frame != nil
        let seconds = frame?.seconds ?? (Self.isTimed ? 227 : isBehind ? 761.0 : isOfMedals ? 947 : 953)
        if let frame {
            // Lose ground, catch the ghost and draw level at halfway. Both sides of the chart
            // should survive Rook joining. Close to within three metres of him at 15:29.
            points = [(0, 0), (140, 505), (280, 991), (400, 1_442), (520, 1_901), (610, 2_250),
                      (680, 2_500), (790, 2_924), (850, 3_144), (899, 3_341.2125), (929, 3_458.4),
                      (frame == .loss ? RivalFrame.loss.seconds : RivalFrame.win.seconds, 5_000)]
        } else {
            points = Self.isTimed ? TrainFixture.photograph == .rowTimed ? Self.timed : Self.timedWon : isOfMedals ? Self.medalPoints : Self.points
        }
        strokes = isBehind ? 26 : isOfMedals || frame != nil ? 27 : 28
        // The newest first, for 5,000 m. The last was at 2:17, the usual is 2:19 and the best 2:14. With medals one was at 2:16, and the last holds bronze.
        let history: [Double] = frame != nil ? [1_360, 1_335, 1_344, 1_355] : Self.isTimed ? [600] : [1_372, 1_400, isOfMedals ? 1_360 : 1_412, 1_340, 1_426]
        let written = history.enumerated().map { index, time in
            RunHistoryItem(id: "row-\(index)", recordID: nil, title: "Row", startedAt: instant.addingTimeInterval(-86_400 * Double(3 + 4 * index)), activeSeconds: time,
                           raceSeconds: time, distanceMetres: Self.isTimed ? 2_000 : 5_000, hasTrack: false, source: "ironroad", isIndoor: true)
        }
        before = written.first
        runs = RunsToRace(activity: .rowing, target: Self.isTimed ? .seconds(600) : .metres(5_000), written: isOfMedals || (frame != nil && board == .padRow) ? WrittenRace.ranked(written, .rowing) : written, now: instant)
        runs.isIndoor = true
        runs.set(medals: isOfMedals ? Set(Medal.allCases) : [])
        runs.choose(.lastTime)
        let start = (WrittenRace.plays || Self.isTimed ? .now : instant).addingTimeInterval(-seconds - moment)
        (began, last) = (start, start)
        // Keep the usual boards quiet. --ironroad-rival exercises the real draw and crossing on both sizes of screen.
        let withRival = frame != nil || arguments.contains("--ironroad-rival")
        let season = withRival ? RookSample.outfit(arguments) : nil
        let runID = withRival ? WrittenRace.rivalID : UUID(uuidString: "00000000-0000-4000-8000-0000000000FF")!
        var made = RunBody(runID: runID, activity: .rowing, isIndoor: true, plannedMetres: Self.isTimed ? nil : 5_000, plannedSeconds: Self.isTimed ? 600 : nil, startedAt: start,
                           distanceSource: .machine, figures: scored ? Self.figures : RunBoards.figures(.rowing))
        var ghost = runs.ghost
        // The other boards were drawn before there were medals.
        if !board.isOfMedals { ghost?.medal = nil }
        // As in `WrittenRace`: held for 0:42, and still 10 m behind.
        if [.rowPause, .padRowPause].contains(board) { ghost = ghost?.settingOff(after: moment) }
        made.race = RaceState(activity: .rowing, plannedMetres: Self.isTimed ? nil : 5_000, ghost: ghost, medals: runs.medalGhosts,
                              levels: scored ? Dictionary(uniqueKeysWithValues: Self.skills.map { ($0.skill, LevelCurve.level(forXP: $0.xp)) }) : [.back: 56],
                              allowsRowRival: withRival)
        if let season { made.race?.meetRival(RivalSettings(state: .active), id: runID, season: season) }
        body = made
        for second in stride(from: 1.0, through: seconds + (Self.isTimed ? moment : 0), by: 1) { reach(start.addingTimeInterval(second)) }
        let here = start.addingTimeInterval(seconds)
        if [.machineWho, .padMachineWho].contains(board) { unclaimed = 640 }
        if [.rowPause, .rowGhost, .padRowPause].contains(board) || unclaimed != nil { hold(at: here) }
        if board == .rowGhost { body?.stepRace(isFaster: true, at: here.addingTimeInterval(1)) }
        if frame?.finished == true {
            body?.finish(at: here)
            body?.pauseRace(at: here)
            saved = .no
        } else if WrittenRace.plays { Task { await play() } }
    }

    private static let skills: [(skill: Skill, xp: Int)] = [(.conditioning, 2_060), (.quads, 152_500), (.back, 242_499), (.glutes, 118_000), (.hamstrings, 70_055), (.biceps, 60_500),
                                                            (.core, 18_840), (.calves, 81_500), (.endurance, 321_000)]
    private static var figures: TrainPlayerFigures {
        TrainPlayerFigures(schemaVersion: 1, scoringVersion: ScoringVersion.v10.id, instant: .now, bodyMassKilograms: 80, energyMultiplier: 1, trainingMultiplier: nil,
                           comebackMultiplier: nil, drinkMultiplier: nil,
                           totalsBefore: skills.map { .init(skill: $0.skill.rawValue, earned: Double($0.xp), granted: 0, decayed: 0, muscleMemory: 0) })
    }

    private func metres(at seconds: Double) -> Double {
        guard let next = points.firstIndex(where: { $0.seconds > seconds }), next > 0 else { return 5_000 }
        let from = points[next - 1], to = points[next]
        return from.metres + (to.metres - from.metres) * (seconds - from.seconds) / (to.seconds - from.seconds)
    }

    private func reach(_ now: Date) {
        guard var body, !body.clock.isPaused, now > last else { return }
        let seconds = now.timeIntervalSince(began) - stood
        body.reach(metres(at: seconds), at: now)
        // 2:34, 4:20, 8:24 and 0:35 of the board, or 0:29 of the one with medals.
        body.zones.add(now.timeIntervalSince(last), zone: ([154.0, 414, 918].firstIndex { seconds <= $0 } ?? 3) + 1)
        let metres = body.metres ?? 0
        if Self.isTimed || rivalFrame != nil {
            // Replay the full machine trace. Forecast at intervals during the rewind and each second on screen.
            if let rivalFrame, seconds < rivalFrame.seconds - 10, !Int(seconds).isMultiple(of: 30) {
                body.reachRace(at: now)
            } else if case .figures(let worth) = RunPreview.read(body, at: now) {
                body.reachRace(at: now, isLooking: false, worth: worth)
            } else {
                body.reachRace(at: now)
            }
            (last, self.body) = (now, body)
            return
        }
        body.reachRace(at: now, ahead: [LevelAhead(skill: .back, level: 57, atMetres: 3_983)], reached: [(.back, metres >= 3_983 ? 57 : 56)])
        last = now
        self.body = body
    }

    private var saved: RunSaved?
    private(set) var result: PhoneClaimedResult?
    var stage: RunStage? { saved.map(RunStage.finish) ?? body.map { $0.clock.isPaused ? .paused : .going } }
    var actions: RunActions {
        guard Self.isTimed || rivalFrame != nil else { return RunActions(pause: pause, resume: resume) }
        return RunActions(pause: pause, resume: resume, finish: {
            self.pause()
            self.body?.finishPressedAt = self.last
            self.saved = .no
        }, keepGoing: {
            self.saved = nil
            self.body?.finishPressedAt = nil
            self.resume()
        }, save: save, leave: { (self.saved, self.body) = (nil, nil) })
    }

    private func save() {
        saved = .waiting
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard let body, case .figures(let worth) = RunPreview.read(body, at: .now) else { return }
            let paid = RunSkillRow.rows(worth.bySkill, .rowing, Self.figures).map { row in
                (row.skill, worth.bySkill[row.skill] ?? 0, Double(Self.skills.first { $0.skill == row.skill }?.xp ?? 0) + (worth.bySkill[row.skill] ?? 0))
            }
            result = .init(outcome: TrainLogBoards.result(body.kind.name, hasChest: true, paid, carried: 774), pours: true)
        }
    }

    var race: RaceActions {
        RaceActions(step: { self.body?.stepRace(isFaster: $0, at: .now) }, choose: { self.body?.race($0, at: .now) }, medals: { self.body?.race(medals: $0) })
    }
    func refusals(for kind: WorkoutRecordingKind) -> [String] { [] }
    func runsToRace(_ activity: ActivityType) -> RunsToRace? { activity == .rowing ? runs : nil }
    func answer(_ answer: ActivityAnswer) {}
    func say(isOurs: Bool) { unclaimed = nil }
    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], planID: String?) async {}

    func reading(at now: Date) -> RunReading? {
        guard let body else { return nil }
        let metres = body.metres ?? 0
        if Self.isTimed || rivalFrame != nil {
            let now = rivalFrame != nil && !WrittenRace.plays ? last : now
            var worth: RunWorth?
            if case .figures(let figures) = RunPreview.read(body, at: now) {
                worth = RunWorth(total: figures.total, bySkill: figures.bySkill, next: figures.nextLevel.map { .init(level: $0.level, metres: $0.metresAway) })
            }
            let heart = rivalFrame.map { HeartRateReading(beats: $0 == .arrival ? 151 : 158, at: now) }
            let zone = rivalFrame.map { $0 == .arrival ? 3 : 4 }
            var reading = RunReading(body: body, now: now, signal: .good, heart: heart, heartZone: zone, worth: worth, before: before)
            reading.cadence = 27
            return reading
        }
        let awards = RunBoards.awards(.rowing).map { ($0.skill, $0.xp * metres / 5_000) }
        var reading = RunReading(body: body, now: now, signal: .good, heart: HeartRateReading(beats: isBehind ? 150 : 158, at: now), heartZone: isBehind ? 3 : 4,
                                 worth: RunWorth(total: metres * 4.8415, bySkill: Dictionary(uniqueKeysWithValues: awards), next: metres < 3_983 ? .init(level: 57, metres: 3_983 - metres) : nil))
        reading.cadence = strokes
        return reading
    }

    private func hold(at now: Date) {
        body?.clock.pause(at: now)
        body?.pauseRace(at: now)
    }

    private func pause() {
        reach(.now)
        hold(at: .now)
    }

    private func resume() {
        let now = Date.now
        stood += body?.clock.pausedFor(at: now) ?? 0
        body?.clock.resume(at: now)
        body?.resumeRace(at: now)
        last = now
    }

    private func play() async {
        while !Task.isCancelled {
            reach(.now)
            try? await Task.sleep(for: .seconds(1))
        }
    }
}
#endif
