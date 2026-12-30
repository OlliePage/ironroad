import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("A run's pages")
struct RunPresentationTests {
    private static let start = Date(timeIntervalSince1970: 1_798_355_000)

    /// At one steady speed, told every ten seconds.
    private func run(_ activity: ActivityType = .running, isIndoor: Bool = false, planned: Double? = 6_000, metres: Double?, seconds: Double) -> RunBody {
        var body = RunBody(runID: UUID(), activity: activity, isIndoor: isIndoor, plannedMetres: planned, startedAt: Self.start, distanceSource: .gps)
        guard let metres else { return body }
        for second in stride(from: 10, through: seconds, by: 10) { body.reach(metres * second / seconds, at: at(second)) }
        body.reach(metres, at: at(seconds))
        return body
    }
    private func at(_ seconds: Double) -> Date { Self.start.addingTimeInterval(seconds) }

    @Test("What the steps came to stands in the finish's field, and what the player puts there is the distance")
    func finishBySteps() {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: true, plannedMetres: 5_000, startedAt: Self.start, distanceSource: .steps)
        #expect(RunNumbers(.init(body: body, now: at(3), signal: .looking)).lookingWords == "Counting steps")
        body.reach(4_830, at: at(1_500))
        body.finishPressedAt = at(1_500)
        let page = RunFinish(.init(body: body, now: at(1_500), signal: .good))
        #expect(page.asksHowFar && page.suggested == "4.83" && page.howFar == RunCopy.bySteps && page.canSave)
        // It stands once, in the field.
        #expect(!page.figures.contains { if case .distance = $0 { true } else { false } })
        body.typedMetres = 5_000
        let right = RunFinish(.init(body: body, now: at(1_500), signal: .good))
        #expect(right.asksHowFar && right.stopped == nil && right.canSave)
    }

    @Test("Every fixed sentence is registered and passes the rule for logging")
    func words() {
        RunCopy.registerDisplayStrings()
        let lines = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "trainRun" }.map(\.text)
        #expect(lines.contains("Outdoor run") && lines.contains("Treadmill walk") && lines.contains("No target") && lines.contains("Looking for you"))
        for line in lines {
            #expect(DisplayCopyPolicy.violations(in: line, context: "trainRun").isEmpty, "\(line)")
            #expect(DeveloperWords.found(in: line).isEmpty, "\(line)")
        }
    }

    private static func aim(_ kind: Int, _ choice: RunAim.Choice = .distance) -> RunAim {
        var aim = RunAim()
        aim.kind = RunAim.kinds[kind]
        aim.choice = choice
        return aim
    }

    @Test("A distance, a time or no target, each with its steps")
    func threeChoices() {
        var aim = Self.aim(0)
        #expect(aim.words == "5 km" && aim.target == .metres(5_000) && aim.typedUnit == "km")
        aim.choice = .time
        #expect(aim.words == "15 min" && aim.target == .seconds(900) && aim.typedUnit == "min")
        aim.step(1)
        #expect(aim.words == "20 min")
        #expect(aim.type("12") && aim.words == "12 min")
        aim.step(1)
        #expect(aim.words == "15 min")
        aim.type("12")
        aim.step(-1)
        #expect(aim.words == "10 min")
        aim.choice = .none
        aim.step(1)
        let isTaken = aim.type("12")
        #expect(aim.words == "No target" && aim.target == .none && aim.typedUnit == nil && !isTaken && !aim.canGoLess && !aim.canGoMore)
        // Each keeps its figure while another is chosen.
        aim.choice = .time
        #expect(aim.words == "10 min")
        aim.choice = .distance
        #expect(aim.words == "5 km")
    }

    @Test("What each kind opens at", arguments: [(0, "5 km", "15 min"), (1, "5 km", "15 min"), (2, "3 km", "30 min"), (3, "3 km", "30 min"), (4, "20 km", "20 min"), (5, "20 km", "20 min"),
                                                (6, "1,200 m", "20 min"), (7, "1,200 m", "20 min"), (8, "5,000 m", "10 min"), (9, "5,000 m", "10 min")])
    func opening(_ kind: Int, distance: String, time: String) {
        #expect(Self.aim(kind).words == distance && Self.aim(kind, .time).words == time)
    }

    @Test("Each kind keeps its own choice and its own figures, on the device too")
    func eachKindKeepsItsOwn() throws {
        var aim = Self.aim(0, .time)
        aim.step(2)
        aim.kind = RunAim.kinds[3]
        aim.step(-1)
        aim.kind = RunAim.kinds[9]
        aim.choice = .none

        let defaults = try #require(UserDefaults(suiteName: "RunPresentationTests"))
        defer { defaults.removePersistentDomain(forName: "RunPresentationTests") }
        aim.keep(in: defaults)
        var again = RunAim.kept(in: defaults)
        #expect(again == aim && again.words == "No target")
        again.kind = RunAim.kinds[3]
        #expect(again.words == "2 km")
        again.kind = RunAim.kinds[0]
        #expect(again.words == "25 min")
        again.kind = RunAim.kinds[1]
        #expect(again.words == "5 km")
    }

    @Test("What today's app kept opens as it was meant")
    func anOldAimOpens() throws {
        let kept = #"{"kind":{"activity":"running","isIndoor":false},"kilometresByKind":{"running.outdoor":0,"walking.outdoor":8,"rowing.indoor":10}}"#
        var aim = try JSONDecoder().decode(RunAim.self, from: Data(kept.utf8))
        #expect(aim.choice == RunAim.Choice.none && aim.target == .none)
        aim.choice = .distance
        #expect(aim.words == "5 km")
        aim.kind = RunAim.kinds[2]
        #expect(aim.words == "8 km")
        aim.kind = RunAim.kinds[9]
        #expect(aim.words == "5,000 m")
        aim.kind = RunAim.kinds[1]
        #expect(aim.words == "5 km")
    }

    @Test("What is no target is refused, and nothing changes")
    func nonsenseIsRefused() {
        var aim = Self.aim(0, .time)
        for typed in ["", "0", "900", "12.5", "-3", "nan", "inf", "ten"] {
            let isTaken = aim.type(typed)
            #expect(!isTaken && aim.words == "15 min", "\(typed)")
        }
        aim.choice = .distance
        for typed in ["", "0", "0.04", "101", "nan"] {
            let isTaken = aim.type(typed)
            #expect(!isTaken && aim.words == "5 km", "\(typed)")
        }
        for typed in ["5.5", "5,5"] {
            #expect(aim.type(typed) && aim.words == "5.5 km" && aim.target == .metres(5_500))
            aim.type("5")
        }
        aim.type("5.5")
        aim.step(1)
        #expect(aim.words == "6 km")
        #expect(aim.type("100") && aim.words == "100 km" && !aim.canGoMore)
        // Less than a step is as near as it goes, and one press goes to the first step.
        #expect(aim.type("0.4") && aim.words == "0.4 km" && !aim.canGoLess)
        aim.step(1)
        #expect(aim.words == "1 km" && !aim.canGoLess)
    }

    @Test("A row is set in steps of 500 m, and keeps its own distance")
    func aimOfARow() {
        var aim = Self.aim(0)
        aim.metres = 7_000
        aim.kind = RunAim.kinds[9]
        #expect(aim.words == "5,000 m" && aim.target == .metres(5_000) && aim.typedUnit == "m" && aim.kind.name == "Rowing machine")
        aim.step(1)
        #expect(aim.words == "5,500 m" && aim.target == .metres(5_500))
        aim.step(-10)
        #expect(aim.words == "500 m" && !aim.canGoLess)
        #expect(aim.type("2150") && aim.words == "2,150 m")
        #expect(aim.type("4,150") && aim.words == "4,150 m", "A keyboard has a comma, and it is of the thousands")
        aim.type("2150")
        aim.step(1)
        #expect(aim.words == "2,500 m")
        aim.step(500)
        #expect(aim.words == "100,000 m" && !aim.canGoMore)
        aim.kind = RunAim.kinds[0]
        #expect(aim.words == "7 km")
    }

    @Test("Each goes as far as anybody goes doing it, and no further")
    func theFurthest() {
        var ride = Self.aim(4), swim = Self.aim(7)
        ride.step(-1)
        swim.step(1)
        #expect(ride.words == "19 km" && swim.words == "1,300 m")
        #expect(ride.type("300") && !ride.canGoMore && swim.type("20000") && !swim.canGoMore)
        let isTaken = (ride.type("301"), swim.type("20001"))
        #expect(!isTaken.0 && !isTaken.1 && ride.words == "300 km" && swim.words == "20,000 m")
    }

    @Test("How long a distance takes and how far a time goes, by your own runs")
    func aboutIt() {
        // 5:45 a kilometre.
        #expect(Self.aim(0).about(345) == "About 29 min at your usual pace")
        #expect(Self.aim(0, .time).about(345) == "About 2.6 km at your usual pace")
        #expect(Self.aim(0, .none).about(345) == nil && Self.aim(0).about(nil) == nil)
        #expect(Self.aim(9, .time).about(250) == "About 2,400 m at your usual pace")
    }

    @Test("A run set by time has its clock first, with the time it was set to")
    func theClockLeads() {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: nil, plannedSeconds: 900, startedAt: Self.start, distanceSource: .gps)
        for second in stride(from: 10.0, through: 630, by: 10) { body.reach(1_870 * second / 630, at: at(second)) }
        let page = RunNumbers(.init(body: body, now: at(630), signal: .good))
        #expect(page.clock == "10:30" && page.ofTime == "of 15 min" && page.isTimed && page.distance == "1.87" && page.planned == nil && page.line == nil)
        let set = RunNumbers(.init(body: run(metres: 1_870, seconds: 630), now: at(630), signal: .good))
        #expect(!set.isTimed && set.ofTime == nil && set.line == nil && set.planned == "6 km")
    }

    @Test("Where nothing measures it the time fills the line")
    func theTimeAlone() {
        let body = RunBody(runID: UUID(), activity: .rowing, isIndoor: true, plannedMetres: nil, plannedSeconds: 600, startedAt: Self.start, distanceSource: .typed)
        let page = RunNumbers(.init(body: body, now: at(150), signal: nil))
        #expect(page.line == 0.25 && page.ofTime == "of 10 min" && page.distance == nil)
        #expect(RunNumbers(.init(body: body, now: at(700), signal: nil)).line == 1)
    }

    @Test("Beside a ghost the third figure is the gap, and its pace is the one to be quick by")
    func againstAGhost() throws {
        // 1,000 m in 330 s, and the ghost does a kilometre in 340.
        var body = run(metres: 1_000, seconds: 330)
        let alone = RunNumbers(RunReading(body: body, now: at(330), signal: .good))
        #expect(alone.gap == nil && alone.average == "5:30")
        body.race = RaceState(activity: .running, plannedMetres: 6_000, ghost: .init(kind: .lastTime, name: "Last time", raceSeconds: 340, distanceMetres: 1_000,
                                                                                    headStartMetres: 0))
        body.reachRace(at: at(330))
        let raced = RunNumbers(RunReading(body: body, now: at(330), signal: .good))
        #expect(raced.gap == .init(words: "+29 m", name: "Last time", isInFront: true) && raced.isFast)
        // A pause is time you are not paid for and the ghost runs through.
        body.clock.pause(at: at(330))
        body.pauseRace(at: at(330))
        let held = try #require(RunNumbers(RunReading(body: body, now: at(360), signal: .good)).gap)
        #expect(!held.isInFront && held.words == "\u{2212}59 m")
    }

    @Test("Location is only for what an iPhone can measure: outdoors, and not in the water")
    func location() {
        var aim = RunAim()
        let uses = RunAim.kinds.map { kind in
            aim.kind = kind
            return aim.usesLocation
        }
        #expect(uses == [true, false, true, false, true, false, false, false, true, false])
    }

    @Test("A ride is told by its speed and a row for 500 m, with no splits before the first five kilometres or without a machine")
    func otherPaces() {
        // 28.8 km/h, and 2:30 for 500 m.
        let ride = RunNumbers(.init(body: run(.cycling, planned: nil, metres: 2_400, seconds: 300), now: at(300), signal: .good))
        #expect(ride.title == "Cycle" && ride.pace == "28.8" && ride.average == "28.8" && ride.paceHead == "km/h" && ride.splits.isEmpty)
        let row = RunNumbers(.init(body: run(.rowing, planned: 5_000, metres: 2_000, seconds: 600), now: at(600), signal: .good))
        #expect(row.title == "Row" && row.pace == "2:30" && row.paceHead == "Pace /500 m" && row.planned == "5,000 m" && row.splits.isEmpty)
        let swim = RunNumbers(.init(body: run(.swimming, isIndoor: true, planned: 1_200, metres: nil, seconds: 60), now: at(60), signal: nil))
        #expect(swim.title == "Swim" && swim.planned == "1,200 m" && swim.pace == nil)
        let bike = RunNumbers(.init(body: run(.cycling, isIndoor: true, metres: nil, seconds: 60), now: at(60), signal: nil))
        #expect(bike.title == "Gym bike")
    }

    @Test("The figures on the way, from a steady run")
    func numbers() {
        let body = run(metres: 4_180, seconds: 1_408)
        let worth = RunWorth(total: 25_377, bySkill: [:], next: .init(level: 62, metres: 813))
        let page = RunNumbers(.init(body: body, now: at(1_408), signal: .good, worth: worth))
        #expect(page.title == "Run" && page.distance == "4.18" && page.clock == "23:28")
        #expect(page.pace == "5:37" && page.average == "5:37" && page.isFast)
        #expect(page.xp == "25,377 XP" && page.next == "62 in 820 m")
        #expect(page.splits.map(\.kilometre) == [1, 2, 3, 4] && page.splits.allSatisfy { $0.time == "5:37" && $0.isFast })
        // No strap: nothing stands in its place.
        #expect(page.beats == nil && page.zones.isEmpty && page.paused == nil)
    }

    @Test("A ride is told in tenths of a kilometre and km/h, with a split every five")
    func ride() {
        var body = run(.cycling, isIndoor: true, planned: 20_000, metres: 13_900, seconds: 1_668)
        var turns = TurnCount()
        turns.take(93.4, at: at(1_667))
        (body.turns, body.distanceSource) = (turns, .machine)
        let worth = RunWorth(total: 15_076, bySkill: [:], next: .init(level: 62, metres: 690))
        let page = RunNumbers(.init(body: body, now: at(1_668), signal: .good, worth: worth))
        #expect(page.title == "Gym bike" && page.distance == "13.9" && page.cadence == "93" && page.cadenceHead == "Rpm")
        #expect(page.pace == "30.0" && page.average == "30.0" && page.paceHead == "km/h" && page.isFast)
        #expect(page.next == "62 in 0.7 km")
        // To the nearest tenth, as on the boards `Ride` and `RideBehind`, and never none at all.
        #expect([723.0, 3_652, 30].map { RunCopy.next(level: 62, metres: $0, .cycling) } == ["62 in 0.7 km", "62 in 3.7 km", "62 in 0.1 km"])
        #expect(page.splits.map(\.kilometre) == [5, 10] && page.splits.allSatisfy { $0.time == "30.0" && $0.isFast })
        // Board `RidePause`: the three figures stay as they were.
        body.turns?.pause(at: at(1_668))
        body.clock.pause(at: at(1_668))
        let held = RunNumbers(.init(body: body, now: at(1_700), signal: .good, worth: worth))
        #expect(held.cadence == "93" && held.pace == "30.0" && held.clock == "27:48" && held.paused != nil)
    }

    @Test("The next level is in metres however far it is, and a hair is not ten more", arguments: [(1_380.0, "62 in 1,380 m"), (820.000_001, "62 in 820 m"),
                                                                                                 (2_391, "62 in 2,400 m"), (0.2, "62 in 10 m")])
    func nextLevel(_ metres: Double, words: String) { #expect(RunCopy.next(level: 62, metres: metres) == words) }

    @Test("A level that is reached waits, until another is on the way in this run")
    func levelWaits() {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: 6_000, startedAt: at(0), distanceSource: .gps)
        body.race = RaceState(activity: .running, plannedMetres: 6_000, ghost: nil, levels: [.endurance: 61, .calves: 49])
        func words(_ metres: Double, next: RunWorth.Next?) -> String? {
            let now = at(metres / 3)
            body.reach(metres, at: now)
            body.reachRace(at: now, reached: [(.endurance, metres >= 5_000 ? 62 : 61), (.calves, metres >= 2_300 ? 50 : 49)])
            return RunNumbers(.init(body: body, now: now, signal: .good, worth: RunWorth(total: 1, bySkill: [:], next: next))).next
        }
        #expect(words(1_000, next: .init(level: 50, metres: 1_300)) == "50 in 1,300 m")
        #expect(words(2_300, next: .init(level: 62, metres: 2_700)) == "50 waiting")
        #expect(words(2_600, next: .init(level: 62, metres: 2_400)) == "62 in 2,400 m")
        #expect(words(5_000, next: nil) == "62 waiting")
        #expect(words(5_400, next: .init(level: 51, metres: 900)) == "62 waiting")
        #expect(words(6_100, next: .init(level: 51, metres: 200)) == "51 in 200 m")
    }

    @Test("A slower kilometre has a shorter bar and is not called fast")
    func splits() {
        var body = run(metres: 1_000, seconds: 300)
        for second in stride(from: 310.0, through: 660, by: 10) { body.reach(1_000 + (second - 300) / 360 * 1_000, at: at(second)) }
        let page = RunNumbers(.init(body: body, now: at(660), signal: .good))
        #expect(page.splits.map(\.time) == ["5:00", "6:00"] && page.splits.map(\.isFast) == [true, false])
        #expect(page.splits[0].length > page.splits[1].length)
        #expect(page.xp == "XP waiting" && page.next == nil)
    }

    @Test("Before the first fix it is looking, with no 0 anywhere")
    func looking() {
        let page = RunNumbers(.init(body: run(metres: nil, seconds: 0), now: at(12), signal: .looking))
        #expect(page.isLooking && page.distance == nil && page.pace == nil && page.average == nil && page.xp == nil && page.clock == "0:12")
    }

    @Test("With nothing to measure it there is a clock, and no figure that is 0 or a dash", arguments: [nil, DistanceReading.Signal.refused])
    func clockOnly(_ signal: DistanceReading.Signal?) {
        let worth = RunWorth(total: 0, bySkill: [:], next: .init(level: 3, metres: 40))
        let page = RunNumbers(.init(body: run(isIndoor: true, metres: nil, seconds: 0), now: at(95), signal: signal, worth: worth))
        #expect(page.clock == "1:35" && !page.isLooking)
        #expect([page.distance, page.pace, page.average, page.xp, page.next].allSatisfy { $0 == nil } && page.splits.isEmpty)
    }

    @Test("A heart rate is shown for ten seconds, with the time in each zone")
    func heart() {
        var body = run(metres: 4_180, seconds: 1_408)
        for (zone, time) in [226.0, 384, 723, 75].enumerated() { body.zones.add(time, zone: zone + 1) }
        var reading = RunReading(body: body, now: at(1_408), signal: .good, heart: .init(beats: 158.6, at: at(1_400)), heartZone: 4)
        let page = RunNumbers(reading)
        #expect(page.beats == "159" && page.zones.map(\.time) == ["3:46", "6:24", "12:03", "1:15", "0:00"])
        #expect(page.zones.map(\.isNow) == [false, false, false, true, false] && page.zones[2].share == 1 && page.zones[4].isEmpty)
        // Without the player's highest heart rate there is a figure and no zones.
        reading.heartZone = nil
        #expect(RunNumbers(reading).beats == "159" && RunNumbers(reading).zones.isEmpty)
        reading.now = at(1_411)
        #expect(RunNumbers(reading).beats == nil && RunNumbers(reading).zones.isEmpty)
    }

    @Test("A pause stops the clock and says how long it has lasted")
    func pause() {
        var body = run(metres: 4_180, seconds: 1_408)
        body.clock.pause(at: at(1_408))
        let page = RunNumbers(.init(body: body, now: at(1_456), signal: .good))
        #expect(page.paused == "Paused 0:48" && page.clock == "23:28")
    }

    // MARK: - The finish

    private func history(metres: Double, race: Double) -> RunHistoryItem {
        .init(id: "a", recordID: nil, title: "Outdoor run", startedAt: Self.start, activeSeconds: race, raceSeconds: race, distanceMetres: metres,
              hasTrack: true, source: "ironroad")
    }

    @Test("Four figures, and nothing about sets")
    func finish() {
        var body = run(metres: 6_000, seconds: 2_008)
        body.finishPressedAt = at(2_008)
        let page = RunFinish(.init(body: body, now: at(9_000), signal: .good, before: history(metres: 6_000, race: 2_028)))
        #expect(page.name == "Outdoor run" && page.figures.map(\.words) == ["6.00", "33:28", "5:35", "+59 m"])
        #expect(page.figures.map(\.caption) == ["km", "Time", "Pace /km", "Last time"] && page.bothTimes == nil && page.canSave)
        #expect(page.total == nil && page.skills.isEmpty)
        #expect(!page.figures.contains { ($0.words + $0.caption).lowercased().contains("set") })
    }

    @Test("With no run before it there is no Last time")
    func firstRun() {
        let page = RunFinish(.init(body: run(metres: 6_000, seconds: 2_008), now: at(2_008), signal: .good))
        #expect(page.figures.map(\.caption) == ["km", "Time", "Pace /km"])
    }

    @Test("One that ended before its target says where it stopped, and one that got there or had none does not")
    func stoppedShort() {
        func says(_ body: RunBody) -> String? {
            RunFinish(.init(body: body, now: at(9_000), signal: .good)).stopped.map(RunCopy.stopped)
        }
        #expect(says(run(metres: 3_204, seconds: 1_100)) == "Stopped at 3.20 of 6 km")
        #expect(says(run(.rowing, isIndoor: true, planned: 2_000, metres: 1_640, seconds: 400)) == "Stopped at 1,640 of 2,000 m")
        #expect(says(run(metres: 6_000, seconds: 2_008)) == nil && says(run(planned: nil, metres: 900, seconds: 300)) == nil)
        // Nobody has said yet how far this one was.
        #expect(says(run(isIndoor: true, planned: 3_000, metres: nil, seconds: 0)) == nil)
        #expect(StoppedShort(.running, target: .seconds(1_800), metres: 3_204, activeSeconds: 1_100).map(RunCopy.stopped) == "Stopped at 18:20 of 30:00")
    }

    @Test("After a pause both times are given, and Last time goes by the race's")
    func finishAfterAPause() {
        var body = run(metres: 6_000, seconds: 2_028)
        body.clock.pause(at: at(2_028))
        body.clock.resume(at: at(2_148))
        body.finishPressedAt = at(2_148)
        let page = RunFinish(.init(body: body, now: at(2_148), signal: .good, before: history(metres: 6_000, race: 2_028)))
        #expect(page.bothTimes == "33:48 running, 35:48 in all")
        #expect(page.figures.last == .lastTime("−355 m", isAhead: false))
    }

    @Test("What nothing measured is asked for, beginning at the distance that was set")
    func typed() {
        var body = run(isIndoor: true, planned: 3_000, metres: nil, seconds: 0)
        body.finishPressedAt = at(1_200)
        var page = RunFinish(.init(body: body, now: at(1_200), signal: nil))
        #expect(page.asksHowFar && page.suggested == "3.00" && !page.canSave && page.figures.map(\.words) == ["20:00"])
        body.typedMetres = 3_200
        page = RunFinish(.init(body: body, now: at(1_200), signal: nil))
        #expect(page.asksHowFar && page.canSave && page.figures.map(\.words) == ["20:00", "6:15"])
    }

    @Test("One that was left going says when it ended and why, and has a field for its minutes")
    func leftGoing() {
        var body = run(metres: 6_000, seconds: 2_000)
        body.finish(at: at(30_000))
        var page = RunFinish(.init(body: body, now: at(30_000), signal: .lost))
        let last = RunCopy.timeOfDay(at(2_000)), end = RunCopy.timeOfDay(at(3_800))
        #expect(page.leftGoing == "Nothing was measured after \(last), so it ended at \(end)." && page.leftGoingOnWatch == "Ended at \(end)")
        #expect(page.minutes == "63" && page.canSave && page.figures.map(\.words).prefix(2) == ["6.00", "1:03:20"])
        body.put(activeSeconds: RunFinish.seconds("33") ?? 0)
        page = RunFinish(.init(body: body, now: at(30_000), signal: .lost))
        #expect(page.minutes == "33" && page.figures.map(\.words).prefix(2) == ["6.00", "33:00"] && page.leftGoing != nil)
        #expect(["", "0", "1441", "90"].map(RunFinish.seconds) == [nil, nil, nil, 5_400])

        var ride = run(.cycling, isIndoor: true, metres: nil, seconds: 0)
        ride.finish(at: at(30_000))
        page = RunFinish(.init(body: ride, now: at(30_000), signal: nil))
        #expect(page.leftGoing == RunCopy.neverMeasured(.cycling) && page.minutes == "500" && page.asksWatts)
    }

    @Test("A row is typed in metres, with its pace for 500 m")
    func typedRow() {
        var body = run(.rowing, isIndoor: true, planned: 5_000, metres: nil, seconds: 0)
        body.finishPressedAt = at(1_360)
        let going = RunNumbers(.init(body: body, now: at(60), signal: nil))
        #expect(going.title == "Rowing machine" && going.planned == "5,000 m" && going.distance == nil && !going.isLooking)
        var page = RunFinish(.init(body: body, now: at(1_360), signal: nil))
        #expect(page.name == "Rowing machine" && page.suggested == "5000" && page.unit == "m" && !page.canSave)
        body.typedMetres = RunFinish.metres("5000", .rowing)
        page = RunFinish(.init(body: body, now: at(1_360), signal: nil))
        #expect(page.canSave && page.figures.map(\.words) == ["22:40", "2:16"] && page.figures.last?.caption == "Pace /500 m")
        // On foot the field is in kilometres, as before.
        #expect(RunFinish.metres("3.2", .running) == 3_200 && RunFinish.metres("2000", .running) == nil && RunFinish.metres("", .rowing) == nil)
    }

    @Test("A bike that told nothing is asked for its distance, and may be told its average watts")
    func typedRide() {
        var body = run(.cycling, isIndoor: true, planned: 20_000, metres: nil, seconds: 0)
        body.finishPressedAt = at(2_372)
        var page = RunFinish(.init(body: body, now: at(2_372), signal: nil))
        #expect(page.asksHowFar && page.asksWatts && page.suggested == "20.0" && page.canSave)
        #expect(page.figures.map(\.words) == ["39:32"] && page.caption == "XP waiting")
        body.typedMetres = RunFinish.metres("20", .cycling)
        page = RunFinish(.init(body: body, now: at(2_372), signal: nil, before: history(metres: 20_000, race: 2_400)))
        #expect(page.canSave && page.figures.map(\.words) == ["39:32", "30.4", "+233 m"] && page.figures[1].caption == "km/h")
        #expect(["", "0", "185", "1000"].map(RunFinish.watts) == [nil, nil, 185, nil])
        // One that told its watts is asked for nothing, and outdoors nobody is.
        var measured = run(.cycling, isIndoor: true, metres: 20_000, seconds: 2_372), power = PowerAverage()
        for second in [0.0, 1] { power.take(MachineReading(watts: 201), at: at(second), paused: false) }
        measured.power = power
        page = RunFinish(.init(body: measured, now: at(2_372), signal: nil))
        #expect(!page.asksHowFar && !page.asksWatts && page.figures.first?.words == "20.0")
        #expect(!RunFinish(.init(body: run(.cycling, metres: 20_000, seconds: 2_372), now: at(2_372), signal: .good)).asksWatts)
    }

    @Test("A row on a machine: whole metres, the pace for 500 m and the strokes, and with the link gone the race waits")
    func machineRow() throws {
        var body = RunBody(runID: UUID(), activity: .rowing, isIndoor: true, plannedMetres: 5_000, startedAt: Self.start, distanceSource: .machine)
        body.race = RaceState(activity: .rowing, plannedMetres: 5_000, ghost: .init(kind: .lastTime, name: "Last time", raceSeconds: 1_370, distanceMetres: 5_000,
                                                                                    headStartMetres: 0))
        for second in stride(from: 10.0, through: 950, by: 10) {
            body.reach(second * 3_483.6 / 950, at: at(second))
            body.reachRace(at: at(second))
        }
        var reading = RunReading(body: body, now: at(950), signal: .good)
        reading.cadence = 28.4
        var page = RunNumbers(reading)
        #expect(page.distance == "3,483" && page.distanceHead == "m" && page.pace == "2:16" && page.paceHead == "Pace /500 m" && page.cadence == "28")
        #expect(page.splits.map(\.kilometre) == [1, 2, 3] && page.splits.allSatisfy { $0.time == "2:16" })
        let gap = try #require(page.gap)
        #expect(gap.name == "Last time" && gap.isInFront)
        // Ten seconds later nothing has been heard, and nobody has come nearer.
        body.race?.cutOff()
        page = RunNumbers(RunReading(body: body, now: at(960), signal: .lost))
        #expect(page.isReconnecting && page.gap?.name == "Reconnecting" && page.gap?.words == gap.words && page.distance == "3,483")
        body.finishPressedAt = at(960)
        let end = RunFinish(.init(body: body, now: at(960), signal: .lost))
        #expect(end.figures.first?.words == "3,483" && end.figures.first?.caption == "m")
    }

    /// Every kind there is, by distance, by time and with no target, and with a first fix that never moved.
    @Test("With no distance Save waits and no XP is shown, but for a gym bike, and the page always asks how far",
          arguments: Array(WorkoutRecordingKind.exercises.joined()), [nil, 0, 9.9] as [Double?])
    func savedOnceItSaysHowFar(kind: WorkoutRecordingKind, measured: Double?) {
        for planned in [nil, 2_000] as [Double?] {
            var body = run(kind.activity, isIndoor: kind.isIndoor, planned: planned, metres: measured, seconds: 1_200)
            body.finishPressedAt = at(1_200)
            body.figures = TrainPlayerFigures(schemaVersion: 1, scoringVersion: 1, instant: Self.start, bodyMassKilograms: 80, energyMultiplier: 1,
                                              trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: [])
            let worth = RunWorth(total: 9_000, bySkill: [.endurance: 9_000], next: nil)
            var page = RunFinish(.init(body: body, now: at(1_200), signal: .good, worth: worth))
            let isGymBike = kind.activity == .cycling && kind.isIndoor
            #expect(page.asksHowFar && page.canSave == isGymBike && page.total == (isGymBike ? "9,000" : nil))
            #expect((page.caption != nil) == isGymBike && page.skills.isEmpty == !isGymBike)
            #expect(page.figures.map(\.caption) == ["Time"] && (page.suggested == nil) == (planned == nil))
            body.typedMetres = 1_500
            page = RunFinish(.init(body: body, now: at(1_200), signal: .good, worth: worth))
            #expect(page.canSave && page.asksHowFar && page.total == "9,000" && page.figures.count == 2)
        }
    }

    @Test("A swim is asked for its metres, and then shows what it is worth")
    func aSwimIsAskedForItsMetres() {
        var body = run(.swimming, isIndoor: true, planned: nil, metres: nil, seconds: 0)
        body.finishPressedAt = at(1_680)
        body.figures = TrainPlayerFigures(schemaVersion: 1, scoringVersion: 1, instant: Self.start, bodyMassKilograms: 80, energyMultiplier: 1,
                                          trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: [])
        let worth = RunWorth(total: 9_000, bySkill: [.back: 2_000, .conditioning: 4_000, .shoulders: 2_000, .triceps: 1_000], next: nil)
        var page = RunFinish(.init(body: body, now: at(1_680), signal: nil, worth: worth))
        #expect(page.name == "Pool swim" && page.asksHowFar && !page.canSave && page.suggested == nil && page.unit == "m")
        #expect(page.figures.map(\.words) == ["28:00"] && page.total == nil && page.caption == nil)
        body.typedMetres = RunFinish.metres("1200", .swimming)
        page = RunFinish(.init(body: body, now: at(1_680), signal: nil, worth: worth))
        #expect(page.canSave && page.figures.map(\.words) == ["28:00", "2:20"] && page.total == "9,000" && page.caption == "XP waiting")
        // Those of a run first, and then the most first, the same every time.
        #expect(page.skills.map(\.skill) == [.conditioning, .back, .shoulders, .triceps])
    }

    @Test("One pressed by mistake is not saved")
    func nothingYet() {
        var body = run(.swimming, isIndoor: true, planned: nil, metres: nil, seconds: 0)
        (body.finishPressedAt, body.typedMetres) = (at(0), 1_000)
        #expect(!RunFinish(.init(body: body, now: at(0), signal: nil)).canSave)
    }

    @Test("A swim is told in metres and for 100 m, and a ride in kilometres an hour")
    func eachInItsOwnUnit() {
        var swim = run(.swimming, isIndoor: true, planned: 1_200, metres: nil, seconds: 0)
        swim.finishPressedAt = at(1_680)
        swim.typedMetres = RunFinish.metres("1200", .swimming)
        let swum = RunFinish(.init(body: swim, now: at(1_680), signal: nil))
        #expect(swim.typedMetres == 1_200 && swum.figures.map(\.words) == ["28:00", "2:20"] && swum.figures.last?.caption == "Pace /100 m")
        var ride = run(.cycling, isIndoor: true, planned: nil, metres: nil, seconds: 0)
        ride.finishPressedAt = at(1_800)
        ride.typedMetres = RunFinish.metres("14.2", .cycling)
        let ridden = RunFinish(.init(body: ride, now: at(1_800), signal: nil))
        #expect(ridden.name == "Gym bike" && ridden.unit == "km" && ridden.figures.map(\.words) == ["30:00", "28.4"] && ridden.figures.last?.caption == "km/h")
    }

    @Test("A row shows what it trains most first")
    func skillsOfARow() {
        var body = run(.rowing, isIndoor: true, planned: nil, metres: 5_000, seconds: 1_360)
        body.figures = TrainPlayerFigures(schemaVersion: 1, scoringVersion: ScoringVersion.v10.id, instant: Self.start, bodyMassKilograms: 80,
                                          energyMultiplier: 1, trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: [])
        let worth = RunWorth(total: 1_990, bySkill: [.calves: 50, .core: 50, .biceps: 50, .hamstrings: 100, .glutes: 200, .back: 250, .quads: 300,
                                                     .endurance: 990], next: nil)
        let page = RunFinish(.init(body: body, now: at(1_360), signal: .good, worth: worth))
        #expect(page.skills.map(\.skill) == [.endurance, .quads, .back, .glutes, .hamstrings, .biceps, .core, .calves])
    }

    @Test("On the way and at the finish each skill says from which level to which, and all of them how many")
    func fromLevelToLevel() {
        func kept(_ skill: Skill, _ xp: Int) -> XPForecastScoringContextPayload.Totals { .init(skill: skill.rawValue, earned: Double(xp), granted: 0, decayed: 0, muscleMemory: 0) }
        var body = run(.rowing, isIndoor: true, planned: nil, metres: 865, seconds: 343)
        body.figures = TrainPlayerFigures(schemaVersion: 1, scoringVersion: ScoringVersion.v10.id, instant: Self.start, bodyMassKilograms: 80, energyMultiplier: 1,
                                          trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil,
                                          totalsBefore: [kept(.conditioning, 2_060), kept(.quads, LevelCurve.xp(forLevel: 54) + 100)])
        let worth = RunWorth(total: 2_176, bySkill: [.conditioning: 1_971, .quads: 205], next: nil)
        let reading = RunReading(body: body, now: at(343), signal: .good, worth: worth), going = RunNumbers(reading), page = RunFinish(reading)
        #expect(going.skills == page.skills && going.skills.map(\.skill) == [.conditioning, .quads])
        #expect(page.skills.map(\.level) == [LevelCurve.level(forXP: 2_060), 54] && page.skills.map(\.newLevel) == [LevelCurve.level(forXP: 4_031), 54])
        #expect(page.skills.map(\.toPay) == ["+1,971", "+205"] && page.skills[1].newProgress > page.skills[1].progress)
        #expect(going.levelsUp == "\(LevelCurve.level(forXP: 4_031) - LevelCurve.level(forXP: 2_060)) levels up")
        #expect(RunCopy.levelsUp(1) == "1 level up" && RunCopy.levelsUp(0) == nil)
        // Before there is any XP they are there already, with nothing on them.
        let first = RunNumbers(.init(body: body, now: at(343), signal: .good, worth: RunWorth(total: 0, bySkill: [:], next: nil)))
        #expect(first.skills.count == 8 && first.levelsUp == nil && first.skills.allSatisfy { $0.level == $0.newLevel && $0.progress == $0.newProgress })
    }

    @Test("The skills of a run are always in the game's order")
    func skills() {
        var body = run(metres: 6_000, seconds: 2_008)
        body.figures = TrainPlayerFigures(schemaVersion: 1, scoringVersion: 1, instant: Self.start, bodyMassKilograms: 80, energyMultiplier: 1,
                                          trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: [])
        let worth = RunWorth(total: 36_426, bySkill: [.hamstrings: 5_181, .calves: 5_181, .quads: 5_181.2, .conditioning: 5_181.4, .endurance: 15_701, .core: 0.2],
                             next: nil)
        let page = RunFinish(.init(body: body, now: at(2_008), signal: .good, worth: worth))
        #expect(page.total == "36,426" && page.skills.map(\.skill) == [.endurance, .conditioning, .calves, .quads, .hamstrings])
        #expect(page.skills.first?.toPay == "+15,701")
    }

    // MARK: - Kinetics

    @Test("Nine Kinetics from 1,500 carried and 36,420 won")
    func ninekinetics() throws {
        let receipt = try Kinetics.forge(xp: 36_420, bankedUnits: 2 * Kinetics.unitsPerCoin + 1_500_000)
        let before = try #require(KineticCard(receipt, isForged: false)), after = try #require(KineticCard(receipt, isForged: true))
        #expect(before.title == "Next Kinetic" && before.words == "1,500 / 4,000 XP" && before.progress == 0.375 && !before.hasForged)
        #expect(after.title == "9 Kinetics" && after.words == "1,920 / 4,000 XP" && after.hasForged)
    }

    @Test("Too little for one carries on towards the next")
    func shortOfOne() throws {
        let receipt = try Kinetics.forge(xp: 2_428, bankedUnits: 900_000)
        let after = try #require(KineticCard(receipt, isForged: true))
        #expect(after.title == "Next Kinetic" && after.words == "3,328 / 4,000 XP" && !after.hasForged)
        #expect(KineticCard(receipt, isForged: false)?.words == "900 / 4,000 XP")
    }

    @Test("What is carried agrees with the XP above it, and is never a whole Kinetic that was not made",
          arguments: [(465.6, "466", "466 / 4,000 XP"), (465.4, "465", "465 / 4,000 XP"), (3_999.7, "4,000", "3,999 / 4,000 XP")])
    func carriedAsTheTotal(xp: Double, total: String, words: String) throws {
        let receipt = try Kinetics.forge(xp: xp, bankedUnits: 0), card = try #require(KineticCard(receipt, isForged: true))
        #expect(XPFormat.whole(xp) == total && card.words == words && !card.hasForged)
    }

    @Test("No receipt gives no card")
    func noReceipt() {
        #expect(KineticCard(nil, isForged: false) == nil)
    }
}
