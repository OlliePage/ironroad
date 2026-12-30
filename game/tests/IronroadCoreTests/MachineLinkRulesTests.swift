import Foundation
import Testing
@testable import IronroadCore

@Suite("Joining a machine, and coming back to it")
struct MachineLinkRulesTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let mine = UUID(), other = UUID()

    /// Where these inputs lead, one second apart, and everything that was asked for on the way.
    private func run(_ inputs: [MachineLinkInput], from state: MachineLinkState = .idle, at seconds: Double = 0)
        -> (state: MachineLinkState, commands: [MachineLinkCommand]) {
        var now = Self.start + seconds, state = state, commands: [MachineLinkCommand] = []
        for input in inputs {
            let next = MachineLinkRules.step(state, input, now: now)
            state = next.0
            commands += next.1
            now += 1
        }
        return (state, commands)
    }

    @Test("Opened, tapped, joined and let go, with nothing joined before the tap")
    func theUsualWay() {
        let opened = run([.open, .ready, .heard(mine), .heard(other), .tick])
        #expect(opened.state == .looking(since: Self.start + 1) && opened.commands == [.startRadio, .look])
        let joined = run([.picked(mine), .linked(mine)], from: opened.state)
        #expect(joined.state == .joined(mine) && joined.commands == [.stopLooking, .join(mine)])
        let left = run([.letGo], from: joined.state)
        #expect(left.state == .idle && left.commands == [.leave(mine)])
        #expect(run([.linked(mine)], from: .idle).commands == [.leave(mine)], "it answered after it was let go")
    }

    @Test("Forty minutes without the machine, and the row goes on from where it was")
    func aDropNeverEndsTheRow() {
        let lost = run([.dropped(mine)], from: .joined(mine))
        #expect(lost.commands == [.rejoin(mine), .lookAgain])
        let waited = run(Array(repeating: MachineLinkInput.tick, count: 2_400) + [.close, .heard(other), .failed(mine, .noAnswer), .picked(other)], from: lost.state, at: 1)
        guard case .reconnecting(mine, _) = waited.state else { Issue.record("gave up: \(waited.state)"); return }
        #expect(Set(waited.commands.map { "\($0)" }) == ["\(MachineLinkCommand.rejoin(mine))"])
        #expect(run([.heard(mine)], from: waited.state).commands == [.join(mine)])
        let back = run([.linked(mine)], from: waited.state, at: 2_500)
        #expect(back.state == .joined(mine) && back.commands == [.stopLooking])
    }

    @Test("One that comes back without its figures is let go of and asked afresh, and the workout is still joined to it")
    func backWithoutItsFigures() {
        let away = MachineLinkState.reconnecting(mine, since: Self.start)
        let failed = run([.failed(mine, .noFigures)], from: away, at: 5)
        #expect(failed.state == .reconnecting(mine, since: Self.start + 5) && failed.commands == [.leave(mine), .lookAgain])
        #expect(run([.tick], from: failed.state, at: 15).commands == [.rejoin(mine)])
    }

    @Test("A tap that is not answered in ten seconds goes back to the list, and so does one that fails")
    func anUnansweredTapGoesBack() {
        let joining = MachineLinkState.joining(mine, since: Self.start)
        #expect(run([.tick], from: joining, at: 9.9).state == joining)
        for (input, seconds) in [(MachineLinkInput.tick, 10.0), (.failed(mine, .noAnswer), 2), (.dropped(mine), 2)] {
            let back = run([input], from: joining, at: seconds)
            #expect(back.state == .looking(since: Self.start + seconds) && back.commands == [.leave(mine), .look])
        }
    }

    @Test("Bluetooth switched off and on again part way finds the same machine")
    func radioOffThenOn() {
        let off = run([.blocked(.bluetoothOff), .tick], from: .joined(mine))
        #expect(off.state == .reconnecting(mine, since: Self.start) && off.commands.isEmpty)
        #expect(run([.ready], from: off.state).commands == [.rejoin(mine), .lookAgain])
        // The app was closed and opened again, and Bluetooth is still off.
        let opened = run([.resume(mine), .blocked(.bluetoothOff), .ready, .linked(mine)])
        #expect(opened.state == .joined(mine) && opened.commands == [.startRadio, .rejoin(mine), .lookAgain, .stopLooking])
    }

    @Test("Each reason for no Bluetooth is told, and the list looks by itself once it can", arguments: [
        MachineBlock.bluetoothOff, .notAllowed, .notSupported
    ])
    func blocked(why: MachineBlock) {
        let list = run([.open, .blocked(why)])
        #expect(list.state == .blocked(why))
        let ready = run([.ready], from: list.state)
        #expect(ready.state == .looking(since: Self.start) && ready.commands == [.look])
        #expect(run([.close], from: list.state).state == .idle)
    }

    @Test("Closing the list stops the looking, and leaves a join under way to finish")
    func closingStopsLooking() {
        let closed = run([.open, .ready, .close])
        #expect(closed.state == .idle && closed.commands == [.startRadio, .look, .stopLooking])
        #expect(run([.close, .linked(mine)], from: .joining(mine, since: Self.start)).state == .joined(mine))
    }
}

@Suite("The machines to choose from")
struct NearbyMachinesTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let near = UUID(), far = UUID()

    @Test("A stronger signal changes the order after two seconds and not before")
    func rowsDoNotJump() {
        var machines = NearbyMachines()
        machines.heard(id: near, name: "Bike", isConcept2: false, signal: -50, at: Self.start)
        machines.heard(id: far, name: "Treadmill", isConcept2: false, signal: -80, at: Self.start)
        #expect(machines.rows(known: [], now: Self.start).map(\.id) == [near, far])
        for _ in 0..<9 { machines.heard(id: far, name: nil, isConcept2: false, signal: -30, at: Self.start + 1) }
        machines.heard(id: near, name: nil, isConcept2: false, signal: 127, at: Self.start + 1)
        #expect(machines.rows(known: [], now: Self.start + 1).map(\.id) == [near, far])
        // One that is new waits at the end.
        let third = UUID()
        machines.heard(id: third, name: nil, isConcept2: false, signal: -20, at: Self.start + 1)
        #expect(machines.rows(known: [], now: Self.start + 1.5).map(\.title) == ["Bike", "Treadmill", "Machine"])
        #expect(machines.rows(known: [], now: Self.start + 2).map(\.id) == [third, far, near])
    }

    @Test("Everything about is heard, and only what says that it is a gym machine, or is called LF, is listed")
    func aNameStartingLFIsListed() {
        #expect(NearbyMachines.belongs(name: "LF 1234", services: []) && NearbyMachines.belongs(name: nil, services: ["180D", "1826"]))
        #expect(NearbyMachines.belongs(name: "PM5 430501610 Row", services: ["ce060000-43e5-11e4-916c-0800200c9a66"]))
        for name in ["Elf lamp", "lf", nil] { #expect(!NearbyMachines.belongs(name: name, services: ["180D"])) }
    }

    @Test("What a machine says it is, by the standard's own bits, and nothing where it says nothing", arguments: [
        ([0x01, 0x01, 0x00], [.running]), ([0x01, 0x20, 0x00], [.cycling]), ([0x00, 0x10, 0x00], [.rowing]), ([0x01, 0x21, 0x00], [.running, .cycling]),
        // A cross trainer and a stair climber: known, and nothing for them here.
        ([0x01, 0x0A, 0x00], []), ([0x01, 0x00, 0x00], nil), ([0x01, 0x00, 0x01], nil), ([0x01, 0x01], nil), ([], nil),
    ] as [([UInt8], Set<MachineKind>?)])
    func whatItSaysItIs(bytes: [UInt8], kinds: Set<MachineKind>?) {
        #expect(NearbyMachines.kinds(called: bytes) == kinds)
    }

    @Test("One across the gym, or of another sort, stays in the list, last, and is not offered")
    func onlyTheNearestIsOffered() {
        var machines = NearbyMachines()
        let climber = UUID()
        machines.heard(id: climber, name: "Climber", isConcept2: false, signal: -40, isOtherSort: true, at: Self.start)
        machines.heard(id: far, name: "New HIIT Display b5cd0a", isConcept2: false, signal: -90, at: Self.start)
        machines.heard(id: near, name: "Bike", isConcept2: false, signal: -60, isOtherSort: false, at: Self.start)
        let rows = machines.rows(known: [], now: Self.start)
        #expect(rows.map(\.id) == [near, far, climber] && rows.map(\.doubt) == [nil, .isFar, .isOtherSort])
        let remembered = machines.rows(known: [far, climber], now: Self.start + 2)
        #expect(remembered.map(\.id) == [near, far, climber])
        #expect(remembered.map(\.isKnown) == [false, true, true])
        #expect(remembered.filter { $0.doubt == nil }.map(\.id) == [near])
    }

    @Test("One at the edge stays what it was, and one whose signal is not known is offered")
    func theEdgeDoesNotFlicker() {
        var machines = NearbyMachines()
        func doubt(_ signal: Int) -> NearbyMachines.Doubt? {
            // Often enough for the smoothed signal to be this one.
            for _ in 0..<40 { machines.heard(id: near, name: nil, isConcept2: false, signal: signal, at: Self.start) }
            return machines.rows(known: [], now: Self.start).first?.doubt
        }
        #expect(doubt(127) == nil)
        #expect(doubt(-79) == .isFar && doubt(-70) == nil && doubt(-79) == nil && doubt(-88) == .isFar && doubt(-79) == .isFar)
    }

    @Test("One strong moment does not put a machine first")
    func signalsAreSmoothed() {
        var machines = NearbyMachines()
        machines.heard(id: near, name: nil, isConcept2: false, signal: -60, at: Self.start)
        machines.heard(id: far, name: nil, isConcept2: false, signal: -80, at: Self.start)
        // 0.3 of −30 and 0.7 of −80 are −65.
        machines.heard(id: far, name: nil, isConcept2: false, signal: -30, at: Self.start)
        #expect(machines.rows(known: [], now: Self.start).map(\.id) == [near, far])
    }

    @Test("A nearby machine used before comes first, and any that falls silent goes")
    func knownFirst() {
        var machines = NearbyMachines()
        machines.heard(id: near, name: "PM5 430501610 Row", isConcept2: false, signal: -40, at: Self.start)
        machines.heard(id: far, name: "  A very long name for a gym machine ", isConcept2: false, signal: -70, at: Self.start + 1)
        #expect(machines.rows(known: [far], now: Self.start + 1) == [
            .init(id: far, title: "A very long name for a g", digits: nil, isKnown: true),
            .init(id: near, title: "Concept2", digits: "1610", isKnown: false),
        ])
        #expect(machines.rows(known: [far], now: Self.start + 6).map(\.id) == [far])
        #expect(machines.rows(known: [far], now: Self.start + 7).isEmpty)
    }
}

@Suite("What a machine sent, for the trial record")
struct MachineRawLogTests {
    private func line(_ data: Data?) throws -> String { String(decoding: try #require(data), as: UTF8.self) }

    private func general(metres: Int, state: UInt8 = 1) -> MachinePacket {
        var message = [UInt8](repeating: 0, count: 19)
        (message[3], message[8]) = (UInt8(metres * 10), state)
        return MachinePacket(from: .pm5General, bytes: message)
    }

    @Test("Heart rate is blanked in both formats, and where it cannot be found nothing after it is kept")
    func heartRateIsBlanked() throws {
        var log = MachineRawLog()
        let concept2 = MachinePacket(from: .pm5Status1, bytes: hexBytes("50 46 00 EE 0F 16 8D 16 30 F7 30 00 00 00 00 00 00"))
        #expect(try line(log.line(concept2, at: 12.25)) == #"{"t":12.25,"c":"pm5Status1","h":"504600ee0f16ff1630f730000000000000"}"# + "\n")
        func common(_ hex: String, _ from: MachineCharacteristic = .rowerData) -> [UInt8] {
            MachineRawLog.withoutHeart(MachinePacket(from: from, bytes: hexBytes(hex)))
        }
        let whole = FitnessMachineParserTests.whole
        #expect(common(whole) == hexBytes(whole.replacing("71", with: "00")))
        #expect(common(whole.replacing("7B 00", with: "7B")) == hexBytes(whole.replacing("7B 00 71", with: "7B 00")))
        // Two bytes short: the heart rate may be any of the last three.
        #expect(common("FF 0A 3A 8C 00 00 6F 00 6F 00 FE 00 FB 00 7B 71 1F") == hexBytes("FF 0A 3A 8C 00 00 6F 00 6F 00 FE 00 FB 00"))
        #expect(common(FitnessMachineParserTests.strokes) == hexBytes(FitnessMachineParserTests.strokes))
        let treadmill = FitnessMachineParserTests.treadmill, bike = FitnessMachineParserTests.bike
        #expect(common(treadmill, .treadmillData) == hexBytes(treadmill.replacing("96", with: "00")))
        #expect(common(bike, .bikeData) == hexBytes(bike.replacing("94", with: "00")))
        // How wide a treadmill's pace is nobody can say, so neither can where the heart rate after it is.
        #expect(common(treadmill.replacing("0C 05", with: "2C 05"), .treadmillData) == hexBytes("2C 05 B0 04 29 09 00 0F 00 09 00"))
    }

    @Test("One of each kind a second, and every one where the machine stops, starts or begins again")
    func whatIsKept() {
        var log = MachineRawLog()
        #expect(log.line(general(metres: 10), at: 0) != nil)
        #expect(log.line(general(metres: 11), at: 0.5) == nil)
        #expect(log.line(MachinePacket(from: .pm5Status2, bytes: [1]), at: 0.5) != nil, "another kind, and one that cannot be read")
        #expect(log.line(general(metres: 12), at: 1) != nil)
        #expect(log.line(general(metres: 12, state: 3), at: 1.25) != nil)
        #expect(log.line(general(metres: 12, state: 3), at: 1.5) == nil)
        #expect(log.line(general(metres: 0, state: 3), at: 1.75) != nil)
    }

    @Test("A workout's file never passes its size, also when the app was opened again part way")
    func theCapHolds() throws {
        var log = MachineRawLog()
        let first = log.line(general(metres: 0), at: 0)
        let size = try #require(first).count
        var full = MachineRawLog(bytes: MachineRawLog.mostBytes - size)
        #expect(full.line(general(metres: 0), at: 0) != nil)
        #expect(full.line(general(metres: 1), at: 1) == nil)
        var over = MachineRawLog(bytes: MachineRawLog.mostBytes - size + 1)
        #expect(over.line(general(metres: 0), at: 0) == nil)
    }
}
