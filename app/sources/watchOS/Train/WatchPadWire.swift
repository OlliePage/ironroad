import CryptoKit
import Foundation
import IronroadCore

/// The way between this Watch and the player's iPad, with no iPhone. The iPad is found and the Watch joins it, because no
/// Watch may be found. It looks while Ironroad is open here, and for as long as it helps the iPad.
@MainActor
final class WatchPadWire: BesideWire {
    @MainActor struct Services {
        var now: () -> Date = Date.init
        var sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        /// Nil until the iPhone has handed it over. Before that Bluetooth is not touched.
        var key: () -> SymmetricKey?
        /// Whether the Watch helps a workout now, whoever's it is.
        var isHelping: () -> Bool = { false }
        /// The iPad has a workout. False when the Watch cannot help with it.
        var begin: (WorkoutRecordingKind?) async -> Bool = { _ in false }
        /// The iPad is out of reach.
        var lost: () -> Void = {}
    }

    /// While it is not told how things stand it says that it is there.
    static let saysItIsThereEvery: TimeInterval = 3
    /// One that the Watch could not help with is not taken up again at every message.
    static let triesAgainAfter: TimeInterval = 60
    /// How long an iPad that was found has to show whose it is.
    static let stranger: TimeInterval = 20

    private struct Peer {
        let limit: Int
        var joiner: NearbyParcel.Joiner
        let since: Date
    }

    private let radio: any NearbyRadio
    var services: Services
    private var heard: (@MainActor (Data) -> Void)?
    private var peers: [UUID: Peer] = [:]
    /// The player's own iPad: the one that has sent something this key opens.
    private var pad: UUID?
    private var isOn = false
    /// Ironroad is in front.
    private var isOpen = false
    private var isBeginning = false
    /// The newest word of a workout that is being taken up.
    private var newest: Data?
    private var refused: (id: String, at: Date)?
    private var heardAt = Date.distantPast
    private var ticking: Task<Void, Never>?

    init(radio: any NearbyRadio, services: Services) {
        self.radio = radio
        self.services = services
    }

    func listen(_ heard: @escaping @MainActor (Data) -> Void) { self.heard = heard }

    func tell(_ data: Data) async throws {
        guard let pad else { throw CancellationError() }
        say(data, to: pad)
    }

    /// The app comes to the front, or goes. It goes on helping in the background, as its session does.
    func open(_ isOpen: Bool) {
        self.isOpen = isOpen
        refused = nil
        follow()
    }

    /// Looked at again whenever helping has begun or ended.
    func follow() {
        let isWanted = (isOpen || services.isHelping() || isBeginning) && services.key() != nil
        guard isWanted != isOn else { return }
        isOn = isWanted
        guard isOn else {
            radio.stop()
            ticking?.cancel()
            (peers, pad, newest) = ([:], nil, nil)
            return
        }
        radio.start { [weak self] in self?.hear($0) }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                guard let sleep = self?.services.sleep else { return }
                do { try await sleep(.seconds(Self.saysItIsThereEvery)) } catch { return }
                self?.tick()
            }
        }
    }

    func tick() {
        follow()
        let now = services.now()
        for (peer, met) in peers where peer != pad && now.timeIntervalSince(met.since) >= Self.stranger {
            peers[peer] = nil
            radio.dismiss(peer)
        }
        guard now.timeIntervalSince(heardAt) >= Self.saysItIsThereEvery else { return }
        for peer in peers.keys where pad == nil || peer == pad { say(BesideState.hello, to: peer) }
    }

    private func hear(_ event: NearbyEvent) {
        switch event {
        case .joined(let peer, let limit):
            guard pad == nil, let key = services.key() else { return radio.dismiss(peer) }
            peers[peer] = Peer(limit: limit, joiner: .init(key: key), since: services.now())
            say(BesideState.hello, to: peer)
        case .piece(let peer, let piece):
            guard let message = peers[peer]?.joiner.take(piece, now: services.now()) else { return }
            if pad == nil { pad = peer }
            if peer == pad, let state = BesideState(message) { take(message, state) }
        case .left(let peer):
            peers[peer] = nil
            guard peer == pad else { return }
            pad = nil
            services.lost()
        }
    }

    private func take(_ message: Data, _ state: BesideState) {
        heardAt = services.now()
        newest = message
        // While it helps the iPhone the session passes this over.
        guard !services.isHelping() else {
            if !isBeginning { heard?(message) }
            return
        }
        guard !isBeginning, !state.ended else { return }
        if let refused, refused.id == state.workoutID, services.now().timeIntervalSince(refused.at) < Self.triesAgainAfter { return }
        isBeginning = true
        Task {
            let helps = await services.begin(state.recording)
            isBeginning = false
            refused = helps ? nil : (state.workoutID, services.now())
            if helps, let newest { heard?(newest) }
            follow()
        }
    }

    private func say(_ message: Data, to peer: UUID) {
        guard let limit = peers[peer]?.limit, let key = services.key(),
              let pieces = try? NearbyParcel.pieces(message, key: key, limit: limit, now: services.now()) else { return }
        radio.send(pieces, to: peer)
    }
}
