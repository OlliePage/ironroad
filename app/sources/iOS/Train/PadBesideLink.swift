import CryptoKit
import Foundation
import IronroadCore
import Observation

/// One of the two ways an iPad's workout has to the Watch (`PadBesideLinks`): the Watch itself, which joins the iPad, or the
/// player's own iPhone nearby, which passes the messages on. Apple gives a Watch's workout to an iPhone alone. While
/// neither is there this says nothing, and the workout is as it is without a Watch.
@MainActor @Observable
final class PadBesideLink: BesideLink {
    /// After this long without an answer nothing more is said of it. It still looks.
    static let patience: TimeInterval = 10
    /// The Watch is taken for lost once no reading has come for so long, and the iPad says itself when rest ends.
    static let quiet: TimeInterval = 20
    /// How long an iPhone that was found has to show whose it is.
    static let stranger: TimeInterval = 5
    /// Sent again with nothing new in it, so that iPhone and Watch do not take a long set for the end.
    static let sayAgain: TimeInterval = 5 * 60

    private(set) var state = BesideLinkState.none
    private(set) var latest: HeartRateReading?

    private struct Peer {
        let limit: Int
        var joiner: NearbyParcel.Joiner
        let since: Date
    }

    @ObservationIgnored private let radio: any NearbyRadio
    @ObservationIgnored private let key: () -> SymmetricKey?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let trial: TrialRecordFile?
    /// The workout as it stands, from `ask` to `end`.
    @ObservationIgnored private var workout: BesideState?
    @ObservationIgnored var rowCommand: ((BesideRowCommand) -> Void)?
    @ObservationIgnored private var peers: [UUID: Peer] = [:]
    /// The player's own iPhone, or their Watch: the one that has sent something this key opens.
    @ObservationIgnored private var iPhone: UUID?
    @ObservationIgnored private var isPrepared = false
    @ObservationIgnored private var isOnAir = false
    @ObservationIgnored private var number = 0
    @ObservationIgnored private var askedAt = Date.distantPast
    @ObservationIgnored private var sentAt = Date.distantPast
    @ObservationIgnored private var heardAt = Date.distantPast
    /// Something has changed since the last message went.
    @ObservationIgnored private var owes = false
    @ObservationIgnored private var voice: AsyncStream<HeartRateReading>.Continuation?
    @ObservationIgnored private var ticking: Task<Void, Never>?

    /// `key` is asked at each START. While there is none Bluetooth is not
    /// touched, so nobody who has not turned this on is ever asked for it.
    init(radio: any NearbyRadio, key: @escaping () -> SymmetricKey?, now: @escaping () -> Date = Date.init, trial: TrialRecordFile? = nil) {
        self.radio = radio
        self.key = key
        self.now = now
        self.trial = trial
    }

    /// The Watch is here before START, so that the page can say so.
    var isReady: Bool { isPrepared && iPhone != nil }

    func prepare() {
        guard !isPrepared, key() != nil else { return }
        isPrepared = true
        goOnAir()
    }

    func standDown() {
        isPrepared = false
        if workout == nil { leaveAir() }
    }

    private func goOnAir() {
        guard !isOnAir else { return }
        isOnAir = true
        radio.start { [weak self] in self?.hear($0) }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                tick()
            }
        }
    }

    private func leaveAir() {
        guard isOnAir else { return }
        isOnAir = false
        radio.stop()
        ticking?.cancel()
        (iPhone, ticking) = (nil, nil)
        peers = [:]
    }

    func readings() -> AsyncStream<HeartRateReading> {
        voice?.finish()
        let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
        self.voice = voice
        return stream
    }

    func ask(_ state: BesideState) async {
        guard !state.ended else { return }
        if workout?.workoutID == state.workoutID {
            workout = state
            if self.state == .none || self.state == .lost { beginAsking() }
            return post()
        }
        forget()
        guard key() != nil else { return }
        workout = state
        beginAsking()
        goOnAir()
        // It was here before START.
        if iPhone != nil { post() }
    }

    private func beginAsking() {
        askedAt = now()
        turn(.asking, .link(.asked))
    }

    func send(_ state: BesideState) async {
        guard let workout, workout.workoutID == state.workoutID else { return }
        self.workout = state
        post()
    }

    func end(_ state: BesideState) async {
        guard let workout, workout.workoutID == state.workoutID else { return }
        say(state.over)
        note(.link(.ended))
        forget()
    }

    /// Also when another workout begins, whose first message lets the last one go.
    private func forget() {
        (workout, latest) = (nil, nil)
        owes = false
        state = .none
        if !isPrepared { leaveAir() }
    }

    private func turn(_ next: BesideLinkState, _ event: TrialEvent) {
        state = next
        note(event)
    }

    private func note(_ event: TrialEvent) {
        guard let workout else { return }
        trial?.add(event, kind: workout.kind.rawValue, at: now(), of: workout.startedAt)
    }

    // MARK: - To the iPhone

    /// Once a second at most, and then the newest.
    private func post() {
        owes = true
        if now().timeIntervalSince(sentAt) >= 1 { sayWhatIsOwed() }
    }

    private func sayWhatIsOwed() {
        guard owes, let workout, iPhone != nil else { return }
        say(workout)
    }

    private func say(_ state: BesideState) {
        // By the clock, so that it goes on going up when the app was closed half way.
        number = max(number + 1, Int(now().timeIntervalSince1970 * 10))
        guard let iPhone, let limit = peers[iPhone]?.limit, let key = key(), let message = state.numbered(number).data,
              let pieces = try? NearbyParcel.pieces(message, key: key, limit: limit, now: now()) else { return }
        radio.send(pieces, to: iPhone)
        sentAt = now()
        owes = false
    }

    // MARK: - From it

    private func hear(_ event: NearbyEvent) {
        guard isOnAir else { return }
        switch event {
        case .joined(let peer, let limit):
            guard iPhone == nil, let key = key() else { return dismiss(peer) }
            peers[peer] = Peer(limit: limit, joiner: .init(key: key), since: now())
        case .piece(let peer, let piece):
            guard let message = peers[peer]?.joiner.take(piece, now: now()) else { return }
            found(peer)
            guard peer == iPhone else { return }
            if let command = BesideRowCommand(message), let workout, command.applies(to: workout, now: now()) {
                rowCommand?(command)
                return
            }
            if let pulse = BesidePulse(message) { return take(pulse) }
            // It has nothing to go by yet, and says so again and again.
            if now().timeIntervalSince(sentAt) >= 2 { owes = true }
        case .left(let peer):
            peers[peer] = nil
            guard peer == iPhone else { return }
            iPhone = nil
            // With the key gone it was turned off, and the next `tick` puts it away.
            if state == .helping, key() != nil { turn(.lost, .linkDropped) }
        }
    }

    /// The key opened what this one sent, so it is the player's own.
    private func found(_ peer: UUID) {
        guard iPhone == nil else { return }
        iPhone = peer
        for other in peers.keys.filter({ $0 != peer }) { dismiss(other) }
        guard workout == nil else {
            owes = true
            return sayWhatIsOwed()
        }
        // Nothing, but sealed: before START the Watch knows by it whose iPad this is.
        guard let limit = peers[peer]?.limit, let key = key(),
              let pieces = try? NearbyParcel.pieces(Data(), key: key, limit: limit, now: now()) else { return }
        radio.send(pieces, to: peer)
    }

    private func dismiss(_ peer: UUID) {
        peers[peer] = nil
        radio.dismiss(peer)
    }

    private func take(_ pulse: BesidePulse) {
        let reading = HeartRateReading(beats: Double(pulse.beatsPerMinute), at: pulse.at)
        guard pulse.workoutID == workout?.workoutID, reading.isFresh(at: now()), reading.at >= latest?.at ?? .distantPast else { return }
        latest = reading
        heardAt = now()
        if state != .helping { turn(.helping, .link(.helping)) }
        voice?.yield(reading)
    }

    /// Once a second while a workout goes on.
    func tick() {
        guard isOnAir else { return }
        // Turned off on the iPhone meanwhile: there is nobody to look for.
        if iPhone == nil, key() == nil {
            isPrepared = false
            return forget()
        }
        let now = self.now()
        for (peer, met) in peers where peer != iPhone && now.timeIntervalSince(met.since) >= Self.stranger { dismiss(peer) }
        if state == .asking, now.timeIntervalSince(askedAt) >= Self.patience { turn(.none, .link(.noAnswer)) }
        if state == .helping, now.timeIntervalSince(heardAt) >= Self.quiet {
            if key() == nil { return forget() }
            turn(.lost, .linkDropped)
        }
        if now.timeIntervalSince(sentAt) >= Self.sayAgain { owes = true }
        if now.timeIntervalSince(sentAt) >= 1 { sayWhatIsOwed() }
    }
}
