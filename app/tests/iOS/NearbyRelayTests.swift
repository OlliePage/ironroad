import CoreBluetooth
import CryptoKit
import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// The iPhone passes its Watch's reading to the player's own iPad, and to nobody else.
@Suite("The Watch's heart rate, passed on by the iPhone")
@MainActor
struct NearbyRelayTests {
    private let bench = NearbyBench()

    @Test("Another person's iPad in the same room reads nothing, and starts nothing")
    func anotherIPadReadsNothing() async {
        let own = await bench.helped()
        let theirKey = SymmetricKey(size: .bits256), stranger = bench.pad(theirKey)
        await stranger.link.ask(bench.lift("their-lift", startedAt: bench.now + 5))
        stranger.radio.meet(bench.iPhone)
        let greeting = bench.iPhone.sent[stranger.radio.id] ?? []
        bench.watch.say(142, at: bench.now)
        await bench.until { own.link.latest != nil }
        await bench.rest()

        #expect(own.link.latest?.beats == 142)
        #expect(stranger.link.latest == nil && stranger.link.state == .asking)
        #expect(bench.watch.asked.map(\.workoutID) == ["a-lift"])
        // The reading was never even sent to it, and what it might catch from the air it cannot open.
        #expect(bench.iPhone.sent[stranger.radio.id] == greeting)
        var listener = NearbyParcel.Joiner(key: theirKey), read: [Data] = []
        for piece in bench.iPhone.sent.values.joined() { if let message = listener.take(piece, now: bench.now) { read.append(message) } }
        #expect(read.isEmpty)
        // Nor does their iPad say anything of theirs to this iPhone, or stay with it.
        bench.now += 6
        stranger.link.tick()
        #expect(stranger.radio.sent.isEmpty && !stranger.radio.knows(bench.iPhone))
    }

    @Test("This iPhone's own workout refuses the iPad, and one that starts lets it go")
    func ownWorkoutFirst() async {
        bench.own.isOn = true
        let pad = bench.pad(bench.key)
        await pad.link.ask(bench.lift())
        pad.radio.meet(bench.iPhone)
        await bench.rest()
        #expect(bench.watch.asked.isEmpty)

        bench.own.isOn = false
        bench.now += 2
        await pad.link.send(bench.lift(records: 1))
        await bench.until { !bench.watch.asked.isEmpty }
        #expect(bench.watch.asked.map(\.records) == [1])

        bench.own.isOn = true
        await bench.until { !bench.watch.ended.isEmpty }
        #expect(bench.watch.ended.map(\.workoutID) == ["a-lift"] && bench.watch.ended.allSatisfy(\.ended))
        bench.watch.say(150, at: bench.now)
        await bench.rest()
        #expect(pad.link.latest == nil)
    }

    @Test("What the iPad says reaches the Watch, its end lets the Watch go, and a late word begins nothing")
    func theWholeWay() async {
        let pad = await bench.helped()
        let rest = BesideState.Rest(startedAt: bench.now, endsAt: bench.now + 90)
        bench.now += 2
        await pad.link.send(bench.lift(rest: rest))
        await bench.until { !bench.watch.sent.isEmpty }
        #expect(bench.watch.sent.last?.rest == rest)

        let late = pad.radio.sent[bench.iPhone.id] ?? []
        await pad.link.end(bench.lift())
        await bench.until { !bench.watch.ended.isEmpty }
        #expect(bench.watch.ended.count == 1 && bench.watch.ended.last?.ended == true && !pad.radio.isOn)

        // Somebody has recorded it, and plays it back at once.
        let copy = ScriptedRadio()
        copy.start { _ in }
        copy.meet(bench.iPhone)
        copy.send(late, to: bench.iPhone.id)
        await bench.rest()
        #expect(bench.watch.asked.count == 1)
    }

    @Test("An iPad that says nothing for fifteen minutes is let go, and not a moment sooner")
    func silence() async {
        _ = await bench.helped()
        bench.now += 899
        bench.relay.tick()
        await bench.rest()
        #expect(bench.watch.ended.isEmpty)
        bench.now += 1
        bench.relay.tick()
        await bench.until { !bench.watch.ended.isEmpty }
        #expect(bench.watch.ended.count == 1)
    }

    @Test("With the key gone, turned off on another device or with a deleted account, the Watch is let go and no iPad is answered")
    func keyGone() async {
        let pad = await bench.helped()
        bench.hasKey = false
        bench.relay.tick()
        await bench.until { !bench.watch.ended.isEmpty }
        #expect(bench.watch.ended.map(\.workoutID) == ["a-lift"])
        bench.now += 2
        await pad.link.send(bench.lift(records: 1))
        await bench.rest()
        #expect(bench.watch.asked.count == 1)
    }

    @Test("An iPad out of reach keeps the Watch for two minutes, and is helped again when it is back")
    func outOfReach() async {
        let pad = await bench.helped()
        pad.radio.part(from: bench.iPhone)
        bench.now += 119
        bench.relay.tick()
        await bench.rest()
        #expect(bench.watch.ended.isEmpty)
        bench.now += 1
        bench.relay.tick()
        await bench.until { !bench.watch.ended.isEmpty }
        #expect(bench.watch.ended.map(\.workoutID) == ["a-lift"])

        pad.radio.meet(bench.iPhone)
        await bench.until { bench.watch.asked.count == 2 }
        #expect(bench.watch.asked.map(\.workoutID) == ["a-lift", "a-lift"])
    }
}

/// "Heart rate on your iPad" in the iPhone's Settings.
@Suite("The switch for the iPad's heart rate")
@MainActor
struct NearbyHeartTests {
    @MainActor
    private final class Room {
        var player = "one", isOffered = true
        var kept: [String: SymmetricKey] = [:]
        var bluetooth = CBManagerAuthorization.notDetermined
        let defaults = UserDefaults(suiteName: "nearby-heart-\(UUID().uuidString)")!

        /// The app opened on this iPhone.
        func open() -> (NearbyHeart, ScriptedRadio) {
            let radio = ScriptedRadio()
            let keys = NearbyKeys(read: { [unowned self] in kept[$0] }, make: { [unowned self] in
                kept[$0] = kept[$0] ?? SymmetricKey(size: .bits256)
                return kept[$0]
            }, delete: { [unowned self] in kept[$0] = nil })
            let services = NearbyHeart.Services(player: { [unowned self] in player }, partIsOn: { [unowned self] in isOffered },
                                                hasWatch: { true }, hasOwnWorkout: { false }, keys: keys,
                                                bluetooth: { [unowned self] in bluetooth }, defaults: defaults)
            return (NearbyHeart(services, watch: ScriptedBesideLink(), radio: radio), radio)
        }
    }

    /// A rowing machine asks for Bluetooth too, and a yes to that is no yes to this.
    @Test("Bluetooth is touched only once it is turned on, and after that from launch", arguments: [CBManagerAuthorization.notDetermined, .allowedAlways])
    func onlyWhenTurnedOn(bluetooth: CBManagerAuthorization) {
        let room = Room()
        room.bluetooth = bluetooth
        let (heart, radio) = room.open()
        heart.follow()
        #expect(NearbyHeart.isShown && !heart.isOn && radio.starts == 0 && room.kept.isEmpty)
        heart.turn(true)
        // iOS is still asking, and the app comes to the front as it does.
        heart.follow()
        #expect(heart.isOn && radio.isOn && room.kept.count == 1)

        room.bluetooth = .allowedAlways
        let (again, second) = room.open()
        #expect(again.isOn && second.isOn)
        again.turn(false)
        #expect(!again.isOn && !second.isOn && room.kept.isEmpty)
    }

    @Test("It is off for another player, on an iPhone never asked, with the key gone, and while the server has it off")
    func offAgain() {
        let room = Room()
        room.bluetooth = .allowedAlways
        let (heart, radio) = room.open()
        heart.turn(true)
        room.player = "two"
        heart.follow()
        #expect(!heart.isOn && !radio.isOn)
        room.player = "one"
        heart.follow()
        #expect(heart.isOn && radio.isOn)

        // The switch came to a new iPhone with a backup.
        room.bluetooth = .notDetermined
        let (moved, silent) = room.open()
        #expect(!moved.isOn && silent.starts == 0)

        room.isOffered = false
        heart.follow()
        #expect(!heart.isOffered && !radio.isOn)
        room.isOffered = true
        room.bluetooth = .denied
        heart.follow()
        #expect(heart.isOn && heart.isRefused)
        room.kept = [:]
        heart.follow()
        #expect(!heart.isOn && !heart.isRefused && !heart.hasFailed, "off, and no fault")
    }
}
