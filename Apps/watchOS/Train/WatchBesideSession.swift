import Foundation
import IronroadCore
import Observation

/// The Watch as a helper of a workout that is going on the iPhone.
@MainActor
protocol BesideHelping: AnyObject {
    /// START on the iPhone. False, with nothing begun, when the Watch has a
    /// workout of its own or Health gives it no session. Nil is a lift.
    @discardableResult func asked(_ kind: WorkoutRecordingKind?) async -> Bool
    func received(_ data: Data)
    func linkLost(at: Date)
    func tick(now: Date)
}

/// Lends the iPhone's workout this Watch's heart rate, and taps the wrist for it.
///
/// It has a session of Apple's to itself, which is thrown away in every way that
/// it can end: the workout is the iPhone's to save, and Health must not hold two.
/// It has no server, no file and no list of workouts to put one in.
@MainActor @Observable
final class WatchBesideSession: BesideHelping {
    @MainActor struct Services {
        var now: () -> Date = Date.init
        var sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        /// False while the Watch has a workout of its own, or may have.
        var isFree: () async -> Bool = { false }
        var haptic: (WatchOutcomeHaptic) -> Void = { _ in }
        var trial: TrialRecordFile?
    }

    /// Without a word from the iPhone. It may have been switched off, or left at home.
    static let givesUpAfter: TimeInterval = 900
    /// While the iPhone cannot be heard.
    static let looksEvery: TimeInterval = 15
    /// A heart that has not been read by then will not be: Health may have been told no.
    static let heartIsLateAfter: TimeInterval = 30

    private(set) var isHelping = false
    /// Since when the iPhone cannot be heard, as Apple says. Silence alone is
    /// nothing: a locked iPhone has nothing to say during a set.
    private(set) var lostAt: Date?
    private var reader = BesideReader()
    private var beganAt = Date.distantPast
    @ObservationIgnored private var kind: WorkoutRecordingKind?
    private var hasHeart = false

    @ObservationIgnored private let session: any WatchWorkoutKeeping
    @ObservationIgnored private let services: Services
    /// Goes up with every beginning and every end, so that an answer about one never settles another.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var heardAt = Date.distantPast
    @ObservationIgnored private var lookedAt = Date.distantPast
    @ObservationIgnored private var isLooking = false
    @ObservationIgnored private var toldAt: Date?
    /// The end of the last rest that is done with, tapped or slept through.
    @ObservationIgnored private var restTapped: Date?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var leaving = Task<Void, Never> {}

    /// The session is this one's alone. The player's own workout has another.
    init(session: any WatchWorkoutKeeping, services: Services) {
        self.session = session
        self.services = services
        session.stateChanged = { [weak self] in self?.sessionChanged() }
    }

    private var now: Date { services.now() }

    /// The workout on the iPhone, as it last said. Nil until it has, and when there is none.
    var state: BesideState? { isHelping ? reader.state : nil }
    func pulse(at now: Date) -> Int? { isHelping ? session.pulse(at: now) : nil }
    /// Health gives no heart rate, and never says why.
    func heartIsMissing(at now: Date) -> Bool { isHelping && !hasHeart && now.timeIntervalSince(beganAt) >= Self.heartIsLateAfter }

    // MARK: - From beginning to end

    @discardableResult
    func asked(_ kind: WorkoutRecordingKind?) async -> Bool {
        guard await services.isFree() else { return false }
        // Asked again, it begins afresh, whatever became of the last one.
        await letGo().value
        // The player may have pressed START here meanwhile.
        guard await services.isFree() else { return false }
        guard !isHelping else { return true }
        turn += 1
        let own = turn, began = now
        (isHelping, reader, lostAt, hasHeart, toldAt) = (true, BesideReader(), nil, false, nil)
        (beganAt, heardAt, lookedAt) = (began, began, began)
        self.kind = kind
        let readings = session.pulses()
        listening = Task { [weak self] in for await reading in readings { self?.tell(reading) } }
        await session.help(kind, at: began)
        // Let go meanwhile: the player began a workout here, or Health said no.
        guard own == turn else { return false }
        guard session.state == .running, await mirror(), own == turn else {
            if own == turn { letGo() }
            return false
        }
        note(.link(.helping))
        follow()
        return true
    }

    private func mirror() async -> Bool {
        do {
            try await session.mirror(received: { [weak self] in self?.received($0) }, lost: { [weak self] in
                guard let self else { return }
                linkLost(at: now)
            })
            return true
        } catch { return false }
    }

    /// The other way for question 3. If Apple will not show this session a second
    /// time it may show a new one, and nothing is lost with the old: it was to be
    /// thrown away. What the iPhone last said stays, and the rest with it. If the
    /// trial says that this is needed, it goes into the real branch, but not at
    /// every fifteen seconds: an iPhone that is only out of reach fails as well.
    private func beginAgain() async {
        guard isHelping, lostAt != nil else { return }
        let own = turn
        BesideTrial.say("Q3 the Watch begins a new session, because the old one could not be shown again")
        await session.discard()
        guard own == turn else { return }
        await session.help(kind, at: beganAt)
        guard own == turn, session.state == .running else { return }
        let isShown = await mirror()
        BesideTrial.say("Q3 the new session is shown: \(isShown)")
    }

    /// Ends it and leaves nothing in Health: once, however many reasons come
    /// together. What it gives back is over when the session is.
    @discardableResult
    func letGo() -> Task<Void, Never> {
        guard isHelping else { return leaving }
        turn += 1
        note(.link(.ended))
        (isHelping, reader, lostAt) = (false, BesideReader(), nil)
        listening?.cancel()
        clock?.cancel()
        leaving = Task { [session] in await session.discard() }
        return leaving
    }

    /// Apple opened the app again because a session was still going, and it is
    /// of no workout of this Watch's. The iPhone can ask again.
    func openedAgain() async {
        guard !isHelping else { return }
        await session.discardHelper()
    }

    /// Refused, failed, or another app has begun a workout.
    private func sessionChanged() {
        switch session.state {
        case .idle, .running: break
        case .refused, .takenByAnotherApp, .failed: letGo()
        }
    }

    // MARK: - What the iPhone says

    func received(_ data: Data) {
        guard isHelping else { return }
        if lostAt != nil || reader.state == nil { BesideTrial.say("the Watch hears the iPhone") }
        lostAt = nil
        let before = reader.state, isFirst = before == nil
        for tap in reader.take(data) { services.haptic(tap == .record ? .record : .overtake) }
        // One of another workout, or of an app too new to read, is no word about this one.
        if reader.state != before { heardAt = now }
        guard reader.state?.ended != true else {
            letGo()
            return
        }
        // It could not be sent before there was a workout to send it for.
        if isFirst, let pulse = session.latest { tell(.init(beats: Double(pulse.beatsPerMinute), at: pulse.at)) }
        tick(now: now)
    }

    func linkLost(at: Date) {
        guard isHelping, lostAt == nil else { return }
        (lostAt, lookedAt) = (at, at)
        note(.linkDropped)
        follow()
    }

    /// Everything that is due by now. It goes by dates alone, so it may be asked
    /// at any moment, and the rest ends on time with the iPhone out of reach.
    func tick(now: Date) {
        guard isHelping else { return }
        if let rest = reader.state?.rest, now >= rest.endsAt, restTapped != rest.endsAt {
            restTapped = rest.endsAt
            BesideTrial.say("the Watch taps for the end of rest, \(String(format: "%.2f", now.timeIntervalSince(rest.endsAt))) s after it")
            if RestTap.isDue(at: now, endsAt: rest.endsAt) {
                services.haptic(.restOver)
                note(.restIsOver(by: .tap, endsAt: rest.endsAt, now: now))
            }
        }
        guard now.timeIntervalSince(heardAt) < Self.givesUpAfter else {
            note(.link(.silent))
            letGo()
            return
        }
        if lostAt != nil, !isLooking, now.timeIntervalSince(lookedAt) >= Self.looksEvery {
            (lookedAt, isLooking) = (now, true)
            Task {
                // It is back once the iPhone has said something.
                if !(await mirror()) { await beginAgain() }
                isLooking = false
            }
        }
        follow()
    }

    /// Sleeps until the next thing is due.
    private func follow() {
        clock?.cancel()
        guard isHelping else { return }
        let now = now
        let rest = reader.state?.rest.flatMap { $0.endsAt == restTapped ? nil : $0.endsAt }
        let look = lostAt == nil ? nil : lookedAt.addingTimeInterval(Self.looksEvery)
        guard let next = [heardAt.addingTimeInterval(Self.givesUpAfter), rest, look].compactMap({ $0 }).min() else { return }
        let wait = max(0, next.timeIntervalSince(now)), sleep = services.sleep
        clock = Task { [weak self] in
            // A hair late, never early.
            do { try await sleep(.milliseconds(Int(wait * 1_000) + 20)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            tick(now: self.now)
        }
    }

    // MARK: - What the heart says

    /// Once a second at most. One that is not heard is not sent again: the next is on its way.
    private func tell(_ reading: HeartRateReading) {
        guard isHelping else { return }
        if !hasHeart { BesideTrial.say("Q4 the Watch reads the first heart rate, \(BesideTrial.seconds(since: beganAt)) after it was asked") }
        hasHeart = true
        guard let id = reader.state?.workoutID, !id.isEmpty, toldAt.map({ abs(now.timeIntervalSince($0)) >= 1 }) ?? true,
              let data = BesidePulse(workoutID: id, beatsPerMinute: Int(reading.beats.rounded()), at: reading.at).data else { return }
        toldAt = now
        Task { [session] in try? await session.send(data) }
    }

    private func note(_ event: TrialEvent) { services.trial?.add(event, kind: "helping", at: now, of: beganAt) }
}

extension WatchTrain {
    /// Lets this Watch help with the iPhone's workouts, through a session that is
    /// the helper's alone. The player's own comes first: two cannot be on at once.
    func lend(_ helper: any WatchWorkoutKeeping, _ services: WatchBesideSession.Services) {
        var services = services
        services.isFree = { [weak self] in await self?.isFree() ?? false }
        let beside = WatchBesideSession(session: helper, services: services)
        session.willStart = { [weak beside] in await beside?.letGo().value }
        self.beside = beside
    }

    /// Whether the Watch has no workout of its own, and so may help with the
    /// iPhone's. What is on the disk counts, because Apple may have opened the app
    /// only to ask; and one that will not open yet may be there. A finish that is
    /// saved is only a page.
    func isFree() async -> Bool {
        store.load()
        if let run, !run.live.hasLooked { await run.load() }
        guard !isStarting, !isSaving, store.workout == nil, store.problem != .couldNotOpen, session.state != .running else { return false }
        guard let run else { return true }
        return !run.isStarting && !run.isSaving && run.live.body == nil && run.live.problem != .couldNotOpen
    }

    /// After `recoverSession`. A run that waits to be saved may still need the session that is there.
    func throwAwayHelper() async {
        guard await isFree(), run?.live.unsent.isEmpty != false else { return }
        await beside?.openedAgain()
    }
}
