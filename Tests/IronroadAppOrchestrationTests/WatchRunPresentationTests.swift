import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("A run on the wrist")
struct WatchRunPresentationTests {
    private static let start = Date(timeIntervalSince1970: 1_798_355_000)
    private let ghost = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 2_000, distanceMetres: 6_000, headStartMetres: 9)
    private func at(_ seconds: Double) -> Date { Self.start.addingTimeInterval(seconds) }

    private func begun() -> RunBody {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: 6_000, startedAt: Self.start, distanceSource: .watch)
        body.race = RaceState(activity: .running, plannedMetres: 6_000, ghost: ghost)
        return body
    }

    /// Three metres a second, and the gap to somebody just as quick.
    private func go(_ body: inout RunBody, _ gap: Double, at second: Double) {
        body.reach(3 * second + gap, at: at(second))
        body.reachRace(at: at(second))
    }

    private func badge(_ body: RunBody, at second: Double, signal: DistanceReading.Signal = .good) -> WatchRunBadge? {
        WatchRunBadge(RunReading(body: body, now: at(second), signal: signal))
    }

    @Test("The drum turns what is chosen, and with no target there is none")
    func theDrumFollowsTheChoice() throws {
        var aim = RunAim()
        let distance = try #require(aim.drum)
        #expect(distance == CrownDrum(value: 5, step: 1, range: 1...100) && aim.words(distance.value) == "5 km")
        aim.choice = .time
        let time = try #require(aim.drum), below = try #require(time.below)
        #expect(time == CrownDrum(value: 15, step: 5, range: 5...720) && aim.words(time.value) == "15 min" && aim.words(below, isChosen: false) == "20")
        aim.step(1)
        #expect(aim.words == "20 min")
        aim.choice = .none
        #expect(aim.drum == nil)
    }

    @Test("The badge says who and by how much, then for three seconds that you are in front")
    func theBadge() throws {
        var body = begun()
        go(&body, -14, at: 60)
        #expect(badge(body, at: 60) == .ghost(name: "Last time", gap: "−14 m", isInFront: false, edge: nil))
        go(&body, -80, at: 90)
        #expect(badge(body, at: 90) == .ghost(name: "Last time", gap: "−80 m", isInFront: false, edge: .ahead))
        go(&body, 2, at: 120)
        #expect(badge(body, at: 120) == .inFront && badge(body, at: 122.9) == .inFront && badge(body, at: 123) != .inFront)
        go(&body, 90, at: 160)
        #expect(badge(body, at: 160) == .ghost(name: "Last time", gap: "+90 m", isInFront: true, edge: .behind))
        #expect(badge(body, at: 160, signal: .refused) == nil)
        body.clock.pause(at: at(170))
        #expect(badge(body, at: 171) == nil)
        body = begun()
        #expect(badge(body, at: 5, signal: .looking) == nil)
    }

    @Test("A tap as you go past, once, and none for a pass from before the app was closed")
    func theTap() {
        var body = begun(), tap = OvertakeTap(), taps: [Double] = []
        for (second, gap) in [(20.0, -5.0), (30, -1), (40, 2), (41, 3), (50, -1), (60, 2), (70, -6)] {
            go(&body, gap, at: second)
            if tap.isDue(body, at: at(second)) { taps.append(second) }
        }
        #expect(taps == [40])
        go(&body, 1, at: 90)
        var opened = OvertakeTap()
        #expect(!opened.isDue(body, at: at(150)) && tap.isDue(body, at: at(90)) && !tap.isDue(body, at: at(91)))
        let withNobody = tap.isDue(nil, at: at(91))
        #expect(!withNobody)
    }

    @Test("The iPhone's heart figures are taken as sent, and nobody's are left out")
    func heartReference() {
        let sent = WatchHeartReference(maximum: 184, resting: 52)
        #expect(WatchHeartReference.parse(sent?.data) == sent && sent?.scale == .init(maximumHeartRate: 184, restingHeartRate: 52))
        #expect(WatchHeartReference(maximum: 400, resting: 52) == nil && WatchHeartReference(maximum: 20, resting: nil) == nil && WatchHeartReference(maximum: nil, resting: 52) == nil)
        #expect(WatchHeartReference(maximum: 184, resting: 20)?.resting == nil)
        #expect(WatchHeartReference.parse(nil) == nil && WatchHeartReference.parse(Data("{}".utf8)) == nil)
        #expect(WatchHeartReference.parse(Data(#"{"maximum":400,"resting":52}"#.utf8)) == nil)
    }
}
