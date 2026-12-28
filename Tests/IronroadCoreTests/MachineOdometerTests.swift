import Foundation
import Testing
@testable import IronroadCore

@Suite("A workout's own distance from a machine's running total")
struct MachineOdometerTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// So many metres at so many seconds after the start.
    private static func moving(_ metres: Double?, machine seconds: Double? = nil) -> MachineReading {
        MachineReading(phase: .moving, metres: metres, machineSeconds: seconds)
    }

    /// A workout joined to a machine that has 1,000 m on it, rowed in the last four minutes, and the player says that they are theirs.
    private static func joined(kind: MachineKind = .rowing, notBefore: Date? = nil) -> MachineOdometer {
        var total = MachineOdometer(kind: kind, isOurs: true, notBefore: notBefore)
        total.take(moving(1_000, machine: 240), at: start)
        return total
    }

    @Test("A real piece of three intervals counts what was rowed, and not what was on the monitor", arguments: [
        (MachineCharacteristic.pm5General, 503.0, [250, 249.8, 253.2]), (.rowerData, 502, [250, 249, 253])
    ])
    func theRecordedPiece(from: MachineCharacteristic, metres: Double, resets: [Double]) throws {
        var total = MachineOdometer(kind: .rowing), now = Self.start, clock = 0.0
        for (_, reading) in try MachineRecording().readings(from) {
            // The monitor's own clock, and half a second a message where it stands still or begins again.
            if let seconds = reading.machineSeconds {
                now += seconds > clock ? seconds - clock : 0.5
                clock = seconds
            }
            total.take(reading, at: now)
        }
        #expect(abs(total.metres - metres) < 1e-6 && total.backdateSeconds == 0)
        #expect(total.events == [.leftover(250)] + resets.map { MachineOdometer.Event.reset(at: $0) })
    }

    @Test("The last person's 2,000 m are not ours, whether the monitor starts again or counts on")
    func leftoverIsNotOurs() {
        var total = MachineOdometer(kind: .rowing)
        for (second, reading) in [MachineReading(phase: .finished, metres: 2_000, machineSeconds: 480), Self.moving(0), Self.moving(4),
                                  Self.moving(9)].enumerated() {
            total.take(reading, at: Self.start + Double(second))
        }
        #expect(total.metres == 9 && total.backdateSeconds == 0)
        #expect(total.events == [.leftover(2_000), .reset(at: 2_000)])
    }

    @Test("A figure that stood still and then climbs counts only the climb")
    func leftoverThatClimbs() {
        var total = MachineOdometer(kind: .rowing)
        total.take(MachineReading(phase: .ready, metres: 500), at: Self.start)
        total.take(Self.moving(510), at: Self.start + 1)
        #expect(total.metres == 10)
    }

    /// It says that it is under way, its clock may run on, and it climbs at the next person's first stroke.
    @Test("A piece somebody left unfinished is not ours, though it still says that it moves", arguments: [0.0, 5, 9])
    func anUnfinishedPieceIsNotOurs(secondsAlready: Double) {
        var total = MachineOdometer(kind: .rowing, secondsAlready: secondsAlready)
        for (second, metres) in [800.0, 803, 807].enumerated() {
            total.take(Self.moving(metres, machine: 400 + Double(second)), at: Self.start + Double(second))
        }
        #expect(total.metres == 7 && total.backdateSeconds == 0 && total.events == [.leftover(800)])
    }

    @Test("What was rowed since START, before the machine answered, is ours")
    func begunAfterStart() {
        var total = MachineOdometer(kind: .rowing, secondsAlready: 6)
        total.take(Self.moving(15, machine: 5), at: Self.start)
        #expect(total.metres == 15 && total.backdateSeconds == 0)
    }

    @Test("Joined part way, and the player says it is theirs: the whole piece counts, and began when the machine says")
    func joinedPartWay() {
        let total = Self.joined()
        #expect(total.metres == 1_000 && total.backdateSeconds == 240 && total.events == [.adopted(1_000)])
        var late = MachineOdometer(kind: .rowing, secondsAlready: 100, isOurs: true)
        late.take(Self.moving(1_000, machine: 240), at: Self.start)
        #expect(late.metres == 1_000 && late.backdateSeconds == 140)
    }

    @Test("A first figure nobody could have rowed, or left running for hours, is not ours, whatever the player says", arguments: [
        (1_000.0, 100.0 as Double?), (9_000, 3 * 3_600 + 1), (1_000, nil)
    ])
    func notBelieved(metres: Double, seconds: Double?) {
        var total = MachineOdometer(kind: .rowing, isOurs: true)
        total.take(Self.moving(metres, machine: seconds), at: Self.start)
        #expect(total.metres == 0 && total.events == [.leftover(metres)])
    }

    @Test("After twenty minutes out of reach, a row that went on is ours, and what may be somebody else's waits to be asked about", arguments: [
        (4_600.0, 1_320.0, 4_600.0, 0.0), (1_600, 400, 1_000, 600), (900, 230, 1_000, 900)
    ])
    func outOfReach(metres: Double, machine: Double, counted: Double, held: Double) {
        var total = Self.joined()
        total.take(Self.moving(metres, machine: machine), at: Self.start + 1_200)
        #expect(total.metres == counted && total.held == held && total.isInDoubt == (held > 0))
        total.take(Self.moving(metres + 5, machine: machine + 1), at: Self.start + 1_201)
        #expect(total.metres + total.held == counted + held + 5)
    }

    // MARK: - A player who walks away still joined

    /// The machine as it stands, once a second.
    private static func stand(_ total: inout MachineOdometer, _ reading: MachineReading, _ seconds: Range<Int>) {
        for second in seconds { total.take(reading, at: start + Double(second)) }
    }

    /// Twelve metres in three seconds, on a piece that goes on or on a new one.
    private static func rowOn(_ total: inout MachineOdometer, from metres: Double, _ machine: Double, at second: Int) {
        for step in 1...3 { total.take(moving(metres + Double(4 * step), machine: machine + Double(step)), at: start + Double(second + step - 1)) }
    }

    @Test("Within five minutes whoever goes on is the player, and after them it waits for their word",
          arguments: [290, 310], [MachinePhase.finished, .moving])
    func fiveMinutesAlone(seconds: Int, phase: MachinePhase) {
        var total = Self.joined()
        Self.stand(&total, MachineReading(phase: phase, metres: 1_000, machineSeconds: 240), 1..<seconds)
        let isNew = phase == .finished
        Self.rowOn(&total, from: isNew ? 0 : 1_000, isNew ? 0 : 240, at: seconds)
        #expect(total.metres == (seconds > 300 ? 1_000 : 1_012) && total.held == (seconds > 300 ? 12 : 0))
    }

    @Test("A press says that the player is there")
    func aPressIsThePlayer() {
        var total = Self.joined()
        let over = MachineReading(phase: .finished, metres: 1_000, machineSeconds: 240)
        Self.stand(&total, over, 1..<200)
        total.press(at: Self.start + 200)
        Self.stand(&total, over, 200..<400)
        Self.rowOn(&total, from: 0, 0, at: 400)
        #expect(total.metres == 1_012 && total.held == 0)
    }

    /// The machine begins again from 0 at each of them, and says that it is still the same piece.
    @Test("Forty minutes of the monitor's own intervals never ask")
    func itsOwnIntervals() {
        var total = MachineOdometer(kind: .rowing)
        for second in 0..<2_400 {
            let part = second % 240, isResting = part >= 180
            total.take(MachineReading(phase: isResting ? .resting : .moving, metres: Double(min(part, 180) * 4), machineSeconds: Double(part)),
                       at: Self.start + Double(second))
        }
        #expect(!total.isInDoubt && total.held == 0 && total.metres > 7_000)
    }

    @Test("Theirs, it all counts and goes on; not theirs, nothing does until they are back", arguments: [true, false])
    func theAnswer(isOurs: Bool) {
        var total = Self.joined()
        Self.stand(&total, Self.moving(1_000, machine: 240), 1..<400)
        Self.rowOn(&total, from: 1_000, 240, at: 400)
        total.settle(isOurs: isOurs, at: Self.start + 403)
        total.take(Self.moving(1_020, machine: 245), at: Self.start + 405)
        #expect(total.metres == (isOurs ? 1_020 : 1_000) && total.held == 0 && !total.isInDoubt)
        guard !isOurs else { return }
        total.press(at: Self.start + 406)
        total.setAside(false)
        total.take(Self.moving(1_024, machine: 246), at: Self.start + 407)
        #expect(total.metres == 1_004)
    }

    @Test("A bike that tells only its watts is asked about too")
    func aBikeWithNoTotal() {
        var total = MachineOdometer(kind: .cycling)
        let ridden = MachineReading(metresPerSecond: 0, cadence: 90, watts: 200), still = MachineReading(metresPerSecond: 0, cadence: 0, watts: 0)
        Self.stand(&total, ridden, 0..<20)
        #expect(total.hasNoTotal && !total.isInDoubt)
        Self.stand(&total, still, 20..<340)
        #expect(!total.isInDoubt)
        total.take(ridden, at: Self.start + 340)
        #expect(total.isInDoubt && total.held == 0)
    }

    @Test("The player is asked only about a piece under way that could be theirs and was not saved before")
    func whatIsAsked() {
        func asked(_ reading: MachineReading, notBefore: Date? = nil, counted: MachineFigures? = nil) -> Double? {
            MachineOdometer.underWay(reading, kind: .rowing, now: Self.start, notBefore: notBefore, counted: counted)?.metres
        }
        let piece = Self.moving(1_000, machine: 240)
        #expect(asked(piece) == 1_000)
        #expect(asked(Self.moving(4, machine: 3)) == nil)
        #expect(asked(MachineReading(phase: .finished, metres: 2_000, machineSeconds: 480)) == nil)
        #expect(asked(piece, notBefore: Self.start - 60) == nil)
        // The monitor's clock can stand still while nobody rows, so the end of the last workout alone does not tell.
        #expect(asked(piece, counted: MachineFigures(metres: 990, seconds: 238)) == nil)
        #expect(asked(piece, counted: MachineFigures(metres: 5_000, seconds: 1_360)) == 1_000)
    }

    @Test("A piece whose first part was saved with the last workout is not taken again")
    func aSavedPieceIsNotTakenAgain() {
        var total = Self.joined(notBefore: Self.start - 60)
        total.take(Self.moving(1_010, machine: 242), at: Self.start + 2)
        #expect(total.metres == 10 && total.backdateSeconds == 0)
        #expect(Self.joined(notBefore: Self.start - 240).metres == 1_000)
    }

    @Test("After a minute of silence the missed metres count")
    func aGapCountsWhatWasMissed() {
        var total = Self.joined()
        total.take(Self.moving(1_190, machine: 300), at: Self.start + 60)
        #expect(total.metres == 1_190)
    }

    @Test("A rise nobody could have rowed never counts, and counting goes on from there")
    func aJumpNeverCounts() {
        var total = Self.joined()
        total.take(Self.moving(9_000), at: Self.start + 1)
        total.take(Self.moving(9_004), at: Self.start + 2)
        #expect(total.metres == 1_004 && total.events.last == .jump(8_000))
    }

    @Test("A wild figure put right by the next does not count the whole row twice")
    func aWildReadingPutRight() {
        var total = Self.joined()
        for (second, metres) in [9_000.0, 1_005, 1_010].enumerated() { total.take(Self.moving(metres), at: Self.start + Double(second + 1)) }
        #expect(total.metres == 1_005)
    }

    @Test("A treadmill that moves in steps of a hundredth of a mile is counted, and a small fall is held")
    func aFigureThatMovesInSteps() {
        var total = MachineOdometer(kind: .running, isOurs: true)
        for half in 0...10 { total.take(Self.moving(1_000, machine: 360), at: Self.start + Double(half) / 2) }
        total.take(Self.moving(1_016), at: Self.start + 5.5)
        #expect(total.metres == 1_016 && total.events == [.adopted(1_000)])
        for metres in [1_014.0, 1_016, 1_017] { total.take(Self.moving(metres), at: Self.start + 6) }
        #expect(total.metres == 1_017)
    }

    @Test("What the belt counts while the player is paused is not theirs")
    func theBeltRunsOnWhilePaused() {
        var total = Self.joined(kind: .running)
        total.setAside(true)
        for second in 1...20 { total.take(Self.moving(1_000 + Double(second) * 4), at: Self.start + Double(second)) }
        #expect(total.metres == 1_000)
        total.setAside(false)
        total.take(Self.moving(1_090), at: Self.start + 23)
        #expect(total.metres == 1_010 && total.events == [.adopted(1_000)])
        // Stopped at the console while it is set aside, it begins again from 0 and nothing is counted twice.
        total.setAside(true)
        total.take(Self.moving(4), at: Self.start + 30)
        total.setAside(false)
        total.take(Self.moving(10), at: Self.start + 32)
        #expect(total.metres == 1_016 && total.events.last == .reset(at: 1_090))
    }

    @Test("A total that moves a hundred metres at a time is counted, and a bike begun again at its console goes on")
    func bigStepsAndAReset() {
        var belt = Self.joined(kind: .running)
        for second in 1...35 { belt.take(Self.moving(1_000), at: Self.start + Double(second)) }
        #expect(belt.metres == 1_000)
        belt.take(Self.moving(1_100), at: Self.start + 36)
        #expect(belt.metres == 1_100 && belt.events == [.adopted(1_000)])

        var bike = Self.joined(kind: .cycling)
        bike.take(MachineReading(metres: 0, metresPerSecond: 0), at: Self.start + 60)
        bike.take(Self.moving(18), at: Self.start + 62)
        #expect(bike.metres == 1_018 && bike.events.last == .reset(at: 1_000))
    }

    @Test("Three seconds of silence is stale, and five of movement with no total is a machine that shares none")
    func staleAfterThreeSeconds() {
        var total = Self.joined()
        #expect(!total.isStale(at: Self.start + 2.9) && total.isStale(at: Self.start + 3))
        #expect(!total.sharesNoDistance(at: Self.start + 60))

        total = MachineOdometer(kind: .rowing)
        #expect(total.isStale(at: Self.start))
        for second in 0...5 {
            #expect(!total.sharesNoDistance(at: Self.start + Double(second)))
            total.take(MachineReading(metresPerSecond: 3), at: Self.start + Double(second))
            // A message with no speed in it says nothing about moving.
            total.take(MachineReading(cadence: 24), at: Self.start + Double(second))
        }
        #expect(total.sharesNoDistance(at: Self.start + 5) && total.metres == 0)
        total.take(MachineReading(metres: 0, metresPerSecond: 3), at: Self.start + 6)
        #expect(!total.sharesNoDistance(at: Self.start + 6))
    }

    @Test("Closed and opened again part way, it ends on the same total")
    func survivesTheDisk() throws {
        var total = Self.joined(), copy = try JSONDecoder().decode(MachineOdometer.self, from: JSONEncoder().encode(total))
        #expect(copy == total)
        for (second, metres) in [1_004.0, 0, 3, 9_000, 9_002].enumerated() {
            total.take(Self.moving(metres), at: Self.start + Double(second + 1))
            copy.take(Self.moving(metres), at: Self.start + Double(second + 1))
            copy = try JSONDecoder().decode(MachineOdometer.self, from: JSONEncoder().encode(copy))
        }
        #expect(copy == total && copy.metres == 1_009 && copy.events.count == 3)
    }
}
