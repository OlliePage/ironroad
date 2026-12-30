import Foundation
import Testing
@testable import IronroadCore

/// Resting 55 and maximum 190 are made-up figures, and 25 km/h is a ride's ordinary speed.
private let scale = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 55)
private let constants = ScoringVersion.current.cardio
private let usual = 25 / 3.6

private func speed(_ beats: Double, _ constants: CardioXP.Constants = constants) -> Double {
    HeartRoad.speed(beats: beats, reference: scale, constants: constants, usual: usual)
}

@Suite("How fast a heart goes along the road")
struct HeartRoadTests {
    @Test("It stands at rest, goes at the ordinary speed at 70 per cent, and rises to the very top", arguments: [
        (40.0, 0.0), (55, 0), (82, 0), (88.75, 1.488), (95.5, 2.976), (122.5, 4.960), (149.5, 6.944), (150, 6.981), (155, 7.349),
        (176.5, 8.929), (185, 9.553), (190, 9.921), (200, 9.921),
    ])
    func figures(beats: Double, metresPerSecond: Double) {
        #expect(abs(speed(beats) - metresPerSecond) < 0.001)
    }

    @Test("One beat more is never slower, and never a leap, as it would be over the border of a zone")
    func smooth() {
        for beats in 40..<200 {
            let more = speed(Double(beats + 1)) - speed(Double(beats))
            #expect(more >= 0 && more < 0.23, "at \(beats)")
        }
    }

    @Test("The scale is the climb from rest, whatever scale XP is scored on")
    func ownScale() {
        var other = constants
        other.intensityBasis = .percentOfMaximum
        #expect(speed(150, other) == speed(150))
    }

    @Test("What is no heart rate stands still")
    func nonsense() {
        #expect([Double.nan, .infinity, -1, 0].allSatisfy { speed($0) == 0 })
        let upsideDown = CardioXP.HeartRateReference(maximumHeartRate: 50, restingHeartRate: 60)
        #expect(HeartRoad.speed(beats: 150, reference: upsideDown, constants: constants, usual: usual) == 0)
    }
}

@Suite("The heart rate of a ride, kept")
struct HeartTraceTests {
    private static let start = Date(timeIntervalSince1970: 1_798_000_000)
    private static func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    /// A reading each second but where `beats` has none, and pauses in race time.
    private static func trace(_ seconds: Int, pauses: [(Double, Double)] = [], beats: (Int) -> Double?) -> HeartTrace {
        var clock = ActiveClock(startedAt: start), trace = HeartTrace()
        for pause in pauses {
            clock.pause(at: at(pause.0))
            clock.resume(at: at(pause.1))
        }
        for second in 0...seconds { if let beats = beats(second) { trace.hear(HeartRateReading(beats: beats, at: at(Double(second))), startedAt: start) } }
        trace.follow(clock, until: at(Double(seconds)))
        return trace
    }

    private static func road(_ trace: HeartTrace) -> HeartTrace.Road { trace.road(reference: scale, constants: constants, usual: usual) }

    @Test("Half an hour at one rate, and five beats more is five per cent further")
    func steady() {
        let slower = Self.road(Self.trace(1_800) { _ in 150 }), faster = Self.road(Self.trace(1_800) { _ in 155 })
        #expect(abs(slower.metres - 12_566) < 1 && abs(faster.metres - 13_228) < 1)
        #expect(slower.track.count == 1_800 && slower.track.last == slower.metres)
        #expect(abs(slower.track[0] - 6.981) < 0.001 && abs(slower.track[899] - slower.metres / 2) < 0.001)
        #expect(zip(slower.track, slower.track.dropFirst()).allSatisfy { $0 <= $1 })
    }

    @Test("A pause earns nothing, however fast the heart still is")
    func aPauseEarnsNothing() {
        let road = Self.road(Self.trace(600, pauses: [(300, 420)]) { $0 < 300 ? 170 : max(95, 170 - Double($0 - 300)) })
        #expect(road.track[299] > 0 && road.track[299] == road.track[419])
        #expect(road.track[420] > road.track[419])
        // The pause lasts, as in a race of any kind.
        #expect(road.track.count == 600)
    }

    @Test("A pause that began and ended between two seconds takes only its own part of them")
    func partsOfASecond() {
        let whole = Self.road(Self.trace(10) { _ in 150 }).metres
        let paused = Self.road(Self.trace(10, pauses: [(4.25, 6.75)]) { _ in 150 }).metres
        #expect(abs(paused - whole * 0.75) < 0.001)
    }

    @Test("Where nothing was heard for a while, it went in a straight line")
    func gap() {
        let trace = Self.trace(300) { (100..<220).contains($0) ? nil : $0 < 100 ? 150 : 160 }
        // From the last reading at 99 s to the first at 220 s.
        #expect(abs((trace.beats(at: 159.5) ?? 0) - 155) < 0.001)
        let road = Self.road(trace)
        #expect(abs((road.track[219] - road.track[98]) - 121 * speed(155)) < 0.01)
    }

    @Test("A minute before the first reading and after the last is as they were, and no more")
    func ends() {
        let late = Self.trace(200) { (70...100).contains($0) ? 150 : nil }
        #expect(late.beats(at: 9) == nil && late.beats(at: 10) == 150)
        #expect(late.beats(at: 160) == 150 && late.beats(at: 161) == nil)
        #expect(abs(Self.road(late).metres - 150 * speed(150)) < 0.01)
    }

    @Test("A jump of the heart is in the road at the very seconds of it")
    func fine() {
        let road = Self.road(Self.trace(60) { $0 <= 30 ? 130 : $0 >= 35 ? 160 : 130 + Double($0 - 30) * 6 })
        #expect(abs((road.track[29] - road.track[28]) - speed(130)) < 0.001)
        #expect(abs((road.track[32] - road.track[31]) - speed(145)) < 0.001)
        #expect(abs((road.track[35] - road.track[34]) - speed(160)) < 0.001)
    }

    @Test("Readings that come late, twice or before START")
    func order() {
        var trace = HeartTrace()
        for (second, beats) in [(5.0, 150.0), (1, 140), (3, 145), (3, 199), (-4, 120), (7, 0), (8, .nan)] {
            trace.hear(HeartRateReading(beats: beats, at: Self.at(second)), startedAt: Self.start)
        }
        #expect(trace.readings.map(\.raceSeconds) == [1, 3, 5] && trace.readings.map(\.beats) == [140, 145, 150])
    }

    @Test("How much of it was heard, and whether it can be raced")
    func heard() {
        let all = Self.trace(1_800) { _ in 150 }, most = Self.trace(1_800) { (600..<900).contains($0) ? nil : 150 }
        #expect(all.heard == 1 && all.canBeRaced)
        #expect(abs(most.heard - 0.838) < 0.001 && most.canBeRaced)
        #expect(!Self.trace(1_800) { (600..<1_200).contains($0) ? nil : 150 }.canBeRaced)
        #expect(!Self.trace(299) { _ in 150 }.canBeRaced && Self.trace(300) { _ in 150 }.canBeRaced)
        // Nothing is held against a player for a silence in a pause.
        #expect(Self.trace(1_800, pauses: [(600, 1_200)]) { (600..<1_200).contains($0) ? nil : 150 }.canBeRaced)
        #expect(HeartTrace().heard == 0 && !HeartTrace().canBeRaced && HeartTrace().averageBeats == nil)
        #expect(Self.road(HeartTrace()) == .init(track: [], metres: 0))
    }

    @Test("The average leaves the pauses out")
    func average() {
        let trace = Self.trace(600, pauses: [(300, 400)]) { $0 < 300 ? 140 : $0 <= 400 ? 100 : 160 }
        // 300 s at 140, and 200 s at 160 but for the first second, which climbs to it.
        #expect(abs((trace.averageBeats ?? 0) - 147.9) < 0.01)
    }

    @Test("It is written down and carried on after the app was closed")
    func carriedOn() throws {
        let half = Self.trace(900) { _ in 150 }
        var trace = try JSONDecoder().decode(HeartTrace.self, from: JSONEncoder().encode(half))
        #expect(trace == half)
        for second in 901...1_800 { trace.hear(HeartRateReading(beats: 150, at: Self.at(Double(second))), startedAt: Self.start) }
        trace.follow(ActiveClock(startedAt: Self.start), until: Self.at(1_800))
        #expect(trace == Self.trace(1_800) { _ in 150 })
    }
}
