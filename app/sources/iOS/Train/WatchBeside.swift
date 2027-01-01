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
        /// The Watch has gone, which is said for some seconds.
        case gone
    }

    @ObservationIgnored private let store: LiveWorkoutStore
    /// Nil where none can be recorded.
    @ObservationIgnored private let run: LiveRun?
    @ObservationIgnored private let host: BesideHost
    @ObservationIgnored private let restEnd: RestEndAnnouncer?
    var link: any BesideLink { host.link }

    /// The workout in hand, and whether the Watch is told of it.
    @ObservationIgnored private var workoutID: UUID?
    @ObservationIgnored private var isTold = false
    /// Whether the Watch has helped with this one. Until it has, nothing says that there is a Watch.
    private var hasHelped = false
    @ObservationIgnored private var isHelping = false
    @ObservationIgnored private var wasAsking = false
    /// The Watch has gone, or never came, and the page says so. Once for each time it goes.
    private(set) var isGone = false
    @ObservationIgnored private var hasSaidGone = false
    @ObservationIgnored private var saying: Task<Void, Never>?
    /// One that is back at once has not gone. After that it is said for so long, and then the page is as without a Watch.
    static let goneAfter = Duration.seconds(3), saysGoneFor = Duration.seconds(6)
    @ObservationIgnored var sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    @ObservationIgnored private var wasPaused = false
    /// The set in hand, and the heart as it began.
    @ObservationIgnored private var began: (set: LiveWorkout.RowReference, beats: Int)?
    @ObservationIgnored private var current: LiveWorkout.RowReference?
    /// The heart as the last set that was logged began.
    private var beatsAtSet: Int?

    /// After `TrainPanelHost`, which has the store's word and the run's, and goes on having them.
    init(store: LiveWorkoutStore, run: LiveRun? = nil, host: BesideHost, restEnd: RestEndAnnouncer? = nil, panel: TrainPanelHost? = nil) {
        self.store = store
        self.run = run
        self.host = host
        self.restEnd = restEnd
        let link = host.link, wrote = store.onWrite, moved = run?.moved
        // Ten seconds, as for the figure on the page (`HeartRateReading.freshSeconds`). `.helping` alone
        // is no proof: nobody knows how soon a Watch that has gone is noticed.
        let isHeard: (Date) -> Bool = { link.state == .helping && link.heart(at: $0) != nil }
        restEnd?.watchIsHeard = isHeard
        panel?.watchIsHeard = isHeard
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

    /// The app's own: an iPhone's own Watch, or the one that joins an iPad.
    static func make(settings: ConnectionSettings, store: LiveWorkoutStore, run: LiveRun?, heart: WatchFirstHeart,
                     restEnd: RestEndAnnouncer, panel: TrainPanelHost, permitsWork: Bool) -> WatchBeside? {
        #if DEBUG
        if let board = TrainFixture.board { return board.watchBeside(store) }
        #endif
        guard permitsWork else { return nil }
        let pad = RunRecording.measures ? nil : BesideHost(WorkoutInHand(store: store, run: run, tellsRace: true), link: PadBesideLinks.make(settings: settings))
        guard let host = BesideHost.make(settings: settings, store: store, run: run) ?? pad else { return nil }
        heart.join(host.link)
        return WatchBeside(store: store, run: run, host: host, restEnd: restEnd, panel: panel)
    }

    private var now: Date { store.now }

    // MARK: - To the Watch

    private func follow() {
        // Nor of a stretch, for which it has no page yet (`WorkoutInHand`).
        let inHand = store.workout?.id ?? run?.body.flatMap { $0.stretches == nil ? $0.runID : nil } ?? run?.offeredRow.flatMap { UUID(uuidString: $0.workoutID) }
        if inHand != workoutID {
            (workoutID, isTold, hasHelped, wasPaused, began, beatsAtSet) = (inHand, false, false, false, nil, nil)
            stopSaying()
            // It has been saved or thrown away, and the Watch may go.
            if inHand == nil { host.follow() }
        }
        guard inHand != nil else { return }
        noteSet()
        // A Watch that was helping when the app closed goes on with it, whoever opened the app.
        if !isTold, link.state != .helping {
            // One found on the disk by an app that nobody opened waits until somebody does, and one that is over needs no Watch.
            guard store.parts[.watch], store.isAway == false, store.workout?.finishedAt == nil, run?.isFinishing != true else { return }
        }
        isTold = true
        host.follow()
        let isPaused = run?.body?.clock.isPaused == true
        // A run's page has no place for a tap that asks again, so going on asks.
        if wasPaused, !isPaused { askAgain() }
        wasPaused = isPaused
    }

    var isReady: Bool { link.isReady }
    var canOfferRow: Bool {
        guard store.parts[.watch], store.isAway == false, store.workout == nil, run?.isFinishing != true else { return false }
        return (link as? PadBesideLinks)?.canOfferRow ?? link.isReady
    }

    /// How many pages of a workout being set up are open: one opens before the last has gone.
    @ObservationIgnored private var pagesOpen = 0

    @ObservationIgnored private var rowPagesOpen = 0

    func setUp(_ isOpen: Bool, forRow: Bool = false) {
        pagesOpen += isOpen ? 1 : -1
        if forRow { rowPagesOpen += isOpen ? 1 : -1 }
        if isOpen {
            link.prepare()
            if forRow { (link as? PadBesideLinks)?.prepareRowRelay() }
            return
        }
        // START takes the page away a moment before there is a workout.
        Task { [weak self, sleep] in
            try? await sleep(.seconds(3))
            guard let self else { return }
            if pagesOpen <= 0 { link.standDown() }
            else if forRow, rowPagesOpen <= 0 { (link as? PadBesideLinks)?.standDownRowRelay() }
        }
    }

    private func stopSaying() {
        saying?.cancel()
        (saying, isGone, hasSaidGone) = (nil, false, false)
    }

    private func sayGone() {
        guard workoutID != nil, !hasSaidGone else { return }
        hasSaidGone = true
        saying = Task { [weak self, sleep] in
            do {
                try await sleep(Self.goneAfter)
                self?.isGone = true
                try await sleep(Self.saysGoneFor)
                self?.isGone = false
            } catch {}
        }
    }

    /// As a set begins, or a pause ends. Nothing on the page asks for it.
    func askAgain() {
        guard hasHelped, link.state != .helping, link.state != .asking,
              case .going(let state) = host.standing else { return }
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
        restEnd?.watchChanged()
        let isOver = state == .lost && isHelping || state == .none && wasAsking
        wasAsking = state == .asking
        if isOver { sayGone() }
        guard isHelping != (state == .helping) else { return }
        isHelping = state == .helping
        guard isHelping else { return }
        stopSaying()
        hasHelped = workoutID != nil
        // The workout may have gone on while the Watch was opening its app.
        follow()
    }

    /// A set begins once the rest before it is over, and not as the one before it ends: the rest between them is what brings the heart down.
    private func noteSet() {
        guard let lift = store.workout else { return }
        if lift.current != current {
            // A Watch that went is asked again at each set, for it may be charged or near by now.
            if current != nil { Task { [weak self] in self?.askAgain() } }
            current = lift.current
        }
        if let last = began, lift.current != last.set {
            if lift.row(last.set)?.loggedAt != nil { beatsAtSet = last.beats }
            began = nil
        }
        guard began == nil, let set = lift.current, lift.rest.map({ $0.endsAt <= now }) ?? true, let heart = link.heart(at: now) else { return }
        began = (set, Int(heart.beats.rounded()))
    }

    func chip(at now: Date) -> Chip? {
        if isGone { return .gone }
        if let heart = link.heart(at: now) {
            let beats = Int(heart.beats.rounded())
            return .beats(beats, isBack: store.workout?.rest != nil && beatsAtSet.map { beats <= $0 } == true)
        }
        return nil
    }

    #if DEBUG
    /// For a board's photograph, and a test of one page: it has helped with the workout in hand.
    func pose(beatsAtSet: Int?, isGone: Bool = false) { (self.beatsAtSet, hasHelped, self.isGone) = (beatsAtSet, true, isGone) }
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
    var strap: (any HeartRateSource)?
    private var watch: (any BesideLink)?
    private var last: HeartRateReading?
    private let now: () -> Date
    /// The run being heard. Each run asks for a stream of its own.
    private var voice: AsyncStream<HeartRateReading>.Continuation?
    private var hearing: Task<Void, Never>?

    init(strap: (any HeartRateSource)? = nil, now: @escaping () -> Date = Date.init) {
        self.strap = strap
        self.now = now
    }

    /// The link has the run to go by, so it is made after it.
    func join(_ watch: any BesideLink) {
        self.watch = watch
        listen()
    }

    func readings() -> AsyncStream<HeartRateReading> {
        voice?.finish()
        hearing?.cancel()
        let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
        self.voice = voice
        if let fromStrap = strap?.readings() {
            hearing = Task { [weak self] in for await reading in fromStrap { self?.hear(reading) } }
        }
        return stream
    }

    private func hear(_ reading: HeartRateReading) {
        if watch?.heart(at: now()) == nil { voice?.yield(reading) }
    }

    /// By what the link shows, and not by its stream, which an iPad's workout may have taken.
    private func listen() {
        let latest = withObservationTracking { watch?.latest } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.listen() }
        }
        guard let latest, latest != last else { return }
        last = latest
        // One that was long on its way must not stand over the strap's.
        if latest.isFresh(at: now()) { voice?.yield(latest) }
    }
}
