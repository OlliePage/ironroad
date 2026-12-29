import CryptoKit
import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// The iPad's own end, with an iPhone that says what it is told to.
@Suite("The Watch's heart rate on an iPad")
@MainActor
struct PadBesideLinkTests {
    private let bench = NearbyBench()

    /// An iPhone in the room with the player's key.
    private func iPhone(near pad: NearbyBench.Pad) throws -> ScriptedRadio {
        let radio = ScriptedRadio()
        radio.start { _ in }
        pad.radio.meet(radio)
        try say(Data(), from: radio, to: pad)
        return radio
    }

    private func say(_ message: Data, from iPhone: ScriptedRadio, to pad: NearbyBench.Pad) throws {
        iPhone.send(try NearbyParcel.pieces(message, key: bench.key, limit: 180, now: bench.now), to: pad.radio.id)
    }

    private func pulse(_ beats: Int, of workout: String = "a-lift", ago seconds: Double = 0) throws -> Data {
        try #require(BesidePulse(workoutID: workout, beatsPerMinute: beats, at: bench.now - seconds).data)
    }

    /// Everything this iPhone was told, in order.
    private func told(_ iPhone: ScriptedRadio, by pad: NearbyBench.Pad) -> [BesideState] {
        var joiner = NearbyParcel.Joiner(key: bench.key), told: [BesideState] = []
        for piece in pad.radio.sent[iPhone.id] ?? [] {
            if let state = joiner.take(piece, now: bench.now).flatMap({ BesideState($0) }) { told.append(state) }
        }
        return told
    }

    @Test("A reading nine seconds old is shown, one of eleven is not, and neither is one for another workout")
    func byWhenItWasTaken() async throws {
        let pad = bench.pad(bench.key)
        await pad.link.ask(bench.lift())
        let iPhone = try self.iPhone(near: pad)
        try say(try pulse(131, ago: 11), from: iPhone, to: pad)
        try say(try pulse(150, of: "another-lift"), from: iPhone, to: pad)
        #expect(pad.link.latest == nil && pad.link.state == .asking)
        try say(try pulse(128, ago: 9), from: iPhone, to: pad)
        #expect(pad.link.heart(at: bench.now)?.beats == 128 && pad.link.state == .helping)
        bench.now += 2
        #expect(pad.link.heart(at: bench.now) == nil)
    }

    @Test("With no key Bluetooth is never touched, whatever the workout does")
    func noKey() async {
        let pad = bench.pad(nil)
        await pad.link.ask(bench.lift())
        await pad.link.send(bench.lift(records: 1))
        await pad.link.end(bench.lift())
        #expect(pad.radio.starts == 0 && pad.link.state == .none)
    }

    @Test("Turned off on the iPhone during a workout, the iPad looks no longer")
    func turnedOff() async throws {
        var isOn = true
        let radio = ScriptedRadio()
        let link = PadBesideLink(radio: radio, key: { [bench] in isOn ? bench.key : nil }, now: { [bench] in bench.now })
        await link.ask(bench.lift())
        link.tick()
        #expect(radio.isOn)
        isOn = false
        link.tick()
        #expect(!radio.isOn && link.state == .none)
    }

    @Test("With the key gone while the Watch helps, it is off and not lost, whether the iPhone lets go or says nothing more", arguments: [true, false])
    func keyGoneWhileHelped(letsGo: Bool) async throws {
        var isOn = true
        let radio = ScriptedRadio()
        let link = PadBesideLink(radio: radio, key: { [bench] in isOn ? bench.key : nil }, now: { [bench] in bench.now })
        let pad = NearbyBench.Pad(link: link, radio: radio)
        await link.ask(bench.lift())
        let iPhone = try self.iPhone(near: pad)
        try say(try pulse(120), from: iPhone, to: pad)
        #expect(link.state == .helping)
        isOn = false
        if letsGo { radio.part(from: iPhone) } else { bench.now += 20 }
        #expect(link.state == .helping)
        link.tick()
        #expect(link.state == .none && !radio.isOn)
    }

    @Test("With no iPhone near nothing waits and nothing shows, and one that comes later is still heard")
    func nobodyNear() async throws {
        let pad = bench.pad(bench.key)
        await pad.link.ask(bench.lift())
        await pad.link.send(bench.lift(records: 1))
        #expect(pad.link.state == .asking)
        bench.now += 10
        pad.link.tick()
        #expect(pad.link.state == .none && pad.link.latest == nil && pad.radio.isOn)

        let iPhone = try self.iPhone(near: pad)
        #expect(told(iPhone, by: pad).map(\.records) == [1])
        try say(try pulse(120), from: iPhone, to: pad)
        #expect(pad.link.state == .helping)
        await pad.link.end(bench.lift(records: 1))
        #expect(told(iPhone, by: pad).last?.ended == true && !pad.radio.isOn && pad.link.latest == nil && pad.link.state == .none)
    }

    @Test("Changes within a second go as one, the newest, and a long set is said again every five minutes")
    func onceASecond() async throws {
        let pad = bench.pad(bench.key)
        await pad.link.ask(bench.lift())
        let iPhone = try self.iPhone(near: pad)
        for records in 1...3 { await pad.link.send(bench.lift(records: records)) }
        #expect(told(iPhone, by: pad).map(\.records) == [0])
        bench.now += 1
        pad.link.tick()
        #expect(told(iPhone, by: pad).map(\.records) == [0, 3])
        bench.now += 30
        pad.link.tick()
        #expect(told(iPhone, by: pad).map(\.records) == [0, 3])
        // By then the first two open no more, so this is a new one.
        bench.now += 270
        pad.link.tick()
        #expect(told(iPhone, by: pad).map(\.records) == [3])
    }

    @Test("Twenty seconds without a reading, or the iPhone carried off, is a Watch lost, and it comes back by itself")
    func lost() async throws {
        let pad = bench.pad(bench.key)
        await pad.link.ask(bench.lift())
        let iPhone = try self.iPhone(near: pad)
        try say(try pulse(120), from: iPhone, to: pad)
        bench.now += 20
        pad.link.tick()
        #expect(pad.link.state == .lost)
        try say(try pulse(121), from: iPhone, to: pad)
        #expect(pad.link.state == .helping)
        pad.radio.part(from: iPhone)
        #expect(pad.link.state == .lost)
        pad.radio.meet(iPhone)
        try say(try pulse(122), from: iPhone, to: pad)
        #expect(pad.link.state == .helping && pad.link.latest?.beats == 122)
    }
}
