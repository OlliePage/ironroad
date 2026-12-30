import Foundation
import Testing
@testable import IronroadCore

@Suite("A ride's watts")
struct PowerAverageTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// So many watts a second, for so many seconds each, one after the other.
    private static func ride(_ stretches: [(watts: Double, seconds: Int, paused: Bool)]) -> PowerAverage {
        var power = PowerAverage(), second = 0
        for stretch in stretches {
            for _ in 0..<stretch.seconds {
                power.take(MachineReading(watts: stretch.watts), at: start + Double(second), paused: stretch.paused)
                second += 1
            }
        }
        // The last one held until this.
        power.take(MachineReading(watts: 0), at: start + Double(second), paused: true)
        return power
    }

    private static func piece(_ watts: Double, seconds: Double) -> MachineReading {
        MachineReading(kind: .cycling, phase: .moving, machineSeconds: seconds, averageWatts: watts)
    }

    private func isNear(_ one: Double?, _ other: Double) -> Bool { one.map { abs($0 - other) < 1e-6 } ?? false }

    @Test("Each figure counts for as long as it held, and coasting counts")
    func byTime() {
        #expect(isNear(Self.ride([(100, 60, false), (200, 30, false)]).averageWatts, 400.0 / 3))
        #expect(isNear(Self.ride([(200, 60, false), (0, 60, false)]).averageWatts, 100))
    }

    @Test("A bike that says 0 from start to end has measured nothing")
    func alwaysZeroIsNotMeasured() {
        #expect(Self.ride([(0, 600, false)]).averageWatts == nil && PowerAverage().averageWatts == nil)
        #expect(Self.ride([(0, 600, false)]).samples(to: Self.start + 600).isEmpty)
    }

    @Test("Pedalling on while paused changes nothing")
    func aPauseDoesNotCount() {
        #expect(isNear(Self.ride([(150, 60, false), (250, 60, true), (150, 60, false)]).averageWatts, 150))
    }

    @Test("After three seconds without a word nobody knows the watts")
    func silence() {
        var power = PowerAverage()
        for second in 0..<57 { power.take(MachineReading(watts: 100), at: Self.start + Double(second), paused: false) }
        power.take(MachineReading(watts: 200), at: Self.start + 57, paused: false)
        power.take(MachineReading(watts: 100), at: Self.start + 87, paused: false)
        #expect(isNear(power.averageWatts, 105))
    }

    @Test("Concept2's average of each piece counts by the piece's length, and what the last person left not at all")
    func concept2() {
        var power = PowerAverage()
        power.take(Self.piece(0, seconds: 0), at: Self.start, paused: false)
        power.take(Self.piece(201, seconds: 600), at: Self.start + 600, paused: false)
        power.take(Self.piece(150, seconds: 1), at: Self.start + 602, paused: false)
        power.take(Self.piece(150, seconds: 300), at: Self.start + 901, paused: false)
        #expect(isNear(power.averageWatts, 184))

        // One left unfinished still says that it is under way.
        var after = PowerAverage()
        after.take(Self.piece(320, seconds: 900), at: Self.start, paused: false)
        #expect(after.averageWatts == nil)
        after.take(Self.piece(180, seconds: 5), at: Self.start + 9, paused: false)
        after.take(Self.piece(180, seconds: 60), at: Self.start + 64, paused: false)
        #expect(isNear(after.averageWatts, 180))
        #expect(after.samples(to: Self.start + 70).allSatisfy { isNear($0.watts, 180) })
    }

    @Test("Where a machine sends both, the watts of the moment are used")
    func both() {
        var power = PowerAverage()
        for second in 0...20 { power.take(MachineReading(machineSeconds: Double(second), watts: 100, averageWatts: 300), at: Self.start + Double(second), paused: false) }
        power.take(MachineReading(machineSeconds: 21, averageWatts: 300), at: Self.start + 21, paused: false)
        #expect(isNear(power.averageWatts, 100))
    }

    @Test("Closed and opened again part way it carries on, and Health gets ten seconds at a time")
    func theDiskAndHealth() throws {
        var power = PowerAverage()
        for second in 0...24 {
            power.take(MachineReading(watts: second < 10 ? 100 : 200), at: Self.start + Double(second), paused: false)
            power = try JSONDecoder().decode(PowerAverage.self, from: JSONEncoder().encode(power))
        }
        let expectedWatts = Double(10 * 100 + 14 * 200) / 24
        #expect(isNear(power.averageWatts, expectedWatts))
        let samples = power.samples(to: Self.start + 24)
        #expect(samples.map { $0.watts } == [100, 200, 200])
        #expect(samples.map { $0.end } == [10.0, 20, 24].map { Self.start + $0 })
    }
}
