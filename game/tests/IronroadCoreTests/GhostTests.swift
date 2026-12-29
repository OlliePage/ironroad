import Foundation
import Testing
@testable import IronroadCore

@Suite("A ghost runs the run as it was run")
struct GhostTests {
    private static func ghost(_ kind: GhostKind = .lastTime, track: [Double] = [], seconds: Double, metres: Double,
                              joined: Ghost.Join? = nil) -> Ghost {
        Ghost(kind: kind, name: "Last time", track: track, raceSeconds: seconds, distanceMetres: metres, headStartMetres: 9, joined: joined)
    }

    /// Ten seconds at each of these speeds, in metres a second.
    private static func run(_ speeds: [Double]) -> Ghost {
        var gone = 0.0
        let track = speeds.map { gone += $0 * 10; return gone }
        return ghost(track: track, seconds: Double(speeds.count) * 10, metres: gone)
    }

    private static func speeds(_ parts: (Int, Double)...) -> [Double] { parts.flatMap { Array(repeating: $0.1, count: $0.0) } }

    @Test("A sprint, a slow start and a fast finish are where they were", arguments: [
        // All 1,800 m in 600 s. An even pace would have each at 900 m half way.
        (speeds((12, 5), (48, 2.5)), 120.0, 600.0, 1_050.0),
        (speeds((24, 2.5), (12, 5), (24, 2.5)), 360, 1_200, 900),
        (speeds((30, 2), (30, 4)), 450, 1_200, 600),
    ])
    func uneven(speeds: [Double], at seconds: Double, metres: Double, halfWay: Double) {
        let ghost = Self.run(speeds)
        #expect(ghost.distanceMetres == 1_800 && ghost.raceSeconds == 600)
        #expect(ghost.metres(atRaceSeconds: seconds, you: 0) == metres)
        #expect(ghost.metres(atRaceSeconds: 300, you: 0) == halfWay)
        #expect(ghost.metres(atRaceSeconds: 600, you: 0) == 1_800)
    }

    @Test("Where the run was paused, the ghost stands, and then goes on")
    func pause() {
        let ghost = Self.run(Self.speeds((30, 3), (12, 0), (30, 3)))
        #expect([300, 301, 360, 420].map { ghost.metres(atRaceSeconds: $0, you: 0) } == [900, 900, 900, 900])
        #expect(ghost.metres(atRaceSeconds: 430, you: 0) == 930 && ghost.metres(atRaceSeconds: 720, you: 0) == 1_800)
        #expect([290, 300, 419, 420, 720].map { ghost.isStanding(atRaceSeconds: $0) } == [false, true, true, false, false])
        #expect(!Self.ghost(seconds: 720, metres: 1_800).isStanding(atRaceSeconds: 360))
    }

    @Test("The last seconds count, and past its end it keeps its average")
    func ends() {
        let ghost = Self.ghost(track: [30, 50], seconds: 25, metres: 60)
        #expect([0, 5, 15, 25, 35].map { ghost.metres(atRaceSeconds: $0, you: 0) } == [0, 15, 40, 60, 84])
    }

    @Test("With no track it keeps an even pace")
    func even() {
        let ghost = Self.ghost(.setPace, seconds: 330, metres: 1_000)
        #expect(ghost.metres(atRaceSeconds: 330, you: 0) == 1_000 && ghost.metres(atRaceSeconds: 165, you: 0) == 500)
        #expect(ghost.secondsPerKilometre == 330)
    }

    @Test("One that was kept by the second is raced by the second")
    func bySeconds() {
        let ghost = Ghost(kind: .lastTime, name: "Last time", track: [2, 8, 8, 9], stepSeconds: 1, raceSeconds: 4.5, distanceMetres: 10, headStartMetres: 9)
        #expect([0.5, 1, 1.5, 2, 2.5, 4, 4.25, 4.5].map { ghost.metres(atRaceSeconds: $0, you: 0) } == [1, 2, 5, 8, 8, 9, 9.5, 10])
        #expect([0.5, 2.5, 3.5].map { ghost.isStanding(atRaceSeconds: $0) } == [false, true, false])
        #expect([1, 5, 9.5].map { ghost.raceSeconds(atMetres: $0) } == [0.5, 1.5, 4.25])
    }

    @Test("One that an older app kept goes by tens of seconds, and is written as it was")
    func olderStep() throws {
        let ghost = Self.ghost(track: [30, 50], seconds: 25, metres: 60)
        let data = try JSONEncoder().encode(ghost)
        #expect(ghost.stepSeconds == 10 && !String(decoding: data, as: UTF8.self).contains("step"))
        #expect(try JSONDecoder().decode(Ghost.self, from: data) == ghost)
        let fine = Ghost(kind: .lastTime, name: "", track: [1], stepSeconds: 1, raceSeconds: 1, distanceMetres: 1, headStartMetres: 0)
        #expect(try JSONDecoder().decode(Ghost.self, from: JSONEncoder().encode(fine)) == fine)
    }

    @Test("One put down part way starts there and adds only its own metres")
    func joined() {
        var ghost = Self.run(Self.speeds((30, 2), (30, 4)))
        ghost.joined = Ghost.Join(atRaceSeconds: 200, atMetres: 709)
        #expect(ghost.metres(atRaceSeconds: 200, you: 700) == 709)
        #expect(ghost.metres(atRaceSeconds: 400, you: 0) == 709 + 200 + 400)
        #expect(Self.ghost(.justAhead, seconds: 1, metres: 1).metres(atRaceSeconds: 500, you: 1_234) == 1_243)
    }

    @Test("A run from another app is traced by the distances Health keeps, or is even")
    func fromHealth() {
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        typealias Sample = (start: Date, end: Date, metres: Double)
        func sample(_ from: Double, _ to: Double, _ metres: Double) -> Sample {
            (start.addingTimeInterval(from), start.addingTimeInterval(to), metres)
        }
        func track(_ samples: [Sample], metres: Double) -> [Double] {
            Ghost.track(from: samples, startedAt: start, raceSeconds: 60, distanceMetres: metres)
        }
        // Fast for 20 s, standing for 20 s, slow for 20 s, and out of order.
        #expect(track([sample(40, 60, 30), sample(0, 5, 25), sample(5, 20, 75)], metres: 130) == [50, 100, 100, 100, 115, 130])
        // Both a watch and a phone counted it; one figure for it all; nothing.
        #expect(track([sample(0, 60, 130), sample(0, 60, 130)], metres: 130) == [])
        #expect(track([], metres: 130) == [])
        #expect(Ghost.track(from: [sample(0, 600, 1_800)], startedAt: start, raceSeconds: 600, distanceMetres: 1_800) == [])
    }
}
