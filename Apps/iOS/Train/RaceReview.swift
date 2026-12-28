#if DEBUG
import IronroadCore
import SwiftUI

/// A race that was written down, on the real road, until a run is there to be
/// raced: `--ironroad-demo-race <start|front|behind|far|pass|level|pause|nobody|picker|history>`.
/// It plays from there and can be paused, and `--ironroad-train-moment
/// <milliseconds>` holds it that long after.
struct RaceReview: View {
    static let argument = "--ironroad-demo-race"

    private static func value(after name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    private static let state = value(after: argument) ?? "start"
    private static let moment = value(after: "--ironroad-train-moment").flatMap(Double.init).map { $0 / 1_000 }

    @State private var run = WrittenRace(isAlone: state == "nobody", from: places[state] ?? 0)
    @State private var chosen = GhostOffer.Row.lastTime
    @State private var pace = 330.0
    @State private var picked: String?
    @State private var showsHistory = state == "history"
    @State private var showsRoad = true

    /// Kilometres from START.
    private static let places: [String: Double] = ["start": 0, "front": 4.18, "behind": 3.62, "far": 4.5, "pass": 3.985, "level": 4.98, "pause": 4.18,
                                                   "nobody": 2.6]

    var body: some View {
        ZStack(alignment: .top) {
            IronroadStyle.background.ignoresSafeArea()
            if ["picker", "history"].contains(Self.state) { picker } else { race }
        }
        .environment(\.workoutMoment, Self.moment)
        .preferredColorScheme(.dark)
    }

    private var race: some View {
        VStack(spacing: 0) {
            TrainRunRoad(race: run.race, raceSeconds: { Self.moment.map { $0 + run.openedAt } ?? run.seconds(at: $0) },
                         pausedSeconds: run.race.isPaused ? { run.seconds(at: $0) - run.pausedAt } : nil)
                .frame(height: 318)
                .overlay(alignment: .topTrailing) { TrainRunViewSwitch(showsRoad: $showsRoad).padding(.top, 62).padding(.trailing, 14) }
            IronroadStyle.phoneBronze.frame(height: 4)
            VStack(spacing: 16) {
                TrainRunStrip(strip: run.strip, xp: run.metres * 6.071, toGo: run.race.stones.ahead.first.map { RaceWords.toGo($0.level, metres: $0.atMetres - run.metres) })
                Text(verbatim: DiaryFormat.number(run.metres / 1_000, decimals: 2)).font(IronroadStyle.gameFont(size: 92)).foregroundStyle(IronroadStyle.figure)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if run.race.isPaused {
                    TrainGhostControls(ghost: run.race.race.ghost, offers: offers, step: run.step, choose: { offer in
                        GhostChoices.ghost(for: offer, track: offer.row == .lastTime ? WrittenRace.track : nil, activity: .running).map(run.choose)
                    }, stayAhead: { run.choose(.justAhead(kit: .running)) })
                    Button("RESUME", action: run.resume).buttonStyle(TrainStartButtonStyle(height: 60, text: 28)).accessibilityIdentifier("train.run.resume")
                } else {
                    TrainGapChart(points: run.points, caption: RaceWords.caption(ghost: run.race.race.ghost, average: 341, unit: .perKilometre),
                                  reaches: run.metres / 6_000)
                    Button("Pause", action: run.pause).buttonStyle(TrainQuietButtonStyle(height: 60, text: 26)).accessibilityIdentifier("train.run.pause")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22).padding(.top, 14)
        }
        .ignoresSafeArea()
        .task {
            if Self.state == "pause" { run.pause() }
            guard Self.moment == nil else {
                run.reach(run.openedAt + (Self.moment ?? 0))
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                run.reach(run.seconds(at: .now))
            }
        }
    }

    // MARK: - Before START

    private static let now = Date(timeIntervalSince1970: 1_798_354_680)
    /// A few of the board's runs: days ago, kilometres and seconds.
    private static let runs = [(5, 6, 2_028), (8, 5, 1_735), (12, 10.4, 3_661), (14, 4.2, 1_432), (18, 4.2, 1_470), (21, 10, 3_390), (23, 8.2, 2_919),
                               (26, 3, 1_029), (28, 6.4, 2_214), (43, 5, 1_595), (57, 5, 1_750), (157, 6, 1_998)].map { days, km, seconds in
        RunHistoryItem(id: "\(days)", recordID: nil, title: "Run", startedAt: now.addingTimeInterval(-86_400 * Double(days)), activeSeconds: Double(seconds),
                       raceSeconds: Double(seconds), distanceMetres: km * 1_000, hasTrack: false, source: "health")
    }

    private var offers: [GhostOffer] {
        GhostChoices.offers(from: Self.runs, plannedMetres: 6_000, activity: .running, pace: pace, picked: picked, now: Self.now, calendar: .current)
    }

    private var picker: some View {
        ZStack {
            VStack {
                TrainGhostPicker(activity: .running, offers: offers, chosen: $chosen, pace: $pace) { showsHistory = true }
                Spacer()
            }
            .padding(.horizontal, 16).padding(.top, 114)
            if showsHistory {
                TrainRunHistoryPanel(runs: Self.runs, activity: .running, plannedMetres: 6_000, chosen: picked) { run in
                    picked = run.id
                    chosen = .history
                } close: { showsHistory = false }
            }
        }
        .environment(\.workoutInstant, Self.now)
    }
}

/// The race on the boards, by the distance between you at each kilometre.
@MainActor @Observable
private final class WrittenRace {
    private static let gaps: [(km: Double, metres: Double)] = [(0, 0), (0.5, -9), (1.1, -5), (1.7, -26), (2.3, -14), (3, -36), (3.6, -26), (4, 0), (4.5, 46),
                                                              (4.85, 28), (5, 32), (5.6, 50), (6, 58)]
    /// Seconds at each metre, which only ever rise.
    private static let clock: [Double] = (0...6_400).map { metre in
        let km = Double(metre) / 1_000
        let next = gaps.firstIndex { $0.km >= km } ?? gaps.count - 1, from = gaps[max(0, next - 1)], to = gaps[next]
        let part = to.km > from.km ? min(max((km - from.km) / (to.km - from.km), 0), 1) : 1
        return (km - (from.metres + (to.metres - from.metres) * part * part * (3 - 2 * part)) / 1_000) * 338
    }
    static let track: ActivityTrackPayload? = nil

    private(set) var race: RaceState
    private(set) var metres = 0.0
    private(set) var openedAt = 0.0
    private(set) var pausedAt = 0.0
    private var stood = 0.0
    private var yours: [Double] = []
    private var last = 0.0
    private let started = Date.now

    init(isAlone: Bool, from kilometres: Double) {
        let ghost = Ghost(kind: .lastTime, name: RaceWords.lastTime, raceSeconds: 2_028, distanceMetres: 6_000, headStartMetres: 9)
        race = RaceState(activity: .running, plannedMetres: 6_000, ghost: isAlone ? nil : ghost, levels: [.endurance: 61, .calves: 49])
        openedAt = Self.clock[Int(kilometres * 1_000)]
        for second in stride(from: 1.0, through: openedAt, by: 1) { reach(second) }
        reach(openedAt)
    }

    func seconds(at date: Date) -> Double { openedAt + date.timeIntervalSince(started) }

    private static func distance(at seconds: Double) -> Double {
        let next = clock.firstIndex { $0 > seconds } ?? clock.count - 1, from = max(0, next - 1)
        guard clock[next] > clock[from] else { return Double(next) }
        return Double(from) + min((seconds - clock[from]) / (clock[next] - clock[from]), 1)
    }

    func reach(_ seconds: Double) {
        if !race.isPaused {
            let now = Self.distance(at: seconds - stood), speed = seconds > last ? (now - metres) / (seconds - last) : 3
            metres = max(metres, now)
            race.read(metres: metres, raceSeconds: seconds, activeSeconds: seconds - stood, speed: speed,
                      ahead: [LevelAhead(skill: .endurance, level: 62, atMetres: 5_000), LevelAhead(skill: .calves, level: 50, atMetres: 2_300)],
                      reached: [(.endurance, metres >= 5_000 ? 62 : 61), (.calves, metres >= 2_300 ? 50 : 49)])
            last = seconds
        }
        while Double(yours.count + 1) * 10 <= seconds { yours.append(metres) }
    }

    var strip: RunStrip { race.strip(race.instant(atRaceSeconds: last)) }

    var points: [GapPoint] {
        race.race.ghost == nil ? GapChart.paces(yours: yours, raceSeconds: last, average: 341)
            : GapChart.points(yours: yours, you: metres, raceSeconds: last, race: race.race)
    }

    private var now: Double { seconds(at: .now) }

    func pause() {
        pausedAt = now
        reach(pausedAt)
        race.pause(atRaceSeconds: pausedAt)
    }

    func resume() {
        let now = now
        stood += now - pausedAt
        race.resume(atRaceSeconds: now)
        last = now
    }

    func step(isFaster: Bool) { race.step(isFaster: isFaster, present: 341, atRaceSeconds: now) }
    func choose(_ ghost: Ghost) { race.choose(ghost, atRaceSeconds: now) }
}
#endif
