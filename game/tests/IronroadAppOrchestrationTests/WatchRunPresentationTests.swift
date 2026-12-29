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
        var passed = body
        go(&passed, -20, at: 200)
        #expect(badge(passed, at: 200) == .behind && badge(passed, at: 202.9) == .behind && badge(passed, at: 203) != .behind)
        #expect(badge(body, at: 160, signal: .refused) == nil)
        body.clock.pause(at: at(170))
        #expect(badge(body, at: 171) == nil)
        body = begun()
        #expect(badge(body, at: 5, signal: .looking) == nil)
    }

    // MARK: - A row and a ride on the iPhone, on a Watch that helps

    private func helped(_ kind: BesideState.Kind, seconds: Double, metres: Double, race: BesideState.Race?) -> BesideState {
        BesideState(workoutID: "a", revision: 1, kind: kind, startedAt: Self.start, countsFrom: at(-seconds), metres: metres, race: race)
    }

    /// Board `WatchRowPlain`.
    @Test("A row is told in metres and by its 500 m, with the Watch's own heart")
    func aHelpedRow() throws {
        let race = BesideState.Race(plannedMetres: 5_000, metresPerSecond: 500 / 122, usualSpeed: 4, ghostName: "Last time", ghostMetres: 3_473,
                                    levels: [.init(skill: .back, level: 57, atMetres: 3_983, isReached: false)], at: 3_483)
        let row = helped(.row, seconds: 953, metres: 3_483, race: race)
        let numbers = try #require(RunNumbers(row, now: Self.start, beats: 158, zone: 4, zoneSeconds: [154, 260, 504, 35, 0]))
        #expect(numbers.distance == "3,483" && numbers.distanceHead == "m" && numbers.clock == "15:53" && !numbers.isTimed)
        #expect(numbers.pace == "2:02" && numbers.paceMark == "/500" && numbers.isFast && !numbers.isSlow)
        #expect(numbers.next == "57 in 500 m" && numbers.gap?.words == "+10 m" && numbers.gap?.name == "Last time")
        #expect(numbers.beats == "158" && numbers.zones.map(\.time) == ["2:34", "4:20", "8:24", "0:35", "0:00"] && numbers.zones.first(where: \.isNow)?.number == 4)
        let alone = try #require(RunNumbers(row, now: Self.start))
        #expect(alone.beats == nil && alone.zones.isEmpty)
        #expect(RunNumbers(helped(.row, seconds: 953, metres: 3_483, race: nil), now: Self.start) == nil)
    }

    /// Board `WatchRide`.
    @Test("A ride is told in km and by its km/h, and slower than the ghost it says so")
    func aHelpedRide() throws {
        func ride(_ speed: Double) -> RunNumbers? {
            let race = BesideState.Race(plannedMetres: 20_000, metresPerSecond: speed / 3.6, usualSpeed: 9, cadence: 88, ghostName: "Last time", ghostMetres: 13_846,
                                        levels: [.init(skill: .endurance, level: 62, atMetres: 14_600, isReached: false)], at: 13_900)
            return RunNumbers(helped(.ride, seconds: 1_665, metres: 13_900, race: race), now: Self.start)
        }
        let quick = try #require(ride(35.4)), slow = try #require(ride(30))
        #expect(quick.distance == "13.9" && quick.distanceHead == "km" && quick.clock == "27:45" && quick.cadence == "88")
        #expect(quick.pace == "35.4" && quick.paceMark == "km/h" && quick.next == "62 in 0.7 km" && quick.gap?.words == "+54 m")
        #expect(quick.isFast && !slow.isFast && slow.isSlow)
    }

    @Test("Over a ride four metres are drawn as one, so a ghost 100 m back is still on the road")
    func aRidesBadge() {
        func badge(_ gap: Double, _ kit: JourneyKit, inFrontFor: Double? = nil, name: String? = "Last time") -> WatchRunBadge? {
            var instant = RaceInstant(you: 1_000)
            (instant.name, instant.gap, instant.inFrontFor) = (name, gap, inFrontFor)
            return WatchRunBadge(instant, kit: kit)
        }
        #expect(badge(100, .cycling) == .ghost(name: "Last time", gap: "+100 m", isInFront: true, edge: nil))
        #expect(badge(100, .rowing) == .ghost(name: "Last time", gap: "+100 m", isInFront: true, edge: .behind))
        #expect(badge(1, .rowing, inFrontFor: 1) == .inFront && badge(1, .rowing, inFrontFor: 3) != .inFront && badge(1, .rowing, name: nil) == nil)
    }

    @Test("A tap as you go past and as you are passed, once each, and none for a turn from before the app was closed")
    func theTap() {
        var body = begun(), tap = OvertakeTap(), taps: [Double: GhostTurn] = [:]
        for (second, gap) in [(20.0, -5.0), (30, -1), (40, 2), (41, 3), (50, -1), (60, 2), (70, -6)] {
            go(&body, gap, at: second)
            taps[second] = tap.due(body, at: at(second))
        }
        #expect(taps == [40: .youPassed, 70: .itPassed])
        go(&body, 1, at: 90)
        var opened = OvertakeTap()
        let old = opened.due(body, at: at(150)), now = tap.due(body, at: at(90)), again = tap.due(body, at: at(91)), withNobody = tap.due(nil, at: at(91))
        #expect(old == nil && now == .youPassed && again == nil && withNobody == nil)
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

    @Test("The iPhone's medals are taken as they were last set, and an older iPhone has none")
    func medalSwitches() {
        let sent = WatchMedalSwitches([.running: [.gold, .bronze], .walking: []]), heard = WatchMedalSwitches.parse(sent?.data)
        #expect(heard == sent && heard?.medals(.running) == [.gold, .bronze])
        #expect(heard?.medals(.walking).isEmpty == true && heard?.medals(.rowing).isEmpty == true)
        #expect(WatchMedalSwitches([:]) == nil && WatchMedalSwitches.parse(nil) == nil && WatchMedalSwitches.parse(Data("[]".utf8)) == nil)
        let newer = WatchMedalSwitches.parse(Data(#"{"on":{"running":["gold","platinum"],"skating":["gold"]}}"#.utf8))
        #expect(newer?.medals(.running) == [.gold])
    }

    @Test("Each change on the iPhone has a greater number, so the later one wins whichever way they arrive")
    func revisions() throws {
        let noon = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try #require(WatchHeartReference(maximum: 184, resting: 52)?.change(from: nil, at: noon))
        let second = try #require(WatchHeartReference(maximum: 184, resting: 48)?.change(from: first, at: noon.addingTimeInterval(-60)))
        #expect(WatchHeartReference(maximum: 184, resting: 48)?.change(from: second, at: noon) == nil, "nothing has changed")
        #expect(second.isNewer(than: first) && !first.isNewer(than: second) && !second.isNewer(than: second), "even if the clock was put back")
        #expect(WatchHeartReference.parse(second.data) == second)
        // An iPhone set up again has lost its count, and is still the later one.
        let again = try #require(WatchHeartReference(maximum: 184, resting: 52)?.change(from: nil, at: noon.addingTimeInterval(1)))
        #expect(again.isNewer(than: second))

        // One from before they were numbered is the older of the two.
        let old = try #require(WatchMedalSwitches.parse(Data(#"{"on":{"running":["gold"]}}"#.utf8)))
        let numbered = try #require(WatchMedalSwitches([.running: []], revision: 1))
        #expect(old.isNewer(than: nil) && old.isNewer(than: old))
        #expect(numbered.isNewer(than: old) && !old.isNewer(than: numbered))
        #expect(WatchMedalSwitches.parse(numbered.data)?.revision == 1)
    }

    @Test("A coin goes straight up until nothing is under it: over the name, and then over the coin that went before")
    func coins() {
        let name = CGRect(x: 14, y: 40, width: 134, height: 21)
        let clear = CGRect(x: 165, y: 48, width: 17, height: 17), over = CGRect(x: 100, y: 48, width: 17, height: 17)
        #expect(MedalCoinPlace.clear(clear, of: [name]) == clear)
        let first = MedalCoinPlace.clear(over, of: [name]), second = MedalCoinPlace.clear(over, of: [name, first])
        #expect(first == CGRect(x: 100, y: 21, width: 17, height: 17) && second == CGRect(x: 100, y: 2, width: 17, height: 17))
    }
}
