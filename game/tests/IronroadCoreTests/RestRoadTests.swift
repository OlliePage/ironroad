import Foundation
import Testing

@testable import IronroadCore

struct RestRoadTests {
    /// 27 December 2026, 18:00:00 UTC, and a rest of two and a half minutes.
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)
    private func at(_ minutes: Int, _ seconds: Double = 0) -> Date { Self.six + Double(minutes) * 60 + seconds }
    private func phase(_ now: Date, length: Double = 150) -> RestRoad.Phase {
        RestRoad.phase(startedAt: Self.six, endsAt: Self.six + length, now: now)
    }

    @Test("Two seconds of the table, the clock, two seconds of Ready, and then it is over")
    func phases() {
        #expect(phase(at(0, 1)) == .starting)
        #expect(phase(at(0, 2)) == .resting(secondsLeft: 148))
        #expect(phase(at(1, 15.5)) == .resting(secondsLeft: 75))
        #expect(phase(at(2, 30)) == .ready && phase(at(2, 31.9)) == .ready)
        #expect(phase(at(2, 32)) == .over)
        #expect([0.5, 1.5, 3].map { phase(at(0, $0), length: 1) } == [.starting, .ready, .over])
    }

    @Test("The light goes from night to day with the clock, between two of nine paintings")
    func lights() {
        func light(_ now: Date) -> Double { RestRoad.light(startedAt: Self.six, endsAt: at(2, 30), now: now) }
        #expect([at(0), at(1, 15), at(2, 30), at(9)].map(light) == [0, 0.5, 1, 1])
        #expect(RestRoad.light(startedAt: Self.six, endsAt: Self.six, now: Self.six) == 1)
        #expect(RestRoad.blend(0.5) == (4, 5, 0))
        let early = RestRoad.blend(0.3)
        #expect(early.lower == 2 && early.upper == 3 && abs(early.mix - 0.4) < 1e-9)
        #expect(RestRoad.blend(1) == (8, 8, 0))
    }

    @Test("The line comes after eight seconds and goes twenty-two before the end, and a short rest has none")
    func lines() {
        func shows(_ now: Date, length: Double = 150) -> Bool {
            RestRoad.showsLine(startedAt: Self.six, endsAt: Self.six + length, now: now)
        }
        #expect(!shows(at(0, 7.9)) && shows(at(0, 8)) && shows(at(2, 7.9)) && !shows(at(2, 8)))
        #expect(!(0..<44).contains { shows(at(0, Double($0)), length: 44) })
        #expect(shows(at(0, 8), length: 45))
    }

    private func moment(_ phase: RestRoad.Phase, face: RestFace = .road, isShown: Bool = false, hasOpened: Bool = false,
                        isBlocked: Bool = false, carriesTheSet: Bool = true) -> RestRoad.Moment {
        .init(phase: phase, face: face, isShown: isShown, hasOpened: hasOpened, isBlocked: isBlocked, carriesTheSet: carriesTheSet)
    }

    @Test("The road waits for an open panel to close, and is not shut by one opened on it")
    func neverOverAPanel() {
        #expect(!RestRoad.showsRoad(moment(.starting)))
        #expect(!RestRoad.showsRoad(moment(.resting(secondsLeft: 148), isBlocked: true)))
        #expect(RestRoad.showsRoad(moment(.resting(secondsLeft: 110))))
        #expect(RestRoad.showsRoad(moment(.resting(secondsLeft: 100), isShown: true, hasOpened: true, isBlocked: true)))
    }

    @Test("It opens once in a rest, and not where the player left the table showing")
    func onceAndByChoice() {
        #expect(!RestRoad.showsRoad(moment(.resting(secondsLeft: 60), hasOpened: true)))
        #expect(!RestRoad.showsRoad(moment(.resting(secondsLeft: 60), face: .table)))
    }

    @Test("Leaving while the clock runs is a choice, and leaving at Ready is not")
    func leaving() {
        #expect(RestRoad.faceAfterLeaving(moment(.resting(secondsLeft: 60), isShown: true)) == .table)
        #expect(RestRoad.faceAfterLeaving(moment(.ready, isShown: true)) == .road)
    }

    @Test("Back after the rest has ended there is no road, and one still open makes way only where it covers the sets",
          arguments: [true, false])
    func theEnd(carriesTheSet: Bool) {
        for phase in [RestRoad.Phase.ready, .over] {
            #expect(!RestRoad.showsRoad(moment(phase, carriesTheSet: carriesTheSet)))
        }
        #expect(RestRoad.showsRoad(moment(.ready, isShown: true, hasOpened: true, carriesTheSet: carriesTheSet)))
        #expect(RestRoad.showsRoad(moment(.over, isShown: true, hasOpened: true, carriesTheSet: carriesTheSet)) == carriesTheSet)
    }
}
