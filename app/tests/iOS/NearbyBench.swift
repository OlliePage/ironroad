import CryptoKit
import Foundation
import IronroadCore
import Observation

@testable import Ironroad

/// Bluetooth without the air: devices that have met hear each other's pieces.
@MainActor
final class ScriptedRadio: NearbyRadio {
    let id = UUID()
    private(set) var starts = 0
    /// Every piece it sent, by whom it was for.
    private(set) var sent: [UUID: [Data]] = [:]
    private var hear: ((NearbyEvent) -> Void)?
    private var others: [UUID: ScriptedRadio] = [:]

    func start(_ hear: @escaping (NearbyEvent) -> Void) {
        self.hear = hear
        starts += 1
    }

    func stop() {
        hear = nil
        for other in others.values { part(from: other) }
    }

    func send(_ pieces: [Data], to peer: UUID) {
        sent[peer, default: []] += pieces
        for piece in pieces { others[peer]?.hear?(.piece(id, piece)) }
    }

    func dismiss(_ peer: UUID) { if let other = others[peer] { part(from: other) } }

    var isOn: Bool { hear != nil }
    func knows(_ other: ScriptedRadio) -> Bool { others[other.id] != nil }

    /// The iPad finds the iPhone. It listens before it is spoken to.
    func meet(_ iPhone: ScriptedRadio, limit: Int = 180) {
        guard isOn, iPhone.isOn else { return }
        (others[iPhone.id], iPhone.others[id]) = (iPhone, self)
        hear?(.joined(iPhone.id, limit: limit))
        iPhone.hear?(.joined(id, limit: limit))
    }

    func part(from other: ScriptedRadio) {
        (others[other.id], other.others[id]) = (nil, nil)
        hear?(.left(other.id))
        other.hear?(.left(id))
    }
}

/// A player's iPhone with the switch on and a Watch beside it, in a room where iPads come and go.
@MainActor
final class NearbyBench {
    @MainActor @Observable
    final class OwnWorkout { var isOn = false }

    static let six = Date(timeIntervalSince1970: 1_798_480_800)

    var now = NearbyBench.six
    let key = SymmetricKey(size: .bits256)
    /// Whether the iPhone still has it.
    var hasKey = true
    let watch = ScriptedBesideLink()
    let own = OwnWorkout()
    let iPhone = ScriptedRadio()
    private(set) var relay: NearbyRelay!

    init() {
        relay = NearbyRelay(watch: watch, hasOwnWorkout: { [own] in own.isOn }, key: { [unowned self] in hasKey ? key : nil }, radio: iPhone,
                            now: { [unowned self] in now })
        relay.start()
    }

    struct Pad {
        let link: PadBesideLink
        let radio: ScriptedRadio
    }

    func pad(_ key: SymmetricKey?) -> Pad {
        let radio = ScriptedRadio()
        return Pad(link: PadBesideLink(radio: radio, key: { key }, now: { [unowned self] in now }), radio: radio)
    }

    func lift(_ id: String = "a-lift", startedAt: Date = NearbyBench.six, rest: BesideState.Rest? = nil, records: Int = 0) -> BesideState {
        BesideState(workoutID: id, kind: .lift, startedAt: startedAt, rest: rest, next: "Bench Press", records: records)
    }

    /// An iPad of the player's own, with a lift under way that the Watch helps with.
    func helped() async -> Pad {
        let pad = self.pad(key)
        await pad.link.ask(lift())
        pad.radio.meet(iPhone)
        await until { !self.watch.asked.isEmpty }
        return pad
    }

    func until(_ isTrue: () -> Bool) async {
        for _ in 0..<400 where !isTrue() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// Long enough for whatever would come to have come.
    func rest() async { try? await Task.sleep(for: .milliseconds(60)) }
}
