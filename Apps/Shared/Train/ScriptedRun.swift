#if DEBUG
import Foundation
import IronroadCore

/// A run that was written down, for tests and for looking at the screens. A
/// test moves it on with `play(through:)`; `play(speed:)` runs it by itself.
@MainActor
final class ScriptedRun {
    /// `second` counts from START and does not stop for a pause.
    struct Distance {
        let second: Double
        let metres: Double
        var signal = DistanceReading.Signal.good
    }

    struct Heart {
        let second: Double
        let beats: Double
    }

    let recorder = ScriptedRecorder()
    let distance: ScriptedDistance
    let heart: ScriptedHeartRate
    private var playing: Task<Void, Never>?

    init(distance: [Distance] = [], heart: [Heart] = []) {
        self.distance = ScriptedDistance(distance)
        self.heart = ScriptedHeartRate(heart)
    }

    /// Says everything written up to this second and not said yet.
    func play(through second: Double, startedAt: Date) {
        distance.play(through: second, startedAt: startedAt)
        heart.play(through: second, startedAt: startedAt)
    }

    /// Plays from START in real time, or `speed` times as fast.
    func play(speed: Double = 1, startedAt: Date, now: @escaping () -> Date = Date.init) {
        playing?.cancel()
        playing = Task { [weak self] in
            while !Task.isCancelled {
                self?.play(through: now().timeIntervalSince(startedAt) * speed, startedAt: startedAt)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func stop() { playing?.cancel() }
}

@MainActor
final class ScriptedDistance: RaceDistanceSource {
    let kind = ActivityDistanceSource.gps
    private(set) var startedFrom: Double?
    private(set) var isPaused = false
    private(set) var isStopped = false
    private var lines: ArraySlice<ScriptedRun.Distance>
    private let (stream, voice) = AsyncStream.makeStream(of: DistanceReading.self)

    init(_ lines: [ScriptedRun.Distance]) { self.lines = lines[...] }

    func readings() -> AsyncStream<DistanceReading> { stream }
    func start(from metres: Double, at: Date) async { startedFrom = metres }
    func pause(at: Date) { isPaused = true }
    func resume(at: Date) { isPaused = false }

    func stop() {
        isStopped = true
        voice.finish()
    }

    /// Lines that fall in a pause are passed over.
    func play(through second: Double, startedAt: Date) {
        while let line = lines.first, line.second <= second {
            lines.removeFirst()
            guard !isPaused, !isStopped else { continue }
            voice.yield(.init(metres: line.metres, at: startedAt.addingTimeInterval(line.second), signal: line.signal))
        }
    }
}

@MainActor
final class ScriptedHeartRate: HeartRateSource {
    private var lines: ArraySlice<ScriptedRun.Heart>
    private let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)

    init(_ lines: [ScriptedRun.Heart]) { self.lines = lines[...] }

    func readings() -> AsyncStream<HeartRateReading> { stream }

    func play(through second: Double, startedAt: Date) {
        while let line = lines.first, line.second <= second {
            lines.removeFirst()
            voice.yield(.init(beats: line.beats, at: startedAt.addingTimeInterval(line.second)))
        }
    }
}

/// Health, as a test needs it to answer.
@MainActor
final class ScriptedRecorder: WorkoutRecorder {
    private(set) var state = WorkoutRecorderState.idle
    /// Everything that was asked of it, in order.
    private(set) var asked: [String] = []
    private(set) var finished: RecordedFigures?
    /// Nil saves it under an ID made from the workout's own.
    var answer: WorkoutRecorderSave?
    var loss: WorkoutRecorderState.Loss?
    var canRecover = false
    /// Does not answer Finish while this is so.
    var hangs = false
    /// Nor START, nor whether it still has a session.
    var hangsAtStart = false
    private var startedAt = Date.distantPast
    private(set) var workoutID = ""

    func start(kind: WorkoutRecordingKind, workoutID: String, at: Date) async {
        asked.append("start")
        self.workoutID = workoutID
        startedAt = at
        state = loss.map(WorkoutRecorderState.lost) ?? .running
        while hangsAtStart { try? await Task.sleep(for: .milliseconds(5)) }
    }

    func pause(at: Date) {
        asked.append("pause")
        if state == .running { state = .paused }
    }

    func resume(at: Date) {
        asked.append("resume")
        if state == .paused { state = .running }
    }

    func finish(_ figures: RecordedFigures, at: Date) async -> WorkoutRecorderSave {
        asked.append("finish")
        finished = figures
        state = .idle
        while hangs { try? await Task.sleep(for: .milliseconds(20)) }
        return answer ?? .saved(.init(id: Self.healthID, start: figures.clock.startedAt, end: at))
    }

    func discard(workoutID: String) async {
        asked.append("discard")
        if ["", workoutID].contains(self.workoutID) { state = .idle }
    }

    func recover() async -> Bool {
        asked.append("recover")
        while hangsAtStart { try? await Task.sleep(for: .milliseconds(5)) }
        if canRecover { state = .running }
        return canRecover
    }

    static let healthID = "5c0e7a52-0000-4000-8000-00000000a001"
}
#endif
