#if DEBUG
import Foundation
import IronroadCore

/// The boards of a Watch that helps, through its real session with the iPhone's
/// messages written here (`--ironroad-train-state <board>`).
@MainActor
enum WatchBesideBoards {
    enum Page: String, CaseIterable {
        case set = "WatchBesideSet", rest = "WatchBesideRest", ready = "WatchBesideReady", record = "WatchBesideRecord"
        case run = "WatchBesideRun", paused = "WatchBesidePaused", gone = "WatchBesideGone", noHeart = "WatchBesideNoHeart"
        case down = "WatchBesideDown", long = "WatchBesideLong"

        var isRun: Bool { self == .run || self == .paused }
        /// 07:21 for the run, and 18:06, 18:08 and 18:30 for the lift.
        var instant: Date {
            Date(timeIntervalSince1970: isRun ? 1_798_356_060 : self == .rest || self == .record ? 1_798_394_760 : self == .ready ? 1_798_394_880 : 1_798_396_200)
        }
        var beats: Int? {
            switch self {
            case .set, .gone, .long: 142
            case .rest: 121
            case .ready: 109
            case .run: 159
            case .paused: 128
            case .record, .noHeart, .down: nil
            }
        }
    }

    static func state(_ page: Page) -> BesideState {
        let now = page.instant, id = "5c0e7a52-0000-4000-8000-00000000b001"
        guard !page.isRun else {
            return BesideState(workoutID: id, revision: 1, kind: .run, isIndoor: false, startedAt: now - 1_408, pausedAt: page == .paused ? now : nil, metres: 4_180)
        }
        // A rest of 2:30: 1:36 before its end, and half a second after it.
        let ends: Date? = page == .rest ? now + 96 : page == .ready ? now - 0.5 : nil
        let isBench = page == .rest || page == .ready
        return BesideState(workoutID: id, revision: 1, kind: .lift, startedAt: now - 1_570, rest: ends.map { .init(startedAt: $0 - 150, endsAt: $0) },
                           next: page == .long ? "Chest Supported Incline Row (Dumbbell)" : isBench ? "Bench Press" : "Overhead Press")
    }

    static func make(_ page: Page, _ practice: WatchTrainPractice) -> WatchTrain {
        // By which 159 is in the fourth zone.
        practice.heartReference = WatchRunBoards.heart
        practice.now = page.instant - WatchBesideSession.heartIsLateAfter
        let train = practice.make(), session = ScriptedWatchSession()
        train.lend(session, .init(now: { practice.now }, sleep: { _ in try await Task.sleep(for: .seconds(86_400)) }))
        Task {
            _ = await train.beside?.asked(page.isRun ? WorkoutRecordingKind(activity: .running, isIndoor: false) : nil)
            practice.now = page.instant
            session.hear(state(page))
            if let beats = page.beats { session.latest = WatchPulse(beatsPerMinute: beats, at: practice.now) }
            if page == .gone { session.loseLink() }
            for _ in 0..<40 { await Task.yield() }
            train.pose(shown: nil)
            train.besideFace.pose(pulseAtSet: 114, recordAt: page == .record ? practice.now : nil)
        }
        return train
    }
}
#endif
