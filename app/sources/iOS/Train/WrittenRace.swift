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

    // The same draw on every replay. Byte 14 gives the usual 1.05 pace of the
    // row boards, so the two finishes still land on opposite sides of Rook.
    static let rivalID = UUID(uuidString: "00000000-0000-4000-8000-000000009F01")!

    static func meetRival(_ season: RivalSeason, in body: inout RunBody) {
        let runID = body.runID
        if body.distanceSource == .machine, let kind = body.kind.machine {
            body.machine = SavedMachine(id: runID, odometer: MachineOdometer(kind: kind))
        }
        body.race?.meetRival(RivalSettings(state: .active), id: runID, season: season)
    }

    private static let at: Double? = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--ironroad-race-at").flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil }
    }()

    /// `RunFar` is of a ghost out of sight, so in that one it falls 49 m behind.
    private static let farthest = ProcessInfo.processInfo.arguments.contains("RunFar") ? 49.0 : 46
    private static let gaps: [(km: Double, metres: Double)] = [(0, 0), (0.5, -9), (1.1, -5), (1.7, -26), (2.3, -14), (3, -36), (3.6, -26), (4, 0), (4.5, farthest),
                                                              (4.85, 28), (5, 32), (5.6, 50), (6, 58), (7, 60)]
    /// Of a ride of 20 km on a gym's bike, against 30.0 km/h.
    private static let rideGaps: [(km: Double, metres: Double)] = [(0, 0), (2, -40), (5, -85), (8, -160), (10, -152), (10.7, -132), (11.4, -112.5), (13.5, 1.5),
                                                                  (14.2, 80.6), (14.75, 187), (15.3, 181), (20, 232), (21, 232)]
    /// Of a run for a time, whose ghost is the 5.2 km of the Thursday: 14 m ahead after ten and a half minutes.
    private static let timedGaps: [(km: Double, metres: Double)] = [(0, 0), (0.22, -9), (0.49, -5), (0.76, -26), (1, -14.8), (1.35, -36), (1.62, -26),
                                                                   (1.776, 1), (1.878, 14), (2.4, 20), (3, 24)]
    private static let runClock = paced(clock(gaps, secondsPerKilometre: 338), [(2_600, 0.354), (3_620, 0.332)]),
                       timedClock = paced(clock(timedGaps, secondsPerKilometre: 338), [(1_878, 0.295)]), rideClock = clock(rideGaps, secondsPerKilometre: 120)

    /// Seconds at each metre.
    private static func clock(_ gaps: [(km: Double, metres: Double)], secondsPerKilometre: Double) -> [Double] {
        func curve(_ km: Double) -> Double {
            let next = max(1, gaps.firstIndex { $0.km >= km } ?? gaps.count - 1), from = gaps[next - 1], to = gaps[next]
            let part = (km - from.km) / (to.km - from.km)
            return from.metres + (to.metres - from.metres) * part * part * (3 - 2 * part)
        }
        return (0...Int((gaps.last?.km ?? 1) * 1_000)).map { metre in
            let km = Double(metre) / 1_000
            var gap = curve(km)
            // The boards at 4.18 km say the pace of that moment, 4:55, and the app says that of the last thirty seconds. So those are run evenly.
            if secondsPerKilometre == 338, km > 4, km < 4.18 {
                let won: Double = (4_180 - Double(metre)) * (1 - 295.0 / 338.0)
                gap = min(gap, max(0.65, curve(4.18) - won))
            }
            return (km - gap / 1_000) * secondsPerKilometre
        }
    }
    /// The boards' own paces, which the page takes from the last thirty seconds. The time at each place stays.
    private static func paced(_ clock: [Double], _ paces: [(place: Int, pace: Double)]) -> [Double] {
        var paced = clock
        for (place, pace) in paces {
            let from = place - Int((30 / pace).rounded()), late = clock[place] - Double(place - from) * pace - clock[from]
            for metre in from - 80..<from { paced[metre] += late * Double(metre - from + 80) / 80 }
            for metre in from..<place { paced[metre] = clock[place] - Double(place - metre) * pace }
        }
        return paced
    }
    /// Where a ride's next level is: 4.396 of the boards' own kilometres, each of them 3.3333 of a ride's.
    private static let rideLevel = 14_653.0
    /// Where a run's levels are, on the way of 6 km and of fifteen minutes.
    private var runLevels: (endurance: Double, calves: Double) { isTimed ? (2_248, 980) : (5_000, 2_300) }
    /// Kilometres from START.
    private static let places = ["RunBehind": 3.62, "RunLockBehind": 3.62, "RunFar": 4.5, "RunPass": 4.0, "PickNobody": 2.6, "PickRun": 2.6,
                                 "MedalRun": 4.35, "MedalNumbers": 4.35, "MedalPause": 4.35, "MedalMap": 4.35, "MedalPad": 4.3, "RunTimed": 1.878,
                                 "RideBehind": 11.001, "RideLevel": 15.051]
    /// The 47 runs of the board, the newest first: day, kilometres and seconds.
    private static let written = """
        22-12:6:2028 19-12:5:1735 15-12:10.4:3661 13-12:4.2:1432 9-12:4.2:1470 6-12:10:3390 4-12:8.2:2919 1-12:3:1029 29-11:6.4:2214 25-11:4.2:1420 \
        22-11:4.2:1541 18-11:3:1104 14-11:5:1595 11-11:10:3410 7-11:10:3630 5-11:5:1670 1-11:5:1750 28-10:5:1830 26-10:10:3570 22-10:10.4:3630 \
        20-10:10:3740 15-10:5:1775 13-10:8.2:2755 9-10:3:1113 6-10:7.1:2599 2-10:6:2166 28-9:7.1:2520 25-9:5:1715 20-9:5:1685 16-9:6:2190 \
        12-9:6:2160 9-9:10:3420 7-9:8.2:2936 4-9:6:2046 31-8:6.4:2138 26-8:4.2:1541 22-8:6:2118 17-8:6:2220 13-8:10:3670 11-8:4.2:1466 \
        7-8:12:4104 5-8:12:4284 31-7:10:3660 28-7:12:4344 23-7:6:1998 19-7:6:2052 15-7:4.2:1525
        """

    let runs: RunsToRace
    /// On a bicycle, and not on foot.
    private let isRide: Bool
    /// On a gym's machine, which says how far.
    private let isOnMachine: Bool
    private var clock: [Double] { isRide ? Self.rideClock : isTimed ? Self.timedClock : Self.runClock }
    /// For a time, and not for a distance.
    private var isTimed: Bool { runs.target.seconds != nil }
    /// Nil before START.
    private var body: RunBody?
    private var stood = 0.0
    /// The boards of the map have another level than the road's.
    private var calves = 49
    /// At the end of each of the first three zones, in seconds from START.
    private let zoneEnds: [Double]
    private let beats: Double
    private var last = Date.distantPast
    private var started = Date.distantPast

    init(_ board: TrainFixture.Board, at instant: Date, moment: Double?) {
        let moment = moment ?? 0
        let isRide = board.isRide
        // Held, a run with medals has their switches too, which `MedalPause` shows. The other three on an iPhone were drawn with none.
        let isChosen = board.isOfMedals || [.runPause, .runGhost, .runNear].contains(board)
        let hasRidden = TrainFixture.photograph != .ridePickNoRides
        let written = isRide ? (hasRidden ? Self.pastRides(instant) : []) : isChosen ? Self.ranked(Self.runs(of: board, instant), .running)
            : Self.pastRuns(instant, isIndoor: board.isOnTreadmill)
        self.isRide = isRide
        isOnMachine = isRide || board.isOnTreadmill
        // 3:46, 6:24, 12:03 and 1:15 of the board, in its order, or 4:26, 7:34, 13:50 and 1:56 of a ride's. An iPhone's with
        // medals has 1:24, 2:10, 18:25 and 2:19, and a run for a time 1:41, 2:52, 5:23 and 0:34.
        zoneEnds = if isRide { [266, 720, 1_550] } else if board.isTimedRun { [101, 273, 596] } else if board.isOfMedals && board != .medalPad { [84, 214, 1_319] }
            else { [226, 610, 1_333] }
        beats = isRide ? 161 : board == .medalPad ? 160 : 159
        runs = RunsToRace(activity: isRide ? .cycling : .running,
                          target: board.isTimedRun ? .seconds(900) : .metres(isRide ? 20_000 : board == .medalNear ? 15_000 : 6_000), written: written, now: instant)
        runs.isIndoor = isRide && board != .ridePick || board.isOnTreadmill
        runs.set(medals: board.isOfMedals ? Set(Medal.allCases) : [])
        switch board {
        case .pickNobody, .runLockPlain: runs.choose(.nobody)
        case .pickDone, .pickRun: runs.pick(written[4])
        case .pickPace: runs.pace = 330; runs.choose(.setPace)
        case .exerciseRun: runs.pace = 330; runs.choose(.lastTime)
        case let board where board.isOfMedals: runs.pace = 335; runs.choose(.setPace)
        // What is offered first stays chosen.
        case .ridePick where !hasRidden: break
        default: runs.choose(.lastTime)
        }
        guard !board.setsUpRun else { return }

        if board.isOnMap || board == .medalPad { calves = 47 }
        // A hair past it, or the metre is not quite run.
        let place = Self.at ?? Self.places[board.rawValue] ?? (isRide ? 13.93 : 4.18)
        let opened = clock[min(Int((place * 1_000).rounded()), clock.count - 1)] + 0.001
        var ghost = runs.ghost
        // The other boards were drawn before there were any.
        if !board.isOfMedals { ghost?.medal = nil }
        // These boards have a pause most of a minute old and the ghost still as far behind as at its start. A ghost runs on, so theirs set off that much later.
        if [.runPause, .padRunPause, .ridePause, .padRidePause].contains(board) { ghost = ghost?.settingOff(after: moment) }
        begin(at: (Self.plays ? .now : instant).addingTimeInterval(-opened - moment), against: ghost, medals: runs.medalGhosts)
        for second in stride(from: 1.0, to: opened, by: 1) { reach(started.addingTimeInterval(second)) }
        let here = started.addingTimeInterval(opened)
        reach(here)
        if [.runPause, .runGhost, .runLockPause, .medalPause, .ridePause, .rideGhost, .padRunPause, .padRidePause].contains(board) { hold(at: here) }
        if board == .runGhost {
            body?.stepRace(isFaster: true, at: here.addingTimeInterval(1))
            body?.stepRace(isFaster: true, at: here.addingTimeInterval(1.1))
        }
        if board == .rideGhost { body?.stepRace(isFaster: true, at: here.addingTimeInterval(1)) }
        // The two that are held on the map.
        if [.runNear, .padRunGhost].contains(board) { hold(at: here) }
        if board == .runNear { body?.race(.justAhead(kit: .running), at: here.addingTimeInterval(1)) }
        if board == .padRunGhost {
            body?.stepRace(isFaster: true, at: here.addingTimeInterval(1))
            body?.stepRace(isFaster: true, at: here.addingTimeInterval(1.1))
        }
        for second in stride(from: 1.0, through: moment, by: 1) { reach(here.addingTimeInterval(second)) }
        if Self.plays { Task { await play() } }
    }

    static func pastRuns(_ instant: Date, isIndoor: Bool = false) -> [RunHistoryItem] {
        var days = written.split(separator: " ")
        // The boards of a later day have a run on the Thursday, and 47 as well.
        let isLater = [TrainFixture.Board.exerciseRun, .runTimed, .padExercises].contains(TrainFixture.board)
        if isLater { days = ["24-12:5.2:1758"] + days.dropLast() }
        return days.map { $0.split(separator: ":") }.map { part in
            let day = part[0].split(separator: "-").compactMap { Int($0) }
            let date = Calendar.current.date(from: DateComponents(year: 2026, month: day[1], day: day[0], hour: 8)) ?? instant
            // Fifteen minutes stand for the distance whose best is nearest, which on these boards is 5 km. So a shorter run is three times as long.
            let kilometres = Double(part[1]) ?? 0, times: Double = isLater && kilometres < 5 ? 3 : 1, seconds = (Double(part[2]) ?? 0) * times
            return RunHistoryItem(id: String(part[0]), recordID: nil, title: "Run", startedAt: date, activeSeconds: seconds, raceSeconds: seconds,
                                  distanceMetres: kilometres * times * 1_000, hasTrack: false, source: "health", isIndoor: isIndoor)
        }
    }

    /// Outdoors and in alike, with the last at 30.0 km/h. Three are of 20 km, so that gold and silver are won (board `RidePick`).
    private static func pastRides(_ instant: Date) -> [RunHistoryItem] {
        let days: [Double] = [4, 9, 15, 23, 32], kilometres: [Double] = [20, 25.4, 20, 40, 20], seconds: [Double] = [2_400, 3_092, 2_495, 5_080, 2_500]
        return zip(days, zip(kilometres, seconds)).flatMap { day, ride -> [RunHistoryItem] in
            [true, false].map { isIndoor in
                RunHistoryItem(id: "ride-\(Int(day))-\(isIndoor)", recordID: nil, title: "Ride", startedAt: instant.addingTimeInterval(-86_400 * day),
                               activeSeconds: ride.1, raceSeconds: ride.1, distanceMetres: ride.0 * 1_000, hasTrack: false, source: "ironroad", isIndoor: isIndoor)
            }
        }
    }

    /// Fewer of them for the boards on which medals are missing.
    private static func runs(of board: TrainFixture.Board, _ instant: Date) -> [RunHistoryItem] {
        let all = pastRuns(instant)
        func keeping(_ days: [String]) -> [RunHistoryItem] { all.filter { $0.distanceMetres != 6_000 || days.contains($0.id) } }
        switch board {
        case .medalTwo: return keeping(["22-12", "2-10", "16-9"])
        case .medalOne: return keeping(["22-12", "2-10"])
        case .medalNone, .runPause, .runGhost, .runNear: return all.filter { ["22-12", "19-12", "6-12"].contains($0.id) }
        case .medalNew: return []
        default: return all
        }
    }

    /// The same runs with the medals the server would give them.
    static func ranked(_ runs: [RunHistoryItem], _ kind: MedalKind) -> [RunHistoryItem] {
        let medals = Medals(runs.map {
            MedalEffort(id: $0.id, workoutID: $0.id, startedAt: $0.startedAt, raceSeconds: $0.raceSeconds, metres: $0.distanceMetres)
        }, kind: kind).all
        return runs.map { run in
            RunHistoryItem(id: run.id, recordID: nil, title: run.title, startedAt: run.startedAt, activeSeconds: run.activeSeconds, raceSeconds: run.raceSeconds,
                           distanceMetres: run.distanceMetres, hasTrack: false, source: run.source, workoutID: run.id,
                           medal: medals.first { $0.effort.id == run.id }?.medal, distance: kind.distance(of: run.distanceMetres), isIndoor: run.isIndoor)
        }
    }

    private func begin(at start: Date, against ghost: Ghost?, medals: [MedalGhost]) {
        (started, last, stood) = (start, start, 0)
        let season = RookSample.outfit(ProcessInfo.processInfo.arguments)
        let runID = season == nil ? UUID() : Self.rivalID
        var made = RunBody(runID: runID, activity: runs.activity, isIndoor: isOnMachine, plannedMetres: runs.target.metres, plannedSeconds: runs.target.seconds,
                           startedAt: start, distanceSource: isOnMachine ? .machine : .gps, figures: RunBoards.figures(runs.activity))
        let levels: [Skill: Int] = isRide ? [.endurance: 61, .quads: 55, .glutes: 51] : [.endurance: 61, .calves: 49]
        made.race = RaceState(activity: runs.activity, plannedMetres: runs.target.metres, ghost: ghost, medals: medals,
                              levels: isRide ? levels : levels.merging([.calves: calves]) { $1 })
        if let season { Self.meetRival(season, in: &made) }
        if isRide { made.turns = TurnCount() }
        body = made
    }

    private func distance(at seconds: Double) -> Double {
        let clock = clock
        // The first metre that is later than it.
        var next = 0, end = clock.count
        while next < end {
            let middle = (next + end) / 2
            if clock[middle] > seconds { end = middle } else { next = middle + 1 }
        }
        guard next > 0, next < clock.count else { return next == 0 ? 0 : Double(clock.count - 1) }
        return Double(next - 1) + (seconds - clock[next - 1]) / (clock[next] - clock[next - 1])
    }

    private func reach(_ now: Date) {
        guard var body, !body.clock.isPaused, now >= last else { return }
        body.reach(distance(at: now.timeIntervalSince(started) - stood), at: now)
        let zones = zoneEnds.firstIndex { now.timeIntervalSince(started) <= $0 } ?? 3
        body.zones.add(now.timeIntervalSince(last), zone: zones + 1)
        let metres = body.metres ?? 0
        if isRide {
            body.turns?.take(93, at: now)
            body.reachRace(at: now, ahead: [LevelAhead(skill: .endurance, level: 62, atMetres: Self.rideLevel)], reached: [(.endurance, metres >= Self.rideLevel ? 62 : 61)])
        } else {
            let at = runLevels
            body.reachRace(at: now, ahead: [LevelAhead(skill: .endurance, level: 62, atMetres: at.endurance), LevelAhead(skill: .calves, level: calves + 1, atMetres: at.calves)],
                           reached: [(.endurance, metres >= at.endurance ? 62 : 61), (.calves, metres >= at.calves ? calves + 1 : calves)])
        }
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
    func runsToRace(_ activity: ActivityType) -> RunsToRace? { activity == runs.activity ? runs : nil }
    func answer(_ answer: ActivityAnswer) {}

    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], planID: String?) async {
        begin(at: .now, against: ghost, medals: medals)
        Task { await play() }
    }

    func reading(at now: Date) -> RunReading? {
        guard let body else { return nil }
        let metres = body.metres ?? 0, level = isRide ? Self.rideLevel : runLevels.endurance
        // 25,377 XP at 4.18 km, and 11,353 at 1.87.
        let worth: Double = isRide ? 1.0823 : isTimed ? 6.0453 : 6.071
        let share = metres / RunBoards.metres(runs.activity), awards = RunBoards.awards(runs.activity).map { ($0.skill, $0.xp * share) }
        return RunReading(body: body, now: now, signal: .good, heart: HeartRateReading(beats: beats, at: now), heartZone: 4,
                          worth: RunWorth(total: metres * worth, bySkill: Dictionary(uniqueKeysWithValues: awards), next: metres < level ? .init(level: 62, metres: level - metres) : nil))
    }

    private func hold(at now: Date) {
        body?.turns?.pause(at: now)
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

extension Ghost {
    /// The same run at the same pace, but it stood at START for so long.
    func settingOff(after wait: Double) -> Ghost {
        let step = Double(ActivityTrackSubmission.stepSeconds)
        let track = stride(from: step, to: raceSeconds, by: step).map { max(0, $0 - wait) * distanceMetres / raceSeconds }
        return Ghost(kind: kind, name: name, track: track, raceSeconds: raceSeconds, distanceMetres: distanceMetres,
                     headStartMetres: headStartMetres, runID: runID)
    }
}
#endif
