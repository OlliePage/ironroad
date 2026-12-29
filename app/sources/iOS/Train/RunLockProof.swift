#if DEBUG
import Foundation
import IronroadCore

/// The Lock Screen's boards of a run, without a recorder: `--ironroad-train-state
/// RunLock` begins the app's own real panel with that board's figures, which
/// stand, as they do between one update and the next.
@MainActor
final class RunLockProof: PanelledRun {
    private let shown: RunReading?
    let revision = 1, isKnown = true
    var moved: ((RunPanelPacing.Moment) -> Void)?

    static func make() -> RunLockProof? { TrainFixture.board.flatMap { $0.isRunLock ? RunLockProof($0, at: TrainFixture.instant) : nil } }

    init(_ board: TrainFixture.Board, at instant: Date) {
        guard board != .runLockClock else {
            let body = RunBody(runID: UUID(), activity: .running, isIndoor: true, plannedMetres: nil, startedAt: instant.addingTimeInterval(-1_408), distanceSource: .typed)
            shown = RunReading(body: body, now: instant, signal: nil, heart: HeartRateReading(beats: 159, at: instant), heartZone: 4)
            return
        }
        // Paused for 48 seconds.
        var reading = WrittenRace(board, at: instant, moment: board == .runLockPause ? 48 : 0).reading(at: instant)
        if board == .runLockNoHeart { reading?.heart = nil }
        shown = reading
    }

    func reading(at now: Date) -> RunReading? { shown }
}

extension TrainFixture.Board {
    /// The Lock Screen's of a run.
    var isRunLock: Bool { rawValue.hasPrefix("RunLock") }
}
#endif
