import Foundation
import HealthKit
import IronroadCore
import Observation

/// The lift or the run in hand on this iPhone, as the Watch is told of it.
@MainActor
struct WorkoutInHand {
    /// `unknown` while the disk will not open, as before the first unlock.
    enum Standing: Equatable { case going(BesideState), none, unknown }

    let store: LiveWorkoutStore
    /// Nil where none can be recorded.
    let run: LiveRun?
    /// The river or the road of a row or a ride goes to the Watch as well.
    var tellsRace = false

    var standing: Standing {
        if let lift = store.workout { return .going(BesideState(lift, next: store.nextExercise)) }
        // The Watch has no page for a stretch yet, so it is not told of one.
        if let run, let body = run.body { return body.stretches == nil ? .going(BesideState(body, race: tellsRace ? .init(body, at: run.now, strokes: run.cadence) : nil,
                                                                    row: tellsRace ? run.wristRow : nil)) : .none }
        if tellsRace, let offer = run?.offeredRow { return .going(offer) }
        guard store.problem != .couldNotOpen, run?.problem != .couldNotOpen else { return .unknown }
        guard let run, !run.hasLooked else { return .none }
        // Read, and not taken up: iOS may have started the app unseen, and that waits for the player.
        do {
            guard case .run(let draft)? = try store.services.files.readDraft(scope: store.services.scope()), draft.body.stretches == nil else { return .none }
            return .going(BesideState(draft.body))
        } catch { return .unknown }
    }
}

private extension LiveWorkoutStore {
    var nextExercise: String? { workout.flatMap { LiveWorkoutPresentation(workout: $0, reading: reading, road: road).nextUp?.name } }
}

/// The iPhone's end. It asks the Watch once, and if there is no answer the
/// workout is as it is without one, with nothing said. Whatever a Watch shows
/// this iPhone, late or after the app was closed, is told how things stand now.
///
/// The heart is held here for as long as it may be shown, and goes nowhere else.
@MainActor @Observable
final class PhoneBesideLink: BesideLink {
    @MainActor struct Services {
        var now: () -> Date = Date.init
        var sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        var standing: () -> WorkoutInHand.Standing
        /// The mark of whoever plays here. An iPad's workout that comes through this iPhone is theirs as well.
        var player: () -> String? = { nil }
        var trial: TrialRecordFile?
    }

    static let answersWithin: TimeInterval = 10
    /// After a message that did not go.
    static let triesAgainAfter: TimeInterval = 5

    private(set) var state = BesideLinkState.none
    private(set) var latest: HeartRateReading?

    @ObservationIgnored private let watch: any WatchCalling
    @ObservationIgnored private let services: Services
    /// The workout it was asked to help with, as it stands, until that ends. It
    /// may be an iPad's, which this iPhone has nothing of on its disk.
    @ObservationIgnored private var workout: BesideState?
    @ObservationIgnored var rowCommand: ((BesideRowCommand) -> Void)?
    @ObservationIgnored var relayRowCommand: ((BesideRowCommand) -> Void)?
    @ObservationIgnored private var session: (any SharedWatchSession)?
    /// Goes up with every asking, answer and end, so that a wait for one never settles another.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var revision = 0
    /// What the Watch was last told, and from when it may be told more.
    @ObservationIgnored private var told: BesideState?
    @ObservationIgnored private var tellsFrom: Date?
    @ObservationIgnored private var arriving: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var telling: Task<Void, Never>?
    @ObservationIgnored private var voice: AsyncStream<HeartRateReading>.Continuation?

    init(watch: any WatchCalling, services: Services) {
        self.watch = watch
        self.services = services
        let sessions = watch.sessions
        arriving = Task { [weak self] in for await session in sessions { self?.take(session) } }
    }

    private var now: Date { services.now() }
    var isReady: Bool { watch.hasWatch == true }

    func readings() -> AsyncStream<HeartRateReading> {
        voice?.finish()
        let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
        self.voice = voice
        return stream
    }

    // MARK: - Asking

    func ask(_ state: BesideState) async {
        guard watch.hasWatch == true else { return }
        // This iPhone's own workout comes before another device's.
        if case .going(let own) = services.standing(), own.workoutID != state.workoutID { return }
        if workout?.workoutID == state.workoutID, self.state == .asking || self.state == .helping { return await send(state) }
        leave()
        if workout?.workoutID != state.workoutID { latest = nil }
        turn += 1
        let own = turn, sleep = services.sleep
        workout = state
        self.state = .asking
        note(.link(.asked))
        waiting?.cancel()
        waiting = Task { [weak self] in
            do { try await sleep(.seconds(Self.answersWithin)) } catch { return }
            self?.giveUp(own, .noAnswer)
        }
        do { try await watch.open(state.recording) } catch { giveUp(own, .cannotAsk) }
    }

    private func giveUp(_ own: Int, _ why: TrialEvent.Link) {
        guard own == turn, state == .asking else { return }
        waiting?.cancel()
        state = .none
        note(.link(why))
    }

    /// A Watch shows its session: it was asked, or it was helping when this app
    /// was closed, or it has come back into reach.
    private func take(_ session: any SharedWatchSession) {
        // The Watch asked for the other way because this one told it nothing.
        if !session.isOtherWay, self.session?.isOtherWay == true, state == .helping { return }
        let standing = services.standing()
        guard standing != .none || workout != nil else {
            // The workout has gone meanwhile.
            let nothing = BesideState.nothing(at: now), sleep = services.sleep
            Task { await Self.release(session, nothing, sleep) }
            return
        }
        leave()
        turn += 1
        waiting?.cancel()
        self.session = session
        listening = Task { [weak self] in for await event in session.events { self?.hear(event, from: session) } }
        // With neither it is not known yet, and the next `send` says it.
        if case .going(let own) = standing { help(own) } else if let workout { help(workout) }
    }

    private func help(_ state: BesideState) {
        if workout?.workoutID != state.workoutID { latest = nil }
        workout = state
        self.state = .helping
        note(.link(.helping))
        tell()
    }

    /// The session is not this workout's any more, or is no good.
    private func leave() {
        listening?.cancel()
        telling?.cancel()
        (session, listening, telling, told, tellsFrom) = (nil, nil, nil, nil, nil)
    }

    // MARK: - Telling the Watch

    func send(_ state: BesideState) async {
        if workout == nil, session != nil { return help(state) }
        guard workout?.workoutID == state.workoutID else { return }
        workout = state
        tell()
    }

    func end(_ state: BesideState) async {
        guard workout?.workoutID == state.workoutID else { return }
        turn += 1
        waiting?.cancel()
        let session = session
        leave()
        if self.state != .none { note(.link(.ended)) }
        // Whoever listens goes on listening: it may be the next workout already.
        (self.state, latest, workout) = (.none, nil, nil)
        if let session { await Self.release(session, state.over.numbered(number(state)), services.sleep) }
    }

    /// The Watch goes by itself when it reads this. If it cannot be told, its session is ended from here.
    private static func release(_ session: any SharedWatchSession, _ last: BesideState, _ sleep: @escaping (Duration) async throws -> Void) async {
        guard let data = last.data, (try? await sent(data, to: session, sleep)) == true else { return session.end() }
    }

    /// False when Apple has not said in good time whether it went. Other developers have seen it never say.
    private static func sent(_ data: Data, to session: any SharedWatchSession, _ sleep: @escaping (Duration) async throws -> Void) async throws -> Bool {
        let (answers, voice) = AsyncThrowingStream<Bool, any Error>.makeStream()
        Task {
            do {
                try await session.send(data)
                voice.yield(true)
            } catch { voice.finish(throwing: error) }
        }
        let limit = Task { if (try? await sleep(.seconds(triesAgainAfter))) != nil { voice.yield(false) } }
        defer { limit.cancel() }
        for try await went in answers { return went }
        throw CancellationError()
    }

    /// Above every number before it, those from before the app was closed too: it
    /// sends once a second, and counts tenths of a second.
    private func number(_ state: BesideState) -> Int {
        revision = max(revision + 1, Int(now.timeIntervalSince(state.startedAt) * 10))
        return revision
    }

    private func tell() {
        guard telling == nil else { return }
        telling = Task { [weak self] in await self?.tellNewest() }
    }

    /// Until the Watch knows how things stand: the newest each time, and never twice the same.
    private func tellNewest() async {
        while !Task.isCancelled {
            guard let session, let workout, workout != told else {
                telling = nil
                return
            }
            let wait = min(tellsFrom?.timeIntervalSince(now) ?? 0, Self.triesAgainAfter)
            guard wait <= 0 else {
                try? await services.sleep(.milliseconds(Int(wait * 1_000) + 1))
                continue
            }
            (told, tellsFrom) = (workout, now + 1)
            do {
                guard let data = workout.numbered(number(workout)).of(services.player()).data else { continue }
                guard try await Self.sent(data, to: session, services.sleep) else {
                    // Not known to be lost, so nothing is said of that. The newest goes again.
                    if !Task.isCancelled { told = nil }
                    continue
                }
                if !Task.isCancelled, state == .lost { state = .helping }
            } catch {
                guard !Task.isCancelled else { return }
                (told, tellsFrom) = (nil, now + Self.triesAgainAfter)
                lose()
            }
        }
    }

    // MARK: - Hearing it

    private func hear(_ event: SharedWatchEvent, from which: any SharedWatchSession) {
        guard session === which else { return }
        switch event {
        case .lost:
            // Apple says it is no good any more. The Watch shows another when it is back.
            leave()
            lose()
        case .heard(let data):
            if let command = BesideRowCommand(data), let workout,
               command.applies(to: workout.of(services.player()), now: now) {
                let local = command.relayed(for: workout)
                if case .going(let own) = services.standing(), own.workoutID == workout.workoutID {
                    rowCommand?(local)
                } else {
                    relayRowCommand?(local)
                }
                return
            }
            guard let pulse = BesidePulse(data), pulse.workoutID == workout?.workoutID else { return }
            if state == .lost { state = .helping }
            // A Watch whose clock is ahead would have its reading shown too long.
            let reading = HeartRateReading(beats: Double(pulse.beatsPerMinute), at: min(pulse.at, now))
            guard reading.isFresh(at: now), latest.map({ reading.at > $0.at }) ?? true else { return }
            latest = reading
            voice?.yield(reading)
        }
    }

    /// The last reading stays until it is too old to show.
    private func lose() {
        guard state == .helping else { return }
        state = .lost
        note(.linkDropped)
    }

    private func note(_ event: TrialEvent) {
        guard let workout else { return }
        services.trial?.add(event, kind: "helped " + workout.kind.rawValue, at: now, of: workout.startedAt)
    }
}

/// Keeps the Watch in step with the workout. It is called after each change, and
/// comes back at once: nothing the player does waits for the Watch.
@MainActor
final class BesideHost {
    let link: any BesideLink
    private let inHand: WorkoutInHand
    /// The workout as it was at the last change.
    private var last: BesideState?

    init(_ inHand: WorkoutInHand, link: any BesideLink) {
        self.inHand = inHand
        self.link = link
        let receive: (BesideRowCommand) -> Void = { [weak run = inHand.run] command in
            Task { await run?.takeRowCommand(command) }
        }
        (link as? PhoneBesideLink)?.rowCommand = receive
        (link as? PadBesideLinks)?.onRowCommand(receive)
    }

    var standing: WorkoutInHand.Standing { inHand.standing }

    /// Nil on an iPad, which has no Watch.
    static func make(settings: ConnectionSettings, store: LiveWorkoutStore, run: LiveRun?) -> BesideHost? {
        guard RunRecording.measures, HKHealthStore.isHealthDataAvailable() else { return nil }
        let inHand = WorkoutInHand(store: store, run: run, tellsRace: true)
        let watch = AppleWatchCalling(wire: settings) { settings.watchPresence }
        return BesideHost(inHand, link: PhoneBesideLink(watch: watch, services: .init(
            standing: { inHand.standing },
            player: {
                let scope = settings.accountScope
                return scope == RecoveryEnergyScopeIdentity.unconfigured ? nil : BesideState.mark(of: scope)
            },
            trial: .shared)))
    }

    func follow() {
        let link = link, before = last
        switch inHand.standing {
        case .unknown: return
        case .none:
            last = nil
            if let before { Task { await link.end(before.over) } }
        case .going(let now):
            guard now != before else { return }
            last = now
            let isNew = now.workoutID != before?.workoutID
            Task {
                if isNew, let before { await link.end(before.over) }
                if isNew { await link.ask(now) } else { await link.send(now) }
            }
        }
    }
}
