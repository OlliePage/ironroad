import Foundation
import Testing
@testable import IronroadCore

/// Resting 55 and maximum 190 are made-up figures.
private let scale = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 55)
private let constants = ScoringVersion.current.cardio
private let start = Date(timeIntervalSince1970: 1_798_000_000)
private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
private func reading(_ second: Double, _ beats: Double) -> HeartRateReading { HeartRateReading(beats: beats, at: at(second)) }

private func trace(_ seconds: Int, _ beats: (Int) -> Double) -> HeartTrace {
    HeartTrace(readings: stride(from: 0, through: seconds, by: 5).map { .init(raceSeconds: Double($0), beats: beats($0)) }, pauses: [], raceSeconds: Double(seconds))
}

private func race(_ trace: HeartTrace) -> HeartRace? {
    HeartRace(against: .init(rider: .init(place: .kept(UUID()), kind: .lastTime, name: RaceWords.lastTime, startedAt: at(-86_400)), trace: trace),
              reference: scale, constants: constants, activity: .cycling)
}

/// Ridden second by second, with a reading every five that arrives two seconds late.
private struct Ride {
    var race: HeartRace
    var clock = ActiveClock(startedAt: start)
    var turns: [GhostTurn] = []
    var second = 0

    mutating func go(to end: Int, isSilent: Bool = false, movesEvery step: Int = 5, _ beats: (Int) -> Double) {
        while second < end {
            second += 1
            let measured = max(0, second - 2)
            if !isSilent, second == 1 || measured % 5 == 0 { race.hear(reading(Double(measured), beats(measured)), startedAt: start) }
            guard second % step == 0 || second == end else { continue }
            let before = race.state
            race.move(clock, at: at(Double(second)))
            if let turn = race.state.turn(since: before) { turns.append(turn) }
        }
    }

    func result(planned: Double? = 1_800) -> RaceResult? { race.result(clock, until: at(Double(second)), plannedSeconds: planned) }
}

private func ride(against beats: Double, for seconds: Int = 1_800) throws -> Ride { Ride(race: try #require(race(trace(seconds) { _ in beats }))) }

@Suite("A race by heart rate")
struct HeartRaceTests {
    @Test("Five beats more for half an hour is 95 seconds in front, and nobody went past anybody")
    func harder() throws {
        var ride = try ride(against: 150)
        ride.go(to: 1_800) { _ in 155 }
        #expect(abs(ride.race.gapSeconds - 94.7) < 1)
        #expect(ride.turns.isEmpty && ride.race.state.lead.isInFront == true)
    }

    @Test("Behind for five minutes and then harder, you go past it once")
    func passes() throws {
        var ride = try ride(against: 150)
        ride.go(to: 300) { _ in 140 }
        #expect(ride.race.gapSeconds < -15 && ride.turns.isEmpty)
        ride.go(to: 1_800) { _ in 160 }
        #expect(ride.race.gapSeconds > 0 && ride.turns == [.youPassed])
    }

    @Test("The very same heart as last time tells of no turn, and is level all the way")
    func same() throws {
        func beats(_ second: Int) -> Double { 120 + 30 * sin(Double(second) / 90) }
        var ride = Ride(race: try #require(race(trace(1_800, beats))))
        ride.go(to: 1_800, beats)
        #expect(ride.turns.isEmpty && abs(ride.race.gapSeconds) < 2)
    }

    @Test("Two minutes without a reading: nobody gets away, and after it the race is where it would have been")
    func silence() throws {
        var heard = try ride(against: 150), silent = heard
        heard.go(to: 1_000) { _ in 155 }
        silent.go(to: 600) { _ in 155 }
        silent.go(to: 700, isSilent: true) { _ in 155 }
        let gap = silent.race.gapSeconds
        silent.go(to: 720, isSilent: true) { _ in 155 }
        #expect(silent.race.state.isCutOff && silent.race.gapSeconds == gap && silent.turns.isEmpty)
        silent.go(to: 1_000) { _ in 155 }
        #expect(!silent.race.state.isCutOff && abs(silent.race.gapSeconds - heard.race.gapSeconds) < 1)
    }

    @Test("A pause earns nothing however fast the heart still is, and the ghost goes on")
    func pause() throws {
        var ride = try ride(against: 150)
        ride.go(to: 600) { _ in 150 }
        ride.clock.pause(at: at(600))
        ride.go(to: 660) { _ in 170 }
        #expect(ride.race.state.isPaused && abs(ride.race.gapSeconds + 60) < 1.5)
        ride.clock.resume(at: at(660))
        ride.go(to: 900) { _ in 150 }
        #expect(!ride.race.state.isPaused && abs(ride.race.gapSeconds + 60) < 1.5)
    }

    @Test("Two who have yet to set off are level, and one who sets off first is only that far in front")
    func waiting() throws {
        var ride = Ride(race: try #require(race(trace(1_800) { $0 < 120 ? 70 : 150 })))
        ride.go(to: 110) { _ in 70 }
        #expect(ride.race.gapSeconds == 0)
        ride.go(to: 160) { $0 < 130 ? 70 : 150 }
        #expect(ride.race.gapSeconds < -4 && ride.race.gapSeconds > -16)
    }

    @Test("A ghost whose ride was shorter goes on at its average")
    func longer() throws {
        var ride = try ride(against: 150, for: 600)
        ride.go(to: 1_200) { _ in 150 }
        #expect(abs(ride.race.gapSeconds) < 1.5)
    }

    @Test("With no reading in the first minute it is no race")
    func off() throws {
        let made = try ride(against: 150).race
        #expect(!made.isOff(at: 60) && made.isOff(at: 61))
        var late = made, early = made
        late.hear(reading(61, 150), startedAt: start)
        early.hear(reading(59, 150), startedAt: start)
        #expect(late.isOff(at: 62) && !early.isOff(at: 900))
    }

    @Test("Made again from its readings after the app was closed, it stands where it stood")
    func madeAgain() throws {
        var whole = try ride(against: 150)
        whole.go(to: 900) { _ in 156 }
        var again = try ride(against: 150).race
        again.take(whole.race.yours.readings)
        again.move(whole.clock, at: at(900))
        #expect(again.gapSeconds == whole.race.gapSeconds && again.state.passedAt == nil)
    }

    @Test("Nobody is raced on a ride that was hardly heard, too short, or never got going")
    func nobody() {
        #expect(race(trace(240) { _ in 150 }) == nil)
        #expect(race(trace(1_800) { _ in 60 }) == nil)
        #expect(race(HeartTrace(readings: [.init(raceSeconds: 5, beats: 150)], pauses: [], raceSeconds: 1_800)) == nil)
    }

    @Test("Every gym machine with a road is run by heart, and nothing outdoors is")
    func kinds() {
        let kinds = ActivityType.allCases.flatMap { [WorkoutRecordingKind(activity: $0, isIndoor: true), .init(activity: $0, isIndoor: false)] }
        #expect(Set(kinds.filter(\.racesHeart)) == Set(onMachines.map { WorkoutRecordingKind(activity: $0, isIndoor: true) }))
        #expect(kinds.allSatisfy { !$0.racesHeart || $0.keepsHeart && $0.hasRoad && $0.machine != nil })
    }
}

private let onMachines = [ActivityType.cycling, .rowing, .running, .walking]

@Suite("Moved by your heart, with nobody to race")
struct HeartAloneTests {
    private func alone(_ activity: ActivityType) -> Ride { Ride(race: HeartRace(alone: activity, reference: scale, constants: constants)) }

    @Test("At an ordinary effort you go at the ordinary speed of the machine, and there is no ghost, no gap and no winner", arguments: onMachines)
    func moves(activity: ActivityType) {
        // 70 per cent of the climb from 55 to 190.
        var ride = alone(activity)
        ride.go(to: 600) { _ in 149.5 }
        let instant = ride.race.state.instant(atRaceSeconds: 600), usual = JourneyKit.kit(for: activity).usualSpeed
        #expect(abs(instant.you - 600 * usual) < 4 * usual && !instant.isStanding)
        #expect(instant.ghosts.isEmpty && instant.name == nil && instant.gapWords == nil && !instant.isTie)
        #expect(ride.race.rider == nil && ride.race.itsAverage == nil && ride.race.gapSeconds == 0 && ride.turns.isEmpty)
        #expect(ride.result() == nil && ride.result(planned: nil) == nil && ride.race.yourAverage.map { abs($0 - 149.5) < 0.001 } == true)
    }

    @Test("Harder is faster, and at rest, in a pause or with no heart to hear you stand", arguments: onMachines)
    func stands(activity: ActivityType) {
        var hard = alone(activity), easy = hard, resting = hard
        hard.go(to: 300) { _ in 170 }
        easy.go(to: 300) { _ in 120 }
        resting.go(to: 300) { _ in 70 }
        func you(_ ride: Ride, _ second: Double) -> Double { ride.race.state.instant(atRaceSeconds: second).you }
        #expect(you(hard, 300) > 1.5 * you(easy, 300) && you(easy, 300) > 0 && you(resting, 300) == 0)
        hard.clock.pause(at: at(300))
        hard.go(to: 330) { _ in 170 }
        #expect(hard.race.state.isPaused && you(hard, 330) - you(hard, 300) < 10)
        easy.go(to: 330, isSilent: true) { _ in 120 }
        #expect(easy.race.state.isCutOff && easy.race.state.instant(atRaceSeconds: 330).isStanding)
    }

    @Test("Nobody is waited for after a minute of silence, and a heart first heard later still moves you")
    func late() {
        var ride = alone(.rowing)
        #expect(!ride.race.isOff(at: 60) && ride.race.isOff(at: 61))
        ride.second = 200
        ride.go(to: 260) { _ in 150 }
        #expect(!ride.race.isOff(at: 260) && ride.race.state.isMeasured && !ride.race.state.instant(atRaceSeconds: 260).isStanding)
    }
}

@Suite("How a race by heart rate ends")
struct HeartRaceResultTests {
    @Test("Three beats more are a win, two are a tie and so the ghost's", arguments: [
        (153.0, 57.0, false, false), (152, 38, true, true), (150, 0, true, true), (148, -38, true, true), (146, -76, true, false),
    ])
    func hard(beats: Double, gap: Double, ghostWon: Bool, isTie: Bool) throws {
        var ride = try ride(against: 150)
        ride.go(to: 1_800) { _ in beats }
        let result = try #require(ride.result()), heart = try #require(result.heart)
        #expect(abs(result.gapSeconds - gap) < 1 && result.ghostWon == ghostWon && result.isTie == isTie)
        #expect(abs(heart.needsSeconds - 54) < 0.001 && abs(heart.yourBeats - beats) < 0.001 && abs(heart.itsBeats - 150) < 0.001)
        #expect(result.wonBy == (ghostWon ? .ghost : .you))
    }

    @Test("Stopped before the time that was set, it is the ghost's however hard you worked")
    func stopped() throws {
        var ride = try ride(against: 150)
        ride.go(to: 1_500) { _ in 175 }
        let result = try #require(ride.result())
        #expect(result.gapSeconds > 54 && result.ghostWon && result.stop?.activeSeconds == 1_500)
        #expect(ride.result(planned: nil)?.ghostWon == false)
    }

    @Test("Under five minutes with no time set, or with too little of it heard, is no race")
    func none() throws {
        var short = try ride(against: 150)
        short.go(to: 240) { _ in 175 }
        #expect(short.result(planned: nil) == nil && short.result()?.ghostWon == true)
        var silent = try ride(against: 150)
        silent.go(to: 600) { _ in 175 }
        silent.go(to: 1_800, isSilent: true) { _ in 175 }
        #expect(silent.result() == nil)
    }

    @Test("The finish says what the road said")
    func theFinishIsTheRoad() throws {
        var random = SplitMix64(state: 29), raced = 0
        func unit() -> Double { Double(random.next() >> 11) / Double(1 << 53) }
        func wander() -> [Double] {
            var beats = 100 + 40 * unit()
            return (0...300).map { _ in beats = min(max(beats + 4 * (unit() - 0.48), 60), 185); return beats }
        }
        for pair in 0..<60 {
            let its = wander(), mine = wander(), seconds = 400 + 5 * Int(100 * unit())
            guard let race = race(trace(seconds) { its[$0 / 5] }) else { continue }
            raced += 1
            var ride = Ride(race: race)
            ride.go(to: seconds, movesEvery: 60) { mine[$0 / 5] }
            let result = try #require(ride.result(planned: nil))
            #expect(abs(result.gapSeconds - ride.race.gapSeconds) < 1, "pair \(pair)")
        }
        #expect(raced > 50)
    }

    private func words(_ beats: Double, to end: Int = 1_800) throws -> (lines: [String], page: GhostPage) {
        var ride = try ride(against: 150)
        ride.go(to: end) { _ in beats }
        let result = try #require(ride.result())
        let race = try #require(RaceEnd([result], before: GhostScore(ghost: 2, you: 1)))
        return (GhostWords.lines(race, .cycling), GhostPage(race, activity: .cycling, ran: nil, now: start, calendar: .current))
    }

    @Test("It is told in seconds and in beats, and never in metres")
    func told() throws {
        let won = try words(155), lost = try words(145), tied = try words(152), left = try words(155, to: 1_500)
        #expect(won.lines == ["You worked harder. You won by 1:35.", "Ghost 2, you 2."])
        #expect(won.page.line == "You worked harder, by 1:35" && won.page.gap == "Your heart 155, its heart 150")
        #expect(lost.lines.first == "Your ghost worked harder. It won by 1:35.")
        #expect(tied.lines.first == "You were 0:37 in front. Under 0:54 is a tie, and a tie is the ghost's.")
        #expect(tied.page.title == "Your ghost pipped you" && tied.page.line == "0:37 in it. Under 0:54 is a tie")
        #expect(left.lines.first == "Your ghost won. You stopped at 25:00 of 30:00.")
        for page in [won, lost, tied, left].map(\.page) {
            #expect(!(page.words + page.brief).contains { $0.contains(" m ") || $0.hasSuffix(" m") || $0.contains("km") || $0.contains("metre") }, "\(page.words)")
        }
    }
}

@Suite("An older ride from Apple Health")
struct HealthRideTests {
    @Test("A ride from Apple Health keeps its pauses, one with no end too, and nothing from after it")
    func fromHealth() {
        let readings = stride(from: -10.0, through: 700, by: 5).map { reading($0, 150) }
        let made = HeartTrace(startedAt: at(0), endedAt: at(600), readings: readings,
                              turns: [(at(550), true), (at(100), true), (at(160), false)])
        #expect(made.readings.first?.raceSeconds == 0 && made.readings.last?.raceSeconds == 600 && made.raceSeconds == 600)
        #expect(made.pauses == [100...160, 550...600] && made.canBeRaced)
    }
}

@Suite("How a race by heart rate is drawn")
struct HeartRoadDrawingTests {
    @Test("A ride is named by its day, and by its year only when it is nearly a year old")
    func rideNames() throws {
        var calendar = Calendar(identifier: .gregorian)
        (calendar.timeZone, calendar.locale) = (.gmt, Locale(identifier: "en_GB"))
        let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)))
        #expect(HeartWords.ride(now - 9 * 86_400, seconds: 1_800, now: now, calendar: calendar) == "23 Dec, 30:00")
        #expect(HeartWords.ride(now - 360 * 86_400, seconds: 600, now: now, calendar: calendar) == "6 Jan 2026, 10:00")
    }

    @Test("The ghost is on an iPhone's road until about where you win, and what is said there is in seconds", arguments: [
        (153.0, true), (155.5, true), (158, false), (147, true), (141, false),
    ])
    func seen(beats: Double, isSeen: Bool) throws {
        var ride = Ride(race: try #require(HeartRace(
            against: .init(rider: .init(place: .kept(UUID()), kind: .lastTime, name: RaceWords.lastTime, startedAt: at(-86_400)), trace: trace(1_800) { _ in 150 }),
            reference: scale, constants: constants, activity: .cycling, plannedSeconds: 1_800)))
        ride.go(to: 840) { _ in beats }
        let instant = ride.race.state.instant(atRaceSeconds: 840), frame = JourneyFrame(instant, kit: .cycling, width: 402, height: 352)
        #expect(frame.ghosts.isEmpty != isSeen, "\(ride.race.gapSeconds) s")
        #expect(instant.gapWords == HeartWords.gap(ride.race.gapSeconds) && instant.name == RaceWords.lastTime)
        #expect(instant.isTie == (ride.race.gapSeconds >= 0 && ride.race.gapSeconds < 54))
    }

    @Test("On each machine the ghost is beside you while it is close, and has left the road once you are well past a win", arguments: onMachines)
    func seenOnEach(activity: ActivityType) throws {
        func frame(_ beats: Double) throws -> JourneyFrame {
            var ride = Ride(race: try #require(HeartRace(
                against: .init(rider: .init(place: .kept(UUID()), kind: .lastTime, name: RaceWords.lastTime, startedAt: at(-86_400)), trace: trace(1_800) { _ in 150 }),
                reference: scale, constants: constants, activity: activity, plannedSeconds: 1_800)))
            ride.go(to: 840) { _ in beats }
            return JourneyFrame(ride.race.state.instant(atRaceSeconds: 840), kit: .kit(for: activity), width: 402, height: 352)
        }
        #expect(try !frame(153).ghosts.isEmpty && !frame(147).ghosts.isEmpty && frame(162).ghosts.isEmpty && frame(138).ghosts.isEmpty)
    }

    @Test("The words name what was done, and say what moves you with nobody to race")
    func wordsOfEach() {
        #expect(onMachines.map(HeartWords.alone) == ["Just the ride", "Just the row", "Just the run", "Just the walk"])
        #expect(HeartWords.nobodyYet(.rowing) == "No rows to race yet. Your heart rate moves you, and next time you race this one.")
    }

    @Test("Every word of it is told in time and beats", arguments: [(41.9, "+0:41"), (-8.2, "−0:08"), (0.4, "0:00"), (-0.9, "0:00"), (72, "+1:12")])
    func words(gap: Double, said: String) {
        #expect(HeartWords.gap(gap) == said)
        #expect(HeartWords.how(plannedSeconds: 1_800) == "Your heart rate moves you. Win by 0:54.")
    }
}
