import Foundation
import IronroadCore

/// Records a run or a walk with Apple's own session on this Watch (`WatchWorkoutSession`).
/// The distance in Health is Apple's, measured by the same session, so none is added.
@MainActor
final class WatchRunRecorder: WorkoutRecorder {
    private let session: any WatchWorkoutKeeping
    /// The run in hand and whether it stands still, for one that Apple kept while this app was closed.
    private let inHand: () -> (id: String, isPaused: Bool)?
    private var workoutID: String?
    private var isPaused = false

    init(session: any WatchWorkoutKeeping, inHand: @escaping () -> (id: String, isPaused: Bool)? = { nil }) {
        self.session = session
        self.inHand = inHand
    }

    var state: WorkoutRecorderState {
        switch session.state {
        case .idle: .idle
        case .running: isPaused ? .paused : .running
        case .refused: .lost(.refused)
        case .takenByAnotherApp: .lost(.anotherApp)
        case .failed: .lost(.failed)
        }
    }

    func start(kind: WorkoutRecordingKind, workoutID: String, at: Date) async {
        (self.workoutID, isPaused) = (workoutID, false)
        await session.start(workoutID: workoutID, run: kind, at: at)
    }

    func pause(at: Date) {
        guard session.state == .running, !isPaused else { return }
        isPaused = true
        session.pause()
    }

    func resume(at: Date) {
        guard isPaused else { return }
        isPaused = false
        session.resume()
    }

    func recover() async -> Bool {
        guard let run = inHand() else { return false }
        workoutID = run.id
        guard await holds(run.id) else { return false }
        // The app may have closed between the two.
        isPaused = session.isPaused
        if let run = inHand(), run.isPaused != isPaused { run.isPaused ? pause(at: .now) : resume(at: .now) }
        return true
    }

    private func holds(_ id: String) async -> Bool {
        if session.workoutID == id { return true }
        return await session.recover(workoutID: id)
    }

    func finish(_ figures: RecordedFigures, at end: Date) async -> WorkoutRecorderSave {
        let id = figures.workoutID
        var ended: WatchEndedWorkout?
        if await holds(id) {
            isPaused = false
            ended = session.letGo()
        }
        do {
            // It may have been saved just before the app closed.
            if let there = try await session.find(workoutID: id) {
                ended?.discard()
                return .saved(there)
            }
        } catch {
            // It cannot say whether it has it, and must never have it twice.
            ended?.discard()
            return .noAnswer
        }
        // With no session there is nothing that measured it, and Health goes without.
        guard let workout = ended else { return .refused }
        return switch await workout.save(end, figures.routeFile) {
        case .saved(let saved): .saved(saved)
        case .refused: .refused
        case .noAnswer: .noAnswer
        }
    }

    func discard() async {
        isPaused = false
        // Never a lift's.
        guard let workoutID, await holds(workoutID) else { return }
        await session.discard()
    }
}

/// The heart rate that the same session reads. It is shown, and never sent.
@MainActor
final class WatchHeartRateSource: HeartRateSource {
    private let session: any WatchWorkoutKeeping
    init(session: any WatchWorkoutKeeping) { self.session = session }
    func readings() -> AsyncStream<HeartRateReading> { session.pulses() }
}
