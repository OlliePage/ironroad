import CryptoKit
import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// What an iPad would hear and say.
@MainActor
private final class PadRadio: NearbyRadio {
    let pad = UUID()
    private(set) var starts = 0, dismissed: [UUID] = [], sent: [Data] = []
    private(set) var hear: ((NearbyEvent) -> Void)?
    func start(_ hear: @escaping (NearbyEvent) -> Void) { (self.hear, starts) = (hear, starts + 1) }
    func stop() { hear = nil }
    func send(_ pieces: [Data], to peer: UUID) { sent += pieces }
    func dismiss(_ peer: UUID) { dismissed.append(peer) }
}

@MainActor
private final class PadBench {
    let radio = PadRadio(), key = SymmetricKey(size: .bits256)
    var now = WatchTrainPractice.instant
    var hasKey = true, helps = true, isHelping = false
    private(set) var begun: [WorkoutRecordingKind?] = [], heard: [BesideState] = [], losses = 0
    private(set) var wire: WatchPadWire!
    private var revision = 0

    init() {
        wire = WatchPadWire(radio: radio, services: .init(
            now: { [unowned self] in now }, sleep: { _ in try await Task.sleep(for: .seconds(600)) }, key: { [unowned self] in hasKey ? key : nil },
            isHelping: { [unowned self] in isHelping },
            begin: { [unowned self] in
                begun.append($0)
                isHelping = helps
                return helps
            },
            lost: { [unowned self] in losses += 1 }))
        wire.listen { [unowned self] in if let state = BesideState($0) { heard.append(state) } }
    }

    func join() { radio.hear?(.joined(radio.pad, limit: 180)) }

    func say(key other: SymmetricKey? = nil, ended: Bool = false) async throws {
        revision += 1
        let state = BesideState(workoutID: "a-row", revision: revision, kind: .row, startedAt: now, metres: 120, ended: ended)
        for piece in try NearbyParcel.pieces(try #require(state.data), key: other ?? key, limit: 180, now: now) { radio.hear?(.piece(radio.pad, piece)) }
        for _ in 0..<60 { await Task.yield() }
    }

    /// What the iPad was told, opened.
    var told: [Data] {
        var joiner = NearbyParcel.Joiner(key: key)
        return radio.sent.compactMap { joiner.take($0, now: now) }
    }
}

@MainActor
@Suite("The Watch joins an iPad with no iPhone")
struct WatchPadWireTests {
    @Test("It says that it is there, takes up the iPad's row once, and passes on how it stands")
    func joins() async throws {
        let bench = PadBench()
        bench.wire.open(true)
        bench.join()
        #expect(bench.told == [BesideState.hello])
        try await bench.say()
        try await bench.say()
        #expect(bench.begun.map { $0?.activity } == [.rowing] && bench.heard.map(\.revision) == [1, 2])
        try await bench.wire.tell(Data("151".utf8))
        #expect(bench.told.last == Data("151".utf8))
        // The wrist goes down, and it goes on helping.
        bench.wire.open(false)
        #expect(bench.radio.hear != nil)
        bench.radio.hear?(.left(bench.radio.pad))
        #expect(bench.losses == 1)
    }

    @Test("Without the key Bluetooth is not touched, and closed with nothing to help it looks no longer")
    func quiet() {
        let bench = PadBench()
        bench.hasKey = false
        bench.wire.open(true)
        #expect(bench.radio.starts == 0)
        bench.hasKey = true
        bench.wire.follow()
        #expect(bench.radio.starts == 1)
        bench.wire.open(false)
        #expect(bench.radio.hear == nil)
    }

    @Test("Another player's iPad is nothing, one it could not help is left for a minute, and one that is over begins nothing")
    func others() async throws {
        let bench = PadBench()
        bench.helps = false
        bench.wire.open(true)
        bench.join()
        try await bench.say(key: SymmetricKey(size: .bits256))
        #expect(bench.begun.isEmpty)
        try await bench.say(ended: true)
        #expect(bench.begun.isEmpty)
        try await bench.say()
        try await bench.say()
        #expect(bench.begun.count == 1 && bench.heard.isEmpty)
        bench.now += 61
        bench.helps = true
        try await bench.say()
        #expect(bench.begun.count == 2 && bench.heard.count == 1)
    }
}
