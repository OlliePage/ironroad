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

    @Test("A Watch that joins before START is there to be seen, hears of the workout at once, and goes when the page is left")
    func beforeStart() async throws {
        let pad = bench.pad(bench.key)
        pad.link.prepare()
        #expect(pad.radio.starts == 1 && !pad.link.isReady)
        let watch = ScriptedRadio()
        watch.start { _ in }
        pad.radio.meet(watch)
        try say(BesideState.hello, from: watch, to: pad)
        #expect(pad.link.isReady)
        // It is answered, or it would take this iPad for a stranger's.
        #expect(!(pad.radio.sent[watch.id] ?? []).isEmpty && told(watch, by: pad).isEmpty)
        await pad.link.ask(bench.lift())
        #expect(pad.radio.starts == 1 && told(watch, by: pad).map(\.workoutID) == ["a-lift"])
        pad.link.standDown()
        #expect(pad.radio.isOn)
        await pad.link.end(bench.lift())
        #expect(!pad.radio.isOn && told(watch, by: pad).last?.ended == true)
    }

    @Test("A late iPhone can carry a row invitation without claiming the Watch is connected")
    func rowOfferThroughPhone() async throws {
        let watch = bench.pad(bench.key), phone = bench.pad(bench.key)
        let both = PadBesideLinks(watch: watch.link, phone: phone.link)
        var actions: [BesideRowAction] = []
        both.onRowCommand { actions.append($0.action) }
        both.prepare()
        #expect(!phone.radio.isOn)
        both.prepareRowRelay()
        #expect(!both.canOfferRow)
        phone.radio.meet(bench.iPhone)
        #expect(both.canOfferRow && !both.isReady)

        let offer = BesideState(workoutID: "row", kind: .row, startedAt: bench.now, pausedAt: bench.now,
                                row: BesideRow(phase: .setup, plannedMetres: 2_000, rowerConnected: true, recorder: .pad))
        await both.ask(offer)
        await bench.until { !bench.watch.asked.isEmpty }
        let shown = try #require(bench.watch.asked.first)
        #expect(shown.row == offer.row && shown.workoutID == offer.workoutID)
        let start = try #require(BesideRowCommand(shown, action: .start, at: bench.now).data)
        try say(start, from: bench.iPhone, to: phone)
        #expect(actions == [.start])
        await both.end(offer)
        try say(start, from: bench.iPhone, to: phone)
        #expect(actions == [.start])
        both.standDownRowRelay()
        #expect(!both.canOfferRow && !phone.radio.isOn && watch.radio.isOn)
        both.standDown()
    }

    @Test("A direct Watch takes the row invitation even when its iPhone is nearby")
    func rowOfferPrefersWatch() async throws {
        let watch = bench.pad(bench.key), phone = bench.pad(bench.key)
        let both = PadBesideLinks(watch: watch.link, phone: phone.link)
        both.prepare()
        both.prepareRowRelay()
        phone.radio.meet(bench.iPhone)
        let wrist = try iPhone(near: watch)
        #expect(both.canOfferRow && both.isReady)
        let offer = BesideState(workoutID: "row", kind: .row, startedAt: bench.now, pausedAt: bench.now,
                                row: BesideRow(phase: .setup, plannedMetres: 2_000, rowerConnected: true, recorder: .pad))
        await both.ask(offer)
        #expect(told(wrist, by: watch).first?.row == offer.row)
        #expect(told(bench.iPhone, by: phone).isEmpty)
        both.standDown()
        await both.end(offer)
        #expect(!watch.radio.isOn && !phone.radio.isOn)
    }

    @Test("The Watch alone is enough, and one that has not joined is not called a Watch that is gone")
    func twoWays() async throws {
        let watch = bench.pad(bench.key), phone = bench.pad(nil), both = PadBesideLinks(watch: watch.link, phone: phone.link)
        await both.ask(bench.lift())
        #expect(watch.link.state == .asking && both.state == .none)
        let wrist = try iPhone(near: watch)
        try say(try pulse(128), from: wrist, to: watch)
        #expect(both.state == .helping && both.latest?.beats == 128)
        watch.radio.part(from: wrist)
        #expect(both.state == .lost)
        await both.end(bench.lift())
        #expect(both.state == .none && phone.radio.starts == 0)
    }

    @Test("Nobody is asked for Bluetooth until a Watch holds the key too, and a deleted player's goes")
    func watchKey() throws {
        var kept: [String: SymmetricKey] = [:], handed: [String: SymmetricKey] = [:]
        let made = bench.key
        let keys = NearbyWatchKey(keys: .init(read: { kept[$0] }, make: { kept[$0] = made; return made }, delete: { kept[$0] = nil }),
                                  handed: .init(read: { handed[$0] }, make: { handed[$0] = made; return made }, delete: { handed[$0] = nil }))
        #expect(keys.toHand("one").isEmpty)
        #expect(keys.onPad("one") == nil && kept["one"] != nil)
        let came = try #require(NearbyWatchKey.Handed(keys.toHand("one")))
        #expect(SymmetricKey(data: came.key) == made && came.player == BesideState.mark(of: "one"))
        keys.wasHanded("one")
        #expect(keys.onPad("one") == made && keys.toHand("two").isEmpty)
        keys.delete("one")
        #expect(kept.isEmpty && handed.isEmpty)
    }
}
