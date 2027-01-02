#if DEBUG
import Foundation
import IronroadCore
import Observation

/// A race by heart rate that was written down, on the real pages (`TrainFixture.Photograph.heartRide` and its like). Every heart here is made up.
@MainActor @Observable
final class WrittenHearts: RunSource {
    private typealias Photograph = TrainFixture.Photograph

    private static let reference = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 55)
    private static let planned = 1_800.0
    private let photograph: TrainFixture.Photograph
    private let now: Date
    private var body: RunBody?
    private var race: HeartRace?
    private let hearts: HeartsToRace
    func heartsToRace(_ kind: WorkoutRecordingKind) -> HeartsToRace? { hearts }
    private(set) var heartEnd: RaceEnd?
    private(set) var result: PhoneClaimedResult?
    private(set) var stage: RunStage?

    /// Warming up, a hard middle and a little less at the end.
    private static func beats(_ second: Double, _ steady: Double) -> Double {
        let warm = min(second / 420, 1), wave = 5 * sin(second / 130)
        return 92 + (steady - 92) * (1 - pow(1 - warm, 2)) + wave * warm
    }

    private static func trace(_ steady: Double, _ seconds: Double = planned) -> HeartTrace {
        HeartTrace(readings: stride(from: 0, through: seconds, by: 5).map { .init(raceSeconds: $0, beats: beats($0, steady)) }, pauses: [], raceSeconds: seconds)
    }

    init(_ photograph: TrainFixture.Photograph, at now: Date) {
        self.photograph = photograph
        self.now = now
        let rides: [(days: Double, minutes: Double, steady: Double)] = photograph == .heartPickNone ? [] : [(4, 30, 151), (9, 40, 143), (15, 30, 158), (23, 25, 147)]
        hearts = HeartsToRace(.init(kept: {
            rides.map { ride in
                let trace = Self.trace(ride.steady, ride.minutes * 60)
                return .init(place: .health(UUID()), startedAt: now.addingTimeInterval(-86_400 * ride.days), seconds: ride.minutes * 60,
                             beats: trace.averageBeats ?? 0, trace: trace)
            }
        }))
        guard ![Photograph.heartPick, .heartPickNone].contains(photograph) else { return }

        let isDone = [Photograph.heartWon, .heartTie, .heartBeaten].contains(photograph)
        let yours: Double = switch photograph {
        case .heartBehind: 145
        case .heartClose, .heartTie: 153
        case .heartRide: 155
        case .heartBeaten: 146
        default: 157
        }
        let seconds = isDone ? Self.planned : 1_265, hold: Double = photograph == .heartPause ? 48 : 0
        // Ten seconds after a reading is as long as one is trusted.
        let silent: Double = photograph == .heartLost ? 24 : 0
        let start = now.addingTimeInterval(-seconds - hold - silent)
        var made = RunBody(runID: UUID(), activity: .cycling, isIndoor: true, plannedMetres: nil, plannedSeconds: Self.planned, startedAt: start,
                           distanceSource: .typed, figures: RunBoards.figures(.cycling))
        made.race = RaceState(activity: .cycling, plannedMetres: nil, ghost: nil)
        let rider = HeartRider(place: .kept(UUID()), kind: .lastTime, name: RaceWords.lastTime, startedAt: now.addingTimeInterval(-86_400 * 4))
        var race = HeartRace(against: .init(rider: rider, trace: Self.trace(151)), reference: Self.reference, constants: ScoringVersion.current.cardio,
                             activity: .cycling, plannedSeconds: Self.planned)
        for second in stride(from: 0.0, through: seconds + silent, by: 1) {
            let at = start.addingTimeInterval(second), beats = Self.beats(second, yours)
            if second <= seconds {
                if second.truncatingRemainder(dividingBy: 5) == 0 { race?.hear(HeartRateReading(beats: beats, at: at), startedAt: start) }
                if second > 0 { made.zones.add(1, zone: beats < 109 ? 1 : beats < 122 ? 2 : beats < 136 ? 3 : beats < 163 ? 4 : 5) }
            }
            // The road needs the last of it, and every second of the whole would take a while to work out.
            if second > seconds - 40 { race?.move(made.clock, at: at) }
        }
        let end = start.addingTimeInterval(seconds + silent)
        if hold > 0 {
            made.clock.pause(at: end)
            race?.move(made.clock, at: end)
            race?.move(made.clock, at: now)
        }
        if isDone {
            made.clock.pause(at: end)
            made.finishPressedAt = end
            made.typedWatts = 165
            heartEnd = race?.result(made.clock, until: end, plannedSeconds: Self.planned).flatMap { RaceEnd([$0], before: GhostScore(ghost: 2, you: 1)) }
            result = .init(outcome: RunBoards.result(made, of: 9_420, carried: 1_500, hasChest: true), pours: true)
        }
        body = made
        self.race = isDone ? nil : race
        stage = isDone ? .finish(.waiting) : hold > 0 ? .paused : .going
    }

    var aim: RunAim {
        var aim = RunAim()
        aim.kind = .init(activity: .cycling, isIndoor: true)
        (aim.choice, aim.target) = (.time, .seconds(Self.planned))
        return aim
    }

    func reading(at now: Date) -> RunReading? {
        guard let body else { return nil }
        let beats = race?.yours.readings.last.map { HeartRateReading(beats: $0.beats, at: body.clock.startedAt.addingTimeInterval($0.raceSeconds)) }
        let isSilent = photograph == .heartLost
        // Held, the heart goes on being heard.
        let heart = isSilent ? beats : beats.map { HeartRateReading(beats: $0.beats, at: now) }
        return RunReading(body: body, now: now, signal: nil, heart: heart, heartZone: isSilent ? nil : 4, heartRace: race)
    }

    var actions: RunActions { RunActions() }
    func refusals(for kind: WorkoutRecordingKind) -> [String] { [] }
    func answer(_ answer: ActivityAnswer) {}
    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], planID: String?) async {}
}

/// `--ironroad-heart-race`: the app's own recorder on a gym bike, with three rides of ten minutes behind it, yesterday's at 150, and a heart that beats at 170.
/// Only the heart, Health and the server are not real.
@MainActor
enum HeartRaceTrial {
    static let isOn = CommandLine.arguments.contains("--ironroad-heart-race")
    private static let bike = WorkoutRecordingKind(activity: .cycling, isIndoor: true)

    private final class Pulse: HeartRateSource {
        func readings() -> AsyncStream<HeartRateReading> {
            let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
            let beating = Task {
                while !Task.isCancelled {
                    voice.yield(.init(beats: 170, at: .now))
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            voice.onTermination = { _ in beating.cancel() }
            return stream
        }
    }

    static func begin() -> LiveRun {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heart-race-\(UUID().uuidString)", isDirectory: true)
        let hearts = HeartTraceFiles(folder: folder), scope = "heart-race"
        for (days, beats) in [(1.0, 150.0), (4, 158), (9, 144)] {
            let start = Date.now.addingTimeInterval(-86_400 * days)
            var earlier = RunBody(runID: UUID(), activity: .cycling, isIndoor: true, plannedMetres: nil, startedAt: start, distanceSource: .typed)
            for second in stride(from: 0.0, through: 600, by: 5) { hearts.add(.init(raceSeconds: second, beats: beats), to: earlier.runID, scope: scope) }
            earlier.clock.pause(at: start + 600)
            hearts.keep(earlier, until: start + 600, scope: scope)
        }
        var aim = RunAim()
        aim.kind = bike
        aim.target = .seconds(600)
        aim.keep(in: .standard)
        return LiveRun(.init(client: { nil }, scope: { scope }, files: LiveWorkoutFiles(directory: folder), hearts: hearts, recorder: ScriptedRecorder(),
                             heart: { Pulse() }, heartReference: { .init(maximumHeartRate: 190, restingHeartRate: 55) }))
    }
}
#endif
