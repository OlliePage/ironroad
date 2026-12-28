#if DEBUG
import Foundation
import IronroadCore
import Observation

/// A race that was written down, on the real pages, by the distance between you
/// and the ghost at each kilometre. `--ironroad-train-state <board>` opens it at
/// that board and holds it, `--ironroad-train-moment <milliseconds>` that long
/// after. With `--ironroad-race-plays` it goes on from there and can be paused
/// and raced against anybody, and `--ironroad-race-at <kilometres>` begins it elsewhere.
@MainActor @Observable
final class WrittenRace: RunSource {
    static let plays = ProcessInfo.processInfo.arguments.contains("--ironroad-race-plays")
    private static let at: Double? = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--ironroad-race-at").flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil }
    }()

    /// `RunFar` is of a ghost out of sight, so in that one it falls 49 m behind.
    private static let farthest = ProcessInfo.processInfo.arguments.contains("RunFar") ? 49.0 : 46
    private static let gaps: [(km: Double, metres: Double)] = [(0, 0), (0.5, -9), (1.1, -5), (1.7, -26), (2.3, -14), (3, -36), (3.6, -26), (4, 0), (4.5, farthest),
                                                              (4.85, 28), (5, 32), (5.6, 50), (6, 58), (7, 60)]
    /// Seconds at each metre.
    private static let clock: [Double] = (0...7_000).map { metre in
        let km = Double(metre) / 1_000
        let next = max(1, gaps.firstIndex { $0.km >= km } ?? gaps.count - 1), from = gaps[next - 1], to = gaps[next]
        let part = (km - from.km) / (to.km - from.km)
        return (km - (from.metres + (to.metres - from.metres) * part * part * (3 - 2 * part)) / 1_000) * 338
    }
    /// Kilometres from START.
    private static let places = ["RunBehind": 3.62, "RunLockBehind": 3.62, "RunFar": 4.5, "RunPass": 4.0, "PickNobody": 2.6, "PickRun": 2.6,
                                 "MedalRun": 4.35, "MedalNumbers": 4.35, "MedalPause": 4.35]
    /// The 47 runs of the board, the newest first: day, kilometres and seconds.
    private static let written = """
        22-12:6:2028 19-12:5:1735 15-12:10.4:3661 13-12:4.2:1432 9-12:4.2:1470 6-12:10:3390 4-12:8.2:2919 1-12:3:1029 29-11:6.4:2214 25-11:4.2:1420 \
        22-11:4.2:1541 18-11:3:1104 14-11:5:1595 11-11:10:3410 7-11:10:3630 5-11:5:1670 1-11:5:1750 28-10:5:1830 26-10:10:3570 22-10:10.4:3630 \
        20-10:10:3740 15-10:5:1775 13-10:8.2:2755 9-10:3:1113 6-10:7.1:2599 2-10:6:2166 28-9:7.1:2520 25-9:5:1715 20-9:5:1685 16-9:6:2190 \
        12-9:6:2160 9-9:10:3420 7-9:8.2:2936 4-9:6:2046 31-8:6.4:2138 26-8:4.2:1541 22-8:6:2118 17-8:6:2220 13-8:10:3670 11-8:4.2:1466 \
        7-8:12:4104 5-8:12:4284 31-7:10:3660 28-7:12:4344 23-7:6:1998 19-7:6:2052 15-7:4.2:1525
        """

    let runs: RunsToRace
    /// Nil before START.
    private var body: RunBody?
    private var stood = 0.0
    /// The board of the map has another level than the road's.
    private var calves = 49
    private var last = Date.distantPast
    private var started = Date.distantPast

    init(_ board: TrainFixture.Board, at instant: Date, moment: Double?) {
        // You go past at 4.00 km, and the words have come up half a second later.
        let moment = moment ?? (board == .runPass ? 0.5 : 0)
        let written = board.isOfMedals ? Self.ranked(Self.runs(of: board, instant)) : Self.pastRuns(instant)
        runs = RunsToRace(activity: .running, target: .metres(board == .medalNear ? 15_000 : 6_000), written: written, now: instant)
        runs.set(medals: board.isOfMedals ? Set(Medal.allCases) : [])
        switch board {
        case .pickNobody, .runLockPlain: runs.choose(.nobody)
        case .pickDone, .pickRun: runs.pick(written[4])
        case .pickPace: runs.pace = 330; runs.choose(.setPace)
        case let board where board.isOfMedals: runs.pace = 335; runs.choose(.setPace)
        default: runs.choose(.lastTime)
        }
        guard !board.setsUpRun else { return }

        if board == .runMap { calves = 47 }
        // A hair past it, or the metre is not quite run.
        let opened = Self.clock[min(Int((Self.at ?? Self.places[board.rawValue] ?? 4.18) * 1_000), 7_000)] + 0.001
        begin(at: (Self.plays ? .now : instant).addingTimeInterval(-opened - moment), against: runs.ghost, medals: runs.medalGhosts)
        for second in stride(from: 1.0, to: opened, by: 1) { reach(started.addingTimeInterval(second)) }
        let here = started.addingTimeInterval(opened)
        reach(here)
        if [.runPause, .runGhost, .runLockPause, .medalPause].contains(board) { hold(at: here) }
        if board == .runGhost {
            body?.stepRace(isFaster: true, at: here.addingTimeInterval(1))
            body?.stepRace(isFaster: true, at: here.addingTimeInterval(1.1))
        }
        for second in stride(from: 1.0, through: moment, by: 1) { reach(here.addingTimeInterval(second)) }
        if Self.plays { Task { await play() } }
    }

    static func pastRuns(_ instant: Date) -> [RunHistoryItem] {
        written.split(separator: " ").map { $0.split(separator: ":") }.map { part in
            let day = part[0].split(separator: "-").compactMap { Int($0) }
            let date = Calendar.current.date(from: DateComponents(year: 2026, month: day[1], day: day[0], hour: 8)) ?? instant
            return RunHistoryItem(id: String(part[0]), recordID: nil, title: "Run", startedAt: date, activeSeconds: Double(part[2]) ?? 0,
                                  raceSeconds: Double(part[2]) ?? 0, distanceMetres: (Double(part[1]) ?? 0) * 1_000, hasTrack: false, source: "health")
        }
    }

    /// Fewer of them for the boards on which medals are missing.
    private static func runs(of board: TrainFixture.Board, _ instant: Date) -> [RunHistoryItem] {
        let all = pastRuns(instant)
        func keeping(_ days: [String]) -> [RunHistoryItem] { all.filter { $0.distanceMetres != 6_000 || days.contains($0.id) } }
        switch board {
        case .medalTwo: return keeping(["22-12", "2-10", "16-9"])
        case .medalOne: return keeping(["22-12", "2-10"])
        case .medalNone: return all.filter { ["22-12", "19-12", "6-12"].contains($0.id) }
        case .medalNew: return []
        default: return all
        }
    }

    /// The same runs with the medals the server would give them.
    private static func ranked(_ runs: [RunHistoryItem]) -> [RunHistoryItem] {
        let medals = Medals(runs.map {
            MedalEffort(id: $0.id, workoutID: $0.id, startedAt: $0.startedAt, raceSeconds: $0.raceSeconds, metres: $0.distanceMetres)
        }, kind: .running).all
        return runs.map { run in
            RunHistoryItem(id: run.id, recordID: nil, title: run.title, startedAt: run.startedAt, activeSeconds: run.activeSeconds, raceSeconds: run.raceSeconds,
                           distanceMetres: run.distanceMetres, hasTrack: false, source: run.source, workoutID: run.id,
                           medal: medals.first { $0.effort.id == run.id }?.medal, distance: MedalKind.running.distance(of: run.distanceMetres))
        }
    }

    private func begin(at start: Date, against ghost: Ghost?, medals: [MedalGhost]) {
        (started, last, stood) = (start, start, 0)
        var made = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: runs.target.metres, startedAt: start, distanceSource: .gps)
        made.race = RaceState(activity: .running, plannedMetres: runs.target.metres, ghost: ghost, medals: medals, levels: [.endurance: 61, .calves: calves])
        body = made
    }

    private static func distance(at seconds: Double) -> Double {
        guard let next = clock.firstIndex(where: { $0 > seconds }), next > 0 else { return Double(clock.count - 1) }
        return Double(next - 1) + (seconds - clock[next - 1]) / (clock[next] - clock[next - 1])
    }

    private func reach(_ now: Date) {
        guard var body, !body.clock.isPaused, now >= last else { return }
        body.reach(Self.distance(at: now.timeIntervalSince(started) - stood), at: now)
        // 3:46, 6:24, 12:03 and 1:15 of the board, in its order.
        let zones = [226.0, 610, 1_333].firstIndex { now.timeIntervalSince(started) <= $0 } ?? 3
        body.zones.add(now.timeIntervalSince(last), zone: zones + 1)
        let metres = body.metres ?? 0
        body.reachRace(at: now, ahead: [LevelAhead(skill: .endurance, level: 62, atMetres: 5_000), LevelAhead(skill: .calves, level: calves + 1, atMetres: 2_300)],
                       reached: [(.endurance, metres >= 5_000 ? 62 : 61), (.calves, metres >= 2_300 ? calves + 1 : calves)])
        last = now
        self.body = body
    }

    var stage: RunStage? { body.map { $0.clock.isPaused ? .paused : .going } }
    var result: PhoneClaimedResult? { nil }
    var actions: RunActions { RunActions(pause: pause, resume: resume) }
    var race: RaceActions {
        RaceActions(step: { self.body?.stepRace(isFaster: $0, at: .now) }, choose: { self.body?.race($0, at: .now) }, medals: { self.body?.race(medals: $0) })
    }
    func refusals(for kind: WorkoutRecordingKind) -> [String] { [] }
    func runsToRace(_ activity: ActivityType) -> RunsToRace? { activity == .running ? runs : nil }
    func answer(_ answer: ActivityAnswer) {}

    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost]) async {
        begin(at: .now, against: ghost, medals: medals)
        Task { await play() }
    }

    func reading(at now: Date) -> RunReading? {
        guard let body else { return nil }
        let metres = body.metres ?? 0
        return RunReading(body: body, now: now, signal: .good, heart: HeartRateReading(beats: 159, at: now), heartZone: 4,
                          worth: RunWorth(total: metres * 6.071, bySkill: [:], next: metres < 5_000 ? .init(level: 62, metres: 5_000 - metres) : nil))
    }

    private func hold(at now: Date) {
        body?.clock.pause(at: now)
        body?.pauseRace(at: now)
    }

    private func pause() {
        let now = Date.now
        reach(now)
        hold(at: now)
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
