import Foundation
import IronroadCore
import Observation
import SwiftUI

/// What the Watch does for a workout on this device, as the screens and the end
/// of rest see it. `BesideHost` does the talking: this says when, and it comes
/// back at once, so nothing the player does waits for the Watch. With no Watch,
/// or one that says nothing, the workout is as it always was.
///
/// It needs no screen, because a press on the Lock Screen changes the workout
/// too. What it hears of the heart it shows, and keeps nowhere.
@MainActor @Observable
final class WatchBeside {
    /// The heart on a workout's page. Nil is no place for it at all.
    enum Chip: Equatable {
        /// `isBack`: at rest, and no faster than as the last set began.
        case beats(Int, isBack: Bool)
        /// The Watch was helping and is not heard. A tap asks it again.
        case lost
        case asking
    }

    @ObservationIgnored private let store: LiveWorkoutStore
    /// Nil where none can be recorded.
    @ObservationIgnored private let run: LiveRun?
    @ObservationIgnored private let host: BesideHost
    @ObservationIgnored private let restEnd: RestEndAnnouncer?
    private var link: any BesideLink { host.link }

    /// The workout in hand, and whether the Watch is told of it.
    @ObservationIgnored private var workoutID: UUID?
    @ObservationIgnored private var isTold = false
    /// Whether the Watch has helped with this one. Until it has, nothing says that there is a Watch.
    private var hasHelped = false
    @ObservationIgnored private var isHelping = false
    @ObservationIgnored private var wasPaused = false
    /// The set in hand, and the heart as it began.
    @ObservationIgnored private var began: (set: LiveWorkout.RowReference, beats: Int)?
    /// The heart as the last set that was logged began.
    private var beatsAtSet: Int?

    /// After `TrainPanelHost`, which has the store's word and the run's, and goes on having them.
    init(store: LiveWorkoutStore, run: LiveRun? = nil, host: BesideHost, restEnd: RestEndAnnouncer? = nil, panel: TrainPanelHost? = nil) {
        self.store = store
        self.run = run
        self.host = host
        self.restEnd = restEnd
        let link = host.link, wrote = store.onWrite, moved = run?.moved
        restEnd?.watchIsHelping = { link.state == .helping }
        panel?.watchIsHelping = { link.state == .helping }
        store.onWrite = { [weak self] in
            wrote?()
            self?.follow()
        }
        run?.moved = { [weak self] moment in
            moved?(moment)
            self?.follow()
        }
        listen()
        follow()
    }

    private var now: Date { store.now }

    // MARK: - To the Watch

    private func follow() {
        let inHand = store.workout?.id ?? run?.body?.runID
        if inHand != workoutID {
            (workoutID, isTold, hasHelped, wasPaused, began, beatsAtSet) = (inHand, false, false, false, nil, nil)
        }
        guard inHand != nil else { return host.follow() }
        noteSet()
        if !isTold {
            // One found on the disk by an app that nobody opened waits until somebody does, and one that is over needs no Watch.
            guard store.parts[.watch], store.isAway == false, store.workout?.finishedAt == nil, run?.isFinishing != true else { return }
            isTold = true
        } else if link.state == .helping {
            hasHelped = true
        }
        host.follow()
        let isPaused = run?.body?.clock.isPaused == true
        // A run's page has no place for a tap that asks again, so going on asks.
        if wasPaused, !isPaused { askAgain() }
        wasPaused = isPaused
    }

    /// A tap on the grey heart.
    func askAgain() {
        guard hasHelped, link.state != .helping, link.state != .asking,
              case .going(let state) = WorkoutInHand(store: store, run: run).standing else { return }
        Task { [link] in await link.ask(state) }
    }

    // MARK: - From it

    /// Looks now, and again whenever the link says something else.
    private func listen() {
        let link = link
        let state = withObservationTracking {
            _ = link.latest
            return link.state
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.listen() }
        }
        noteSet()
        guard isHelping != (state == .helping) else { return }
        isHelping = state == .helping
        if isHelping { hasHelped = workoutID != nil }
        restEnd?.watchChanged()
    }

    /// A set begins once the rest before it is over, and not as the one before it ends: the rest between them is what brings the heart down.
    private func noteSet() {
        guard let lift = store.workout else { return }
        if let last = began, lift.current != last.set {
            if lift.row(last.set)?.loggedAt != nil { beatsAtSet = last.beats }
            began = nil
        }
        guard began == nil, let set = lift.current, lift.rest.map({ $0.endsAt <= now }) ?? true, let heart = link.heart(at: now) else { return }
        began = (set, Int(heart.beats.rounded()))
    }

    func chip(at now: Date) -> Chip? {
        if let heart = link.heart(at: now) {
            let beats = Int(heart.beats.rounded())
            return .beats(beats, isBack: store.workout?.rest != nil && beatsAtSet.map { beats <= $0 } == true)
        }
        guard hasHelped else { return nil }
        return switch link.state {
        case .helping: nil
        case .asking: .asking
        case .lost, .none: .lost
        }
    }

    #if DEBUG
    /// For a board's photograph.
    func pose(beatsAtSet: Int?, hasHelped: Bool) { (self.beatsAtSet, self.hasHelped) = (beatsAtSet, hasHelped) }
    #endif
}

extension EnvironmentValues {
    /// Nil in the proofs and the tests of other screens, which have no Watch.
    @Entry var watchBeside: WatchBeside?
}

/// The heart in a run: the Watch's, and a strap's or the earphones' while the
/// Watch says nothing new.
@MainActor
final class WatchFirstHeart: HeartRateSource {
    private let watch: any BesideLink
    private let strap: any HeartRateSource
    private let now: () -> Date

    init(watch: any BesideLink, strap: any HeartRateSource, now: @escaping () -> Date = Date.init) {
        self.watch = watch
        self.strap = strap
        self.now = now
    }

    func readings() -> AsyncStream<HeartRateReading> {
        let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
        let fromWatch = watch.readings(), fromStrap = strap.readings(), watch = watch, now = now
        let listening = [
            // One that was long on its way must not stand over the strap's.
            Task { for await reading in fromWatch where reading.isFresh(at: now()) { voice.yield(reading) } },
            Task { for await reading in fromStrap where watch.heart(at: now()) == nil { voice.yield(reading) } },
        ]
        voice.onTermination = { _ in listening.forEach { $0.cancel() } }
        return stream
    }
}
