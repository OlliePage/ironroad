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

    let runs: RunsToRace
    private let points: [(seconds: Double, metres: Double)]
    private var body: RunBody?
    private var began = Date.distantPast
    private var stood = 0.0
    private var last = Date.distantPast
    private let isBehind: Bool
    private let strokes: Double
    /// The row was over, and five minutes later somebody rowed 640 m on it.
    private(set) var unclaimed: Double?

    init(_ board: TrainFixture.Board, at instant: Date, moment: Double) {
        isBehind = board == .rowBehind
        let isOfMedals = board.isOfMedals, seconds = isBehind ? 761.0 : isOfMedals ? 947 : 953
        points = isOfMedals ? Self.medalPoints : Self.points
        strokes = isBehind ? 26 : isOfMedals ? 27 : 28
        // The newest first, for 5,000 m. The last was at 2:17, the usual is 2:19 and the best 2:14. With medals one was at 2:16, and the last holds bronze.
        let written = [1_372.0, 1_400, isOfMedals ? 1_360 : 1_412, 1_340, 1_426].enumerated().map { index, time in
            RunHistoryItem(id: "row-\(index)", recordID: nil, title: "Row", startedAt: instant.addingTimeInterval(-86_400 * Double(3 + 4 * index)), activeSeconds: time,
                           raceSeconds: time, distanceMetres: 5_000, hasTrack: false, source: "ironroad", isIndoor: true)
        }
        runs = RunsToRace(activity: .rowing, target: .metres(5_000), written: isOfMedals ? WrittenRace.ranked(written, .rowing) : written, now: instant)
        runs.isIndoor = true
        runs.set(medals: isOfMedals ? Set(Medal.allCases) : [])
        runs.choose(.lastTime)
        let start = (WrittenRace.plays ? .now : instant).addingTimeInterval(-seconds - moment)
        (began, last) = (start, start)
        var made = RunBody(runID: UUID(), activity: .rowing, isIndoor: true, plannedMetres: 5_000, startedAt: start, distanceSource: .machine)
        var ghost = runs.ghost
        // The other boards were drawn before there were medals.
        if !board.isOfMedals { ghost?.medal = nil }
        // As in `WrittenRace`: held for 0:42, and still 10 m behind.
        if [.rowPause, .padRowPause].contains(board) { ghost = ghost?.settingOff(after: moment) }
        made.race = RaceState(activity: .rowing, plannedMetres: 5_000, ghost: ghost, medals: runs.medalGhosts, levels: [.back: 56])
        body = made
        for second in stride(from: 1.0, through: seconds, by: 1) { reach(start.addingTimeInterval(second)) }
        let here = start.addingTimeInterval(seconds)
        if [.machineWho, .padMachineWho].contains(board) { unclaimed = 640 }
        if [.rowPause, .rowGhost, .padRowPause].contains(board) || unclaimed != nil { hold(at: here) }
        if board == .rowGhost { body?.stepRace(isFaster: true, at: here.addingTimeInterval(1)) }
        if WrittenRace.plays { Task { await play() } }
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
        body.reachRace(at: now, ahead: [LevelAhead(skill: .back, level: 57, atMetres: 3_983)], reached: [(.back, metres >= 3_983 ? 57 : 56)])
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
    func runsToRace(_ activity: ActivityType) -> RunsToRace? { activity == .rowing ? runs : nil }
    func answer(_ answer: ActivityAnswer) {}
    func say(isOurs: Bool) { unclaimed = nil }
    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], planID: String?) async {}

    func reading(at now: Date) -> RunReading? {
        guard let body else { return nil }
        let metres = body.metres ?? 0
        var reading = RunReading(body: body, now: now, signal: .good, heart: HeartRateReading(beats: isBehind ? 150 : 158, at: now), heartZone: isBehind ? 3 : 4,
                                 worth: RunWorth(total: metres * 4.8415, bySkill: [:], next: metres < 3_983 ? .init(level: 57, metres: 3_983 - metres) : nil))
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
