import CryptoKit
import Foundation
import IronroadCore
import Observation

/// The iPhone's end of an iPad's workout: it asks the Watch to help with it as
/// it would for one of its own, and passes each reading of the heart on. It
/// keeps nothing. This iPhone's own workout always comes first: while there is
/// one the iPad is not answered, and one that starts lets the iPad go.
///
/// Whoever is near may listen or call. Only what opens with the player's own key
/// is taken for an iPad of theirs, and only that iPad is sent a reading.
@MainActor
final class NearbyRelay {
    /// The Watch lets go by itself after as long.
    static let silence: TimeInterval = 15 * 60
    /// An iPad out of reach may only be round the corner. After this long the Watch is let go.
    static let outOfReach: TimeInterval = 2 * 60
    /// A Watch that did not answer, or was lost, is asked again this seldom.
    static let askAgain: TimeInterval = 60

    private struct Peer {
        let limit: Int
        var joiner: NearbyParcel.Joiner
    }

    /// The iPad's workout that the Watch helps with now.
    private struct Guest {
        var peer: UUID
        var state: BesideState
        var heardAt: Date
        var askedAt: Date
        /// Since when it is out of reach.
        var leftAt: Date?
    }

    private let watch: any BesideLink
    private let hasOwnWorkout: () -> Bool
    private let isAllowed: () -> Bool
    private let key: () -> SymmetricKey?
    private let radio: any NearbyRadio
    private let now: () -> Date

    private var peers: [UUID: Peer] = [:]
    private var guest: Guest?
    /// Workouts that have ended. A message that comes late does not begin one again.
    private var over: Set<String> = []
    private var listening: Task<Void, Never>?
    private var ticking: Task<Void, Never>?
    private var isOn = false
    private var isFollowing = false

    init(watch: any BesideLink, hasOwnWorkout: @escaping () -> Bool, isAllowed: @escaping () -> Bool = { true },
         key: @escaping () -> SymmetricKey?, radio: any NearbyRadio, now: @escaping () -> Date = Date.init) {
        self.watch = watch
        self.hasOwnWorkout = hasOwnWorkout
        self.isAllowed = isAllowed
        self.key = key
        self.radio = radio
        self.now = now
        (watch as? PhoneBesideLink)?.relayRowCommand = { [weak self] command in
            guard let self, let guest = self.guest, !self.hasOwnWorkout(), self.isAllowed(), command.applies(to: guest.state, now: self.now()),
                  let message = command.data else { return }
            self.say(message, to: guest.peer)
        }
    }

    func start() {
        guard !isOn else { return }
        isOn = true
        radio.start { [weak self] in self?.hear($0) }
        followOwnWorkout()
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        letGo()
        radio.stop()
        peers = [:]
    }

    // MARK: - The iPad

    private func hear(_ event: NearbyEvent) {
        switch event {
        case .joined(let peer, let limit):
            guard let key = key() else { return }
            peers[peer] = Peer(limit: limit, joiner: .init(key: key))
            // Nothing, but sealed: the player's own iPad knows by it that this is their iPhone, and nobody else learns a thing.
            say(Data(), to: peer)
        case .piece(let peer, let piece):
            if let message = peers[peer]?.joiner.take(piece, now: now()), let state = BesideState(message) { take(state, from: peer) }
        case .left(let peer):
            peers[peer] = nil
            if guest?.peer == peer { guest?.leftAt = now() }
        }
    }

    private func take(_ state: BesideState, from peer: UUID) {
        guard !state.workoutID.isEmpty, !over.contains(state.workoutID) else { return }
        guard isAllowed(), key() != nil, !hasOwnWorkout() else { return letGo() }
        if var guest {
            if guest.state.workoutID == state.workoutID {
                guard state.revision > guest.state.revision else { return }
                (guest.peer, guest.state, guest.heardAt, guest.leftAt) = (peer, state, now(), nil)
                let isSilent = watch.state == .none || watch.state == .lost
                let asks = isSilent && now().timeIntervalSince(guest.askedAt) >= Self.askAgain
                if asks { guest.askedAt = now() }
                self.guest = guest
                if state.ended { return finish() }
                Task { [watch] in if asks { await watch.ask(state) } else { await watch.send(state) } }
                return
            }
            // One left behind on an iPad gives way to one begun after it.
            guard state.startedAt > guest.state.startedAt else { return }
            finish()
        }
        guard !state.ended else { return }
        guest = Guest(peer: peer, state: state, heardAt: now(), askedAt: now())
        // The stream first, or the first reading would find nobody.
        let readings = watch.readings()
        listening = Task { [weak self] in
            for await reading in readings { self?.pass(reading) }
        }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self else { return }
                tick()
            }
        }
        Task { [watch] in await watch.ask(state) }
    }

    private func pass(_ reading: HeartRateReading) {
        // In a pocket the app may sleep between two readings, and its clock with it.
        tick()
        guard let guest, !hasOwnWorkout(), reading.isFresh(at: now()),
              let pulse = BesidePulse(workoutID: guest.state.workoutID, beatsPerMinute: Int(reading.beats.rounded()), at: reading.at).data else { return }
        say(pulse, to: guest.peer)
    }

    private func say(_ message: Data, to peer: UUID) {
        guard let limit = peers[peer]?.limit, let key = key(),
              let pieces = try? NearbyParcel.pieces(message, key: key, limit: limit, now: now()) else { return }
        radio.send(pieces, to: peer)
    }

    // MARK: - The end of it

    /// An iPad that has said nothing for so long, or is out of reach, has gone home. With the key gone
    /// it was turned off on another device, or its player's account is deleted.
    func tick() {
        guard let guest else { return }
        guard key() != nil else { return letGo() }
        let isSilent = now().timeIntervalSince(guest.heardAt) >= Self.silence
        let isGone = guest.leftAt.map { now().timeIntervalSince($0) >= Self.outOfReach } ?? false
        if isSilent || isGone { letGo() }
    }

    private func finish() {
        if let guest { over.insert(guest.state.workoutID) }
        letGo()
    }

    private func letGo() {
        guard let guest else { return }
        self.guest = nil
        listening?.cancel()
        ticking?.cancel()
        // By the iPad's own ID, so that it can never end one this iPhone has begun since.
        Task { [watch] in await watch.end(guest.state.over) }
    }

    /// Hears a workout of this iPhone's own begin, whichever screen or button began it.
    private func followOwnWorkout() {
        guard isOn, !isFollowing else { return }
        isFollowing = true
        withObservationTracking { _ = hasOwnWorkout() } onChange: { [weak self] in
            // It says so just before the change, so it is looked at just after.
            Task { @MainActor [weak self] in self?.ownWorkoutChanged() }
        }
    }

    private func ownWorkoutChanged() {
        isFollowing = false
        if hasOwnWorkout() { letGo() }
        followOwnWorkout()
    }
}
