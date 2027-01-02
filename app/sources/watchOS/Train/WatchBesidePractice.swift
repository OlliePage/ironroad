#if DEBUG
import Foundation
import IronroadCore

/// The boards of a Watch that helps, through its real session with scripted
/// messages written here (`--ironroad-train-state <board>`).
@MainActor
enum WatchBesideBoards {
    enum Page: String, CaseIterable {
        case set = "WatchBesideSet", rest = "WatchBesideRest", ready = "WatchBesideReady", record = "WatchBesideRecord"
        case run = "WatchBesideRun", paused = "WatchBesidePaused", gone = "WatchBesideGone", noHeart = "WatchBesideNoHeart"
        case down = "WatchBesideDown", long = "WatchBesideLong"
        case row = "WatchRow", rowPlain = "WatchRowPlain", ride = "WatchRide", ridePlain = "WatchRidePlain"
        case riverPassed = "WatchRiverPassed", riverFell = "WatchRiverFell", riverLevel = "WatchRiverLevel", riverFinding = "WatchRiverFinding"
        case riverPaused = "WatchRiverPaused", riverDown = "WatchRiverDown", riverMinute = "WatchRiverMinute", riverPad = "WatchRiverPad"
        case rival = "WatchRiverRival", rivalJoined = "WatchRiverRivalJoined", rivalPassed = "WatchRiverRivalPassed", rivalFinish = "WatchRiverRivalFinish"
        case rivalStart = "WatchRiverRivalStart", rivalControls = "WatchRiverRivalControls", rivalNumbers = "WatchRiverRivalNumbers"

        case rivalZones = "WatchRiverRivalZones"
        var isRiver: Bool { rawValue.hasPrefix("WatchRiver") }
        var isDown: Bool { [.down, .riverDown, .riverMinute].contains(self) }
        var isRace: Bool { [.row, .rowPlain, .ride, .ridePlain].contains(self) || isRiver }
        var isRow: Bool { self == .row || self == .rowPlain || isRiver }
        var isRun: Bool { self == .run || self == .paused || isRace }
        /// 15:53 of the row, and 27:45 of the ride.
        var gone: Double {
            switch self {
            case .rivalStart: 0
            case .rivalJoined: 673
            case .rival, .rivalNumbers, .rivalZones, .rivalControls: 929
            case .rivalPassed: 1_303
            case .rivalFinish: 1_324
            default: isRow ? 953 : isRace ? 1_665 : 1_408
            }
        }
        /// The heart from each second on, by which the zones on the board fill up.
        var hearts: [(from: Double, beats: Int)] {
            isRow ? [(0, 106), (154, 134), (414, 147), (918, 158)] : [(0, 106), (266, 134), (720, 147), (1_550, 161)]
        }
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
            case .rivalStart: nil
            case .rivalJoined: 151
            case .row, .rowPlain, .rival, .rivalNumbers, .rivalZones, .rivalControls, .rivalPassed, .rivalFinish: 158
            case .riverFinding: 123
            case .riverPaused: 128
            case .riverPassed, .riverFell, .riverLevel, .riverDown, .riverMinute, .riverPad: 158
            case .ride, .ridePlain: 161
            case .record, .noHeart, .down: nil
            }
        }
    }

    static func state(_ page: Page) -> BesideState {
        let now = page.instant, id = "5c0e7a52-0000-4000-8000-00000000b001"
        guard !page.isRace else {
            typealias Race = BesideState.Race
            if page == .rivalStart {
                return BesideState(workoutID: id, revision: 2, kind: .row, startedAt: now, pausedAt: now, metres: 0,
                                   row: BesideRow(phase: .setup, plannedMetres: 5_000, previousSeconds: 1_360, rowerConnected: true, recorder: .pad))
            }
            if [.rival, .rivalNumbers, .rivalZones, .rivalControls, .rivalJoined, .rivalPassed, .rivalFinish].contains(page) {
                let metres: Double = page == .rivalFinish ? 5_000 : page == .rivalJoined ? 2_501 : page == .rivalPassed ? 4_906 : 3_458
                let gap: Double = page == .rivalFinish ? 15 : page == .rivalPassed ? 2 : -3
                let rival = RowRivalInstant(metres: metres - gap, gap: gap, metresPerSecond: 3.86, joinedFor: page == .rivalJoined ? 1.5 : 255,
                                            passedFor: page == .rivalPassed ? 1 : nil)
                let race = Race(plannedMetres: 5_000, metresPerSecond: 500.0 / (page == .rivalJoined ? 133.0 : 128.0), usualSpeed: 500 / 136,
                                cadence: page == .rivalJoined ? 26 : 27, ghostName: RaceWords.lastTime,
                                ghostMetres: metres - (page == .rivalJoined ? 12 : 43), ghostMetresPerSecond: 500 / 136, rival: rival)
                return BesideState(workoutID: id, revision: 2, kind: .row, startedAt: now - page.gone, metres: metres, race: race,
                                   row: BesideRow(phase: .live, plannedMetres: 5_000, rowerConnected: true),
                                   rivalBody: RookSample.outfit(ProcessInfo.processInfo.arguments)?.rivalBody)
            }
            // Back 57 half a kilometre on, and Endurance 62 seven tenths of one.
            let race = page.isRow
                ? Race(plannedMetres: 5_000, metresPerSecond: 500 / 122, usualSpeed: 500 / 125, ghostName: RaceWords.lastTime, ghostMetres: 3_473,
                       ghostMetresPerSecond: 4, levels: [.init(skill: .back, level: 57, atMetres: 3_983, isReached: false)], at: 3_483)
                : Race(plannedMetres: 20_000, metresPerSecond: 35.4 / 3.6, usualSpeed: 9, cadence: 67, ghostName: RaceWords.lastTime, ghostMetres: 13_846,
                       ghostMetresPerSecond: 9, levels: [.init(skill: .endurance, level: 62, atMetres: 14_600, isReached: false)], at: 13_900)
            return BesideState(workoutID: id, revision: 2, kind: page.isRow ? .row : .ride, startedAt: now - page.gone, metres: page.isRow ? 3_483 : 13_900, race: race)
        }
        guard !page.isRun else {
            return BesideState(workoutID: id, revision: 1, kind: .run, isIndoor: false, startedAt: now - 1_408, pausedAt: page == .paused ? now : nil, metres: 4_180)
        }
        // A rest of 2:30: 1:36 before its end, and half a second after it.
        let ends: Date? = page == .rest ? now + 96 : page == .ready ? now - 0.5 : nil
        let isBench = page == .rest || page == .ready
        return BesideState(workoutID: id, revision: 1, kind: .lift, startedAt: now - 1_570, rest: ends.map { .init(startedAt: $0 - 150, endsAt: $0) },
                           next: page == .long ? "Chest Supported Incline Row (Dumbbell)" : isBench ? "Bench Press" : "Overhead Press",
                           rivalBody: isBench ? RookSample.outfit(ProcessInfo.processInfo.arguments)?.rivalBody : nil)
    }

    /// What the iPhone says next, on the boards where something has just happened.
    private static func after(_ page: Page) -> BesideState? {
        let now = page.instant, first = state(page), isPaused = page == .riverPaused
        if page == .rivalFinish {
            return BesideState(workoutID: first.workoutID, revision: 3, kind: .row, startedAt: first.startedAt, pausedAt: now, metres: 5_000,
                               rivalResult: RowRivalResult(yourSeconds: page.gone, rivalSeconds: page.gone + 4),
                               row: BesideRow(phase: .finish, plannedMetres: 5_000, rowerConnected: true, xpWaiting: 24_208),
                               rivalBody: first.rivalBody)
        }
        guard [.riverPassed, .riverFell, .riverLevel, .riverPaused, .riverPad].contains(page) else { return nil }
        let ghost: Double = page == .riverPassed ? 3_482 : page == .riverFell ? 3_487 : 3_473
        let race = BesideState.Race(plannedMetres: 5_000, metresPerSecond: 500 / 122, usualSpeed: 4, ghostName: RaceWords.lastTime, ghostMetres: ghost, ghostMetresPerSecond: 4,
                                    levels: [.init(skill: .back, level: 57, atMetres: page == .riverLevel ? 3_480 : 3_983, isReached: page == .riverLevel)], at: 3_483)
        return BesideState(workoutID: first.workoutID, revision: 3, kind: .row, startedAt: first.startedAt, pausedAt: isPaused ? now : nil, metres: 3_483,
                           overtakes: page == .riverPassed ? 1 : 0, overtaken: page == .riverFell ? 1 : 0, race: isPaused || page == .riverPad ? nil : race)
    }

    /// Exercises the Watch's iPad message path in the simulator, without a radio.
    @MainActor
    private final class PracticePad: BesideWire {
        var heard: (@MainActor (Data) -> Void)?
        func listen(_ heard: @escaping @MainActor (Data) -> Void) { self.heard = heard }
        func tell(_ data: Data) async throws {}
    }

    static func make(_ page: Page, _ practice: WatchTrainPractice) -> WatchTrain {
        // By which 159 is in the fourth zone.
        practice.heartReference = WatchRunBoards.heart
        practice.now = page.instant - WatchBesideSession.heartIsLateAfter
        let train = practice.make(), session = ScriptedWatchSession()
        let pad = state(page).row == nil ? nil : PracticePad()
        train.lend(session, .init(now: { practice.now }, sleep: { _ in try await Task.sleep(for: .seconds(86_400)) }, pad: pad))
        Task {
            @MainActor func send(_ message: BesideState) {
                if let pad, let data = message.data { pad.heard?(data) } else { session.hear(message) }
            }
            func settle() async { for _ in 0..<40 { await Task.yield() } }
            if page.isRace { practice.now = page.instant - page.gone }
            let kind: WorkoutRecordingKind? = page.isRace ? state(page).recording : page.isRun ? WorkoutRecordingKind(activity: .running, isIndoor: false) : nil
            _ = await train.beside?.asked(kind, byPad: pad != nil)
            if page.isRace {
                // From START, so that the heart has been heard all the way.
                let start = practice.now
                if page != .riverFinding { send(BesideState(workoutID: state(page).workoutID, revision: 1, kind: state(page).kind, startedAt: start)) }
                for heart in page.hearts where heart.from < page.gone {
                    practice.now = start + heart.from
                    session.latest = WatchPulse(beatsPerMinute: heart.beats, at: practice.now)
                    // It must be heard before the clock goes on, or its time is in the zone before.
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
            practice.now = page.instant
            if page != .riverFinding { send(state(page)) }
            if let next = after(page) { send(next) }
            if page == .riverLevel { practice.now += 0.8 }
            if let beats = page.beats { session.latest = WatchPulse(beatsPerMinute: beats, at: practice.now) }
            if page == .gone { session.loseLink() }
            await settle()
            train.pose(shown: nil)
            if [.rivalControls, .rivalNumbers, .rivalZones].contains(page) {
                let face = train.besideFace
                face.follow(train.beside?.state, pulse: page.beats, now: practice.now)
                face.swipeRow(CGSize(width: page == .rivalControls ? 60 : page == .rivalNumbers ? -60 : 0,
                                     height: page == .rivalZones ? -60 : 0))
            }
            train.besideFace.showsNumbers = page == .rowPlain || page == .ridePlain
            train.besideFace.pose(pulseAtSet: 114, recordAt: page == .record ? practice.now : nil)
        }
        return train
    }
}
#endif
