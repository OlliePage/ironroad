#if DEBUG
import IronroadCore
import SwiftUI

/// A race that was written down, on the real pages:
/// `--ironroad-demo-race <board>`, by the names the boards have. It plays on
/// from there and can be paused and raced against anybody, and with
/// `--ironroad-train-moment <milliseconds>` it stands that long after.
struct RaceReview: View {
    static let argument = "--ironroad-demo-race"

    private static func value(after name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    private static let board = value(after: argument) ?? "Run"
    private static let moment = value(after: "--ironroad-train-moment").flatMap(Double.init).map { $0 / 1_000 }

    @State private var run = WrittenRace(board: board, moment: moment)
    @State private var showsRoad = true
    @State private var isPad = false

    var body: some View {
        Group {
            if board.hasPrefix("Pick"), !["PickNobody", "PickRun"].contains(board) { before } else { race }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width > 500 } action: { isPad = $0 }
        .environment(\.workoutMoment, Self.moment)
        .environment(\.workoutInstant, Self.moment == nil ? nil : run.shownAt)
        .preferredColorScheme(.dark)
        .task { if Self.moment == nil { await run.play() } }
    }

    private var board: String { Self.board }

    @ViewBuilder
    private var race: some View {
        let actions = RunActions(pause: run.pause, resume: run.resume)
        if showsRoad {
            TrainRunRace(read: run.read, isPad: isPad, offers: run.runs.offers, ghost: run.runs.ghost(for:),
                         showsRoad: $showsRoad, actions: actions, race: .init(step: run.step, choose: run.choose))
        } else {
            TrainRunNumbers(read: run.read, isPad: isPad, actions: actions)
                .overlay(alignment: .topTrailing) { TrainRunViewSwitch(showsRoad: $showsRoad).padding(.top, 8).padding(.trailing, 14) }
        }
    }

    @ViewBuilder
    private var before: some View {
        TrainRunSetUp(aim: $run.aim, refusals: [], isPad: isPad, runs: run.runs, start: {}, close: {})
            .overlay {
                if let order = ["PickHist": RunHistoryList.Order.newest, "PickFast": .fastest, "PickNear": .nearest][board], run.showsHistory {
                    TrainRunHistoryPanel(runs: run.runs, order: order) { run.showsHistory = false }
                }
            }
    }
}

/// The race on the boards, by the distance between you at each kilometre.
@MainActor @Observable
private final class WrittenRace {
    /// The day of the boards, at 06:58.
    static let day = Date(timeIntervalSince1970: 1_798_354_680)
    private static let gaps: [(km: Double, metres: Double)] = [(0, 0), (0.5, -9), (1.1, -5), (1.7, -26), (2.3, -14), (3, -36), (3.6, -26), (4, 0), (4.5, 46),
                                                              (4.85, 28), (5, 32), (5.6, 50), (6, 58), (7, 60)]
    /// Seconds at each metre.
    private static let clock: [Double] = (0...7_000).map { metre in
        let km = Double(metre) / 1_000
        let next = max(1, gaps.firstIndex { $0.km >= km } ?? gaps.count - 1), from = gaps[next - 1], to = gaps[next]
        let part = (km - from.km) / (to.km - from.km)
        return (km - (from.metres + (to.metres - from.metres) * part * part * (3 - 2 * part)) / 1_000) * 338
    }
    /// Kilometres from START.
    private static let places = ["Start": 0, "RunBehind": 3.62, "RunFar": 4.5, "RunPass": 3.985, "RunLevel": 4.98, "PickNobody": 2.6, "PickRun": 2.6]
    /// The 47 runs of the board, the newest first: day, kilometres and seconds.
    private static let written = """
        22-12:6:2028 19-12:5:1735 15-12:10.4:3661 13-12:4.2:1432 9-12:4.2:1470 6-12:10:3390 4-12:8.2:2919 1-12:3:1029 29-11:6.4:2214 25-11:4.2:1420 \
        22-11:4.2:1541 18-11:3:1104 14-11:5:1595 11-11:10:3410 7-11:10:3630 5-11:5:1670 1-11:5:1750 28-10:5:1830 26-10:10:3570 22-10:10.4:3630 \
        20-10:10:3740 15-10:5:1775 13-10:8.2:2755 9-10:3:1113 6-10:7.1:2599 2-10:6:2166 28-9:7.1:2520 25-9:5:1715 20-9:5:1685 16-9:6:2190 \
        12-9:6:2160 9-9:10:3420 7-9:8.2:2936 4-9:6:2046 31-8:6.4:2138 26-8:4.2:1541 22-8:6:2118 17-8:6:2220 13-8:10:3670 11-8:4.2:1466 \
        7-8:12:4104 5-8:12:4284 31-7:10:3660 28-7:12:4344 23-7:6:1998 19-7:6:2052 15-7:4.2:1525
        """

    let runs: RunsToRace
    var aim = RunAim()
    var showsHistory = true
    /// Where a held picture stands.
    private(set) var shownAt = day
    private var body: RunBody
    private var stood = 0.0
    private var last: Date
    private let started: Date

    init(board: String, moment: Double?) {
        aim.kilometres = 6
        let parts = Self.written.split(separator: " ").map { $0.split(separator: ":") }
        let written = parts.map { part in
            let day = part[0].split(separator: "-").compactMap { Int($0) }
            let date = Calendar.current.date(from: DateComponents(year: 2026, month: day[1], day: day[0], hour: 8)) ?? Self.day
            return RunHistoryItem(id: String(part[0]), recordID: nil, title: "Run", startedAt: date, activeSeconds: Double(part[2]) ?? 0,
                                  raceSeconds: Double(part[2]) ?? 0, distanceMetres: (Double(part[1]) ?? 0) * 1_000, hasTrack: false, source: "health")
        }
        runs = RunsToRace(activity: .running, plannedMetres: 6_000, written: written, now: Self.day)
        switch board {
        case "PickNobody": runs.choose(.nobody)
        case "PickDone", "PickRun": runs.pick(written[4])
        case "PickPace": runs.pace = 330; runs.choose(.setPace)
        default: runs.choose(.lastTime)
        }

        let metre = Int((Self.places[board] ?? 4.18) * 1_000), opened = Self.clock[metre]
        // Played on, its clock is the real one. Held, it is the morning of the boards.
        started = moment == nil ? Date.now.addingTimeInterval(-opened) : Self.day
        last = started
        body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: 6_000, startedAt: started, distanceSource: .gps)
        body.race = RaceState(activity: .running, plannedMetres: 6_000, ghost: runs.ghost, levels: [.endurance: 61, .calves: 49])
        for second in stride(from: 1.0, to: opened, by: 1) { reach(started.addingTimeInterval(second)) }
        reach(started.addingTimeInterval(opened))
        shownAt = last.addingTimeInterval(moment ?? 0)
        if board == "RunPause" || board == "RunGhost" { hold(at: last) }
        if board == "RunGhost" {
            body.stepRace(isFaster: true, at: last.addingTimeInterval(1))
            body.stepRace(isFaster: true, at: last.addingTimeInterval(1.1))
        }
        for second in stride(from: 1.0, through: moment ?? 0, by: 1) { reach(started.addingTimeInterval(opened + second)) }
    }

    private static func distance(at seconds: Double) -> Double {
        guard let next = clock.firstIndex(where: { $0 > seconds }), next > 0 else { return Double(clock.count - 1) }
        return Double(next - 1) + (seconds - clock[next - 1]) / (clock[next] - clock[next - 1])
    }

    private func reach(_ now: Date) {
        guard !body.clock.isPaused, now >= last else { return }
        body.reach(Self.distance(at: now.timeIntervalSince(started) - stood), at: now)
        body.zones.add(now.timeIntervalSince(last), zone: 3)
        let metres = body.metres ?? 0
        body.reachRace(at: now, ahead: [LevelAhead(skill: .endurance, level: 62, atMetres: 5_000), LevelAhead(skill: .calves, level: 50, atMetres: 2_300)],
                       reached: [(.endurance, metres >= 5_000 ? 62 : 61), (.calves, metres >= 2_300 ? 50 : 49)])
        last = now
    }

    func read(_ now: Date) -> RunReading {
        let metres = body.metres ?? 0
        return RunReading(body: body, now: now, signal: .good, heart: HeartRateReading(beats: 159, at: now), heartZone: 4,
                          worth: RunWorth(total: metres * 6.071, bySkill: [:], next: metres < 5_000 ? .init(level: 62, metres: 5_000 - metres) : nil))
    }

    private func hold(at now: Date) {
        body.clock.pause(at: now)
        body.pauseRace(at: now)
    }

    func pause() {
        let now = Date.now
        reach(now)
        hold(at: now)
    }

    func resume() {
        let now = Date.now
        stood += body.clock.pausedFor(at: now) ?? 0
        body.clock.resume(at: now)
        body.resumeRace(at: now)
        last = now
    }

    func step(isFaster: Bool) { body.stepRace(isFaster: isFaster, at: .now) }
    func choose(_ ghost: Ghost) { body.race(ghost, at: .now) }

    func play() async {
        while !Task.isCancelled {
            reach(.now)
            try? await Task.sleep(for: .seconds(1))
        }
    }
}
#endif
