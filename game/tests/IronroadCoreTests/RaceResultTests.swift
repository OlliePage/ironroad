import Foundation
import Testing
@testable import IronroadCore

/// Who won, by how much, and what is said of it. Losing is never left out.
@Suite("The end of a race")
struct RaceResultTests {
    private static let start = Date(timeIntervalSince1970: 1_798_394_400)
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func near(_ one: Double, _ other: Double, _ within: Double = 1) -> Bool { abs(one - other) <= within }

    /// A run at so many metres a second, ended with Finish. `slows` is put down after five minutes, in a pause of ten seconds.
    private static func run(_ speed: Double, seconds: Int, target: WorkoutTarget = .metres(5_000), ghost: Ghost?, medals: [MedalGhost] = [],
                            slows: Bool = false, after: (Int, Double)? = nil) -> RunBody {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: target.metres, plannedSeconds: target.seconds, startedAt: start,
                           distanceSource: .gps)
        body.race = RaceState(activity: .running, plannedMetres: target.metres, ghost: ghost, medals: medals)
        var metres = 0.0
        for second in 1...seconds {
            let now = start + Double(second)
            if slows, second == 300 {
                body.clock.pause(at: now)
                body.pauseRace(at: now)
                body.stepRace(isFaster: false, at: now)
            }
            if slows, second == 310 {
                body.clock.resume(at: now)
                body.resumeRace(at: now)
            }
            if slows, (300..<310).contains(second) { continue }
            metres += after.map { second > $0.0 ? $0.1 : speed } ?? speed
            body.reach(metres, at: now)
            body.reachRace(at: now)
        }
        body.finishPressedAt = start + Double(seconds)
        return body
    }

    private static func result(_ body: RunBody) throws -> RaceResult { try #require(body.raceResults(at: start + 9_000).first) }
    private static let five = Ghost.pace(300, kit: .running)

    private static func past(_ id: String, _ pace: Double, kind: GhostKind = .lastTime) -> Ghost {
        Ghost(kind: kind, name: "Last time", raceSeconds: pace * 5, distanceMetres: 5_000, headStartMetres: 9, runID: id)
    }

    @Test("The ghost is there first, and by how much is told by the clock and on the road")
    func lost() throws {
        // 3.2 m a second takes 1,562.5 s, and the ghost was home after 1,500.
        let result = try Self.result(Self.run(3.2, seconds: 1_563, ghost: Self.five))
        #expect(result.ghostWon && result.stop == nil && result.counts && result.share < 0.05)
        #expect(Self.near(result.gapSeconds, -62.5) && Self.near(result.gapMetres, -200, 4))
        let far = try Self.result(Self.run(2.9, seconds: 1_725, ghost: Self.five))
        #expect(far.share > 0.1 && far.joy > result.joy)
    }

    @Test("Home first is a win by the time at the line, however slowly you walked on")
    func won() throws {
        let result = try Self.result(Self.run(3.5, seconds: 2_000, ghost: Self.five, after: (1_430, 1)))
        #expect(!result.ghostWon && Self.near(result.gapSeconds, 71.4) && Self.near(result.gapMetres, 238, 4))
        // The same time as the ghost is no win.
        let tie = RaceResult(ghost: Self.five, gapSeconds: 0, gapMetres: 0, raceSeconds: 1_500)
        #expect(tie.ghostWon)
    }

    @Test("Stopped before the end the ghost runs on and wins, in front of you or not")
    func stopped() throws {
        let ahead = try Self.result(Self.run(3.6, seconds: 1_000, ghost: Self.five)), behind = try Self.result(Self.run(3, seconds: 1_000, ghost: Self.five))
        #expect(ahead.ghostWon && ahead.gapMetres > 0 && Self.near(ahead.stop?.metres ?? 0, 3_600))
        #expect(behind.ghostWon && Self.near(behind.gapMetres, -333, 2) && behind.stop?.target == .metres(5_000))
        let timed = try Self.result(Self.run(3.6, seconds: 600, target: .seconds(900), ghost: Self.five))
        #expect(timed.ghostWon && Self.near(timed.stop?.activeSeconds ?? 0, 600) && Self.near(timed.stop?.share ?? 0, 0.667, 0.01))
        // With nothing set, the race is as long as the run.
        let free = try Self.result(Self.run(3.6, seconds: 600, target: .none, ghost: Self.five))
        #expect(!free.ghostWon && free.stop == nil && Self.near(free.gapMetres, 160))
    }

    @Test("A ghost that was slowed is no win, and says by how much it was")
    func slowed() throws {
        let result = try Self.result(Self.run(3.6, seconds: 1_420, ghost: Self.five, slows: true))
        #expect(!result.ghostWon && !result.counts && result.change == .pace(from: 300, to: 305))
        let end = try #require(RaceEnd([result], before: GhostScore(ghost: 3, you: 1)))
        #expect(end.moment == .noWin && end.score == GhostScore(ghost: 3, you: 1))
        #expect(Self.page(end).by == "Ghost slowed by 5 s /km")
        #expect(GhostWords.change(.pace(from: 300, to: 330), .rowing) == "Ghost slowed by 15 s /500 m")
        #expect(GhostWords.change(.pace(from: 120, to: 3_600 / 28.5), .cycling) == "Ghost slowed by 1.5 km/h")
    }

    @Test("Nobody is raced by whoever stays just ahead, nor on a road with nobody on it")
    func nobody() {
        #expect(Self.run(3, seconds: 600, ghost: .justAhead(kit: .running)).raceResults(at: Self.start + 600).isEmpty)
        #expect(Self.run(3, seconds: 600, ghost: nil).raceResults(at: Self.start + 600).isEmpty)
    }

    @Test("Your ghost is beaten and gold is not, so the page is gold's")
    func medals() throws {
        let holders = [(Medal.gold, 270.0), (.silver, 290)].map { MedalGhost(medal: $0, ghost: Self.past($0.rawValue, $1, kind: .past(id: $0.rawValue))) }
        let results = Self.run(3.5, seconds: 1_430, ghost: Self.five, medals: holders).raceResults(at: Self.start + 1_430)
        #expect(results.map(\.ghostWon) == [false, true, false])
        let end = try #require(RaceEnd(results, before: GhostScore()))
        #expect(end.moment == .ghostWins && end.result.ghost.medal == .gold && !end.isMain && end.score == GhostScore(ghost: 0, you: 1))
        #expect(Self.page(end).title == "Gold made it look easy" && Self.page(end).also == "You beat your ghost and silver.")
        // Somebody who runs with gold has one figure on the road, and one result.
        var withGold = Self.past("gold", 270)
        withGold.medal = .gold
        #expect(Self.run(3.5, seconds: 1_430, ghost: withGold, medals: holders).raceResults(at: Self.start + 1_430).map(\.ghost.medal) == [.gold, .silver])
    }

    @Test("Both of them are told where it was, whatever its run did on the way")
    func ghostsClock() {
        // Ten seconds at 3 m a second, ten standing, and on.
        let track = [30.0, 30, 60, 90], ghost = Ghost(kind: .lastTime, name: "Last time", track: track, raceSeconds: 50, distanceMetres: 120, headStartMetres: 9)
        #expect(ghost.raceSeconds(atMetres: 30) == 10 && ghost.raceSeconds(atMetres: 45) == 25 && ghost.raceSeconds(atMetres: 120) == 50)
        #expect(ghost.raceSeconds(atMetres: 240) == 100)
        var joined = ghost
        joined.joined = .init(atRaceSeconds: 20, atMetres: 109)
        #expect(Self.near(joined.raceSeconds(atMetres: joined.metres(atRaceSeconds: 34, you: 0)), 34, 0.001))
    }

    // MARK: - The score

    private static func item(_ day: Double, _ pace: Double, hasTrack: Bool = true, wonBy: RaceWinner? = nil) -> RunHistoryItem {
        RunHistoryItem(id: "\(day)", recordID: nil, title: "Run", startedAt: start - day * 86_400, activeSeconds: pace * 5, raceSeconds: pace * 5,
                       distanceMetres: 5_000, hasTrack: hasTrack, source: "ironroad", wonBy: wonBy)
    }

    @Test("The score is worked out from the runs, and from what this device saw")
    func score() {
        // The newest first: 310 lost to 300, 300 beat 305, and 305 had nobody before it. One from another app raced nobody.
        let history = [Self.item(1, 310), Self.item(2, 300), Self.item(3, 299, hasTrack: false), Self.item(4, 305)]
        #expect(GhostScore(history, raced: [], before: Self.start) == GhostScore(ghost: 2, you: 0))
        let raced = [RacedRun(startedAt: Self.start - 86_400, ghostWon: false), RacedRun(startedAt: Self.start - 2 * 86_400, ghostWon: nil),
                     RacedRun(startedAt: Self.start - 3_600, ghostWon: true), RacedRun(startedAt: Self.start, ghostWon: true)]
        // Yesterday's was won against somebody else, the one before was no race, and this morning's is not with the server yet.
        #expect(GhostScore(history, raced: raced, before: Self.start) == GhostScore(ghost: 1, you: 1))
    }

    @Test("Where the list of runs says who won, every device has the same score, whatever it remembers itself")
    func oneScore() {
        // By pace alone it would be the other way round.
        let history = [Self.item(1, 290, wonBy: .ghost), Self.item(2, 300, wonBy: .nobody), Self.item(3, 299, wonBy: .ghost), Self.item(5, 305)]
        let watch = [RacedRun(startedAt: Self.start - 86_400, ghostWon: false), RacedRun(startedAt: Self.start - 2 * 86_400, ghostWon: true)]
        for raced in [[], watch] { #expect(GhostScore(history, raced: raced, before: Self.start) == GhostScore(ghost: 2, you: 0)) }
        // One that waited for a signal while another device ran on is counted too.
        let late = [RacedRun(startedAt: Self.start - 4 * 86_400, wonBy: .you)]
        #expect(GhostScore(history, raced: late, before: Self.start) == GhostScore(ghost: 2, you: 1))
    }

    @Test("Beating a ghost that has beaten you before is as loud as its own win, and any other win is a line")
    func moments() throws {
        let won = RaceResult(ghost: Self.past("a", 300), gapSeconds: 12, gapMetres: 40, raceSeconds: 1_488)
        let first = try #require(RaceEnd([won], before: GhostScore(ghost: 0, you: 2))), back = try #require(RaceEnd([won], before: GhostScore(ghost: 3, you: 1)))
        #expect(first.moment == nil && GhostWords.lines(first, .running) == ["You beat your ghost by 0:12.", "Ghost 0, you 3."])
        #expect(back.moment == .youWin && back.score == GhostScore(ghost: 3, you: 2))
        #expect(Self.page(back).words == ["You pipped it at the post", "By 0:12, 40 m in front of last time", "by 0:12", "40 m in front of it", "Last time, 12 December", "Ghost 3, you 2"])
        #expect(RaceEnd([], before: GhostScore()) == nil)
    }

    // MARK: - The words

    private static func page(_ end: RaceEnd) -> GhostPage {
        GhostPage(end, activity: .running, ran: Date(timeIntervalSince1970: 1_797_076_800), now: start, calendar: utc)
    }

    @Test("The page says who won, by how much, whose run it was and the score")
    func words() throws {
        func page(_ result: RaceResult) throws -> GhostPage { Self.page(try #require(RaceEnd([result], before: GhostScore(ghost: 2, you: 1)))) }
        let lost = RaceResult(ghost: Self.past("a", 300), gapSeconds: -41, gapMetres: -180, raceSeconds: 1_541)
        #expect(try page(lost).words == ["Your ghost had your number", "By 0:41, 180 m in front of you", "by 0:41", "180 m in front of you", "Last time, 12 December", "Ghost 3, you 1"])
        let stop = RaceResult.Stop(metres: 3_204, activeSeconds: 900, target: .metres(5_000), share: 0.64)
        let short = try page(RaceResult(ghost: Self.five, gapSeconds: 14, gapMetres: 50, raceSeconds: 900, stop: stop))
        #expect(short.title == "You stopped at 3.2 km" && short.line == "Your ghost ran on, 50 m behind you")
        #expect(short.by == "Your ghost ran on" && short.briefGap == "You were 50 m in front" && short.whose == "The pace you set, 5:00 /km")
        let still = try page(RaceResult(ghost: Self.five, gapSeconds: -3, gapMetres: -9, raceSeconds: 900, change: .pace(from: 285, to: 300)))
        #expect(still.also == "Ghost slowed by 15 s /km, and it still won." && still.score == "Ghost 2, you 1")
    }

    @Test("The more of the time it was won by, the louder it is told", arguments: [
        (0.009, "Your ghost pipped you", "You pipped it at the post"), (0.01, "Your ghost had your number", "You had its number"),
        (0.05, "Your ghost made it look easy", "You made it look easy"), (0.1, "Your ghost was long gone", "You ghosted your ghost"),
        (0.2, "It left you in the dust", "You left it in the dust"),
    ])
    func louder(_ share: Double, _ lost: String, _ won: String) throws {
        func title(_ side: Double, _ activity: ActivityType, _ medal: Medal? = nil) throws -> String {
            var ghost = Self.past("a", 300)
            ghost.medal = medal
            let result = RaceResult(ghost: ghost, gapSeconds: side * share * 1_000, gapMetres: side * 90, raceSeconds: 1_000)
            return GhostWords.title(try #require(RaceEnd([result], before: GhostScore(ghost: 1))), activity)
        }
        #expect(try title(-1, .running) == lost && title(1, .cycling) == won)
        // Nobody leaves dust on the water.
        let isFar = share == 0.2
        #expect(try title(-1, .rowing) == (isFar ? "It left you in its wake" : lost) && title(1, .swimming) == (isFar ? "You left it in your wake" : won))
        // At 36 points there is room for 28 letters.
        for medal in [nil, Medal.gold, .silver, .bronze] {
            #expect(try title(-1, .rowing, medal).count <= 28 && title(1, .rowing, medal).count <= 28)
        }
    }

    @Test("A row that was stopped says when, by the clock on the same page, and that the ghost went on")
    func stoppedRow() throws {
        let stop = RaceResult.Stop(metres: 865, activeSeconds: 343.7, target: .seconds(600), share: 0.573)
        let end = try #require(RaceEnd([RaceResult(ghost: Self.past("a", 300), gapSeconds: -90, gapMetres: -322, raceSeconds: 344, stop: stop)], before: GhostScore()))
        let page = GhostPage(end, activity: .rowing, ran: nil, now: Self.start, calendar: Self.utc)
        #expect(page.title == "You stopped at 5:43" && page.line == "Your ghost rowed on, 322 m ahead" && page.score == "Ghost 1, you 0")
        #expect(GhostWords.stoppedShort(stop, .rowing) == "You stopped at 5:43 of 10:00")
    }

    @Test("Where you stopped, the finish says who won and how far you were to go, in one line", arguments: stops)
    func stoppedShort(_ activity: ActivityType, _ stop: RaceResult.Stop, _ line: String) throws {
        let result = RaceResult(ghost: Self.five, gapSeconds: 14, gapMetres: 50, raceSeconds: stop.activeSeconds, stop: stop)
        let end = try #require(RaceEnd([result], before: GhostScore(ghost: 2, you: 1)))
        #expect(GhostWords.lines(end, activity) == [line, "Ghost 3, you 1."])
    }

    private static let stops: [(ActivityType, RaceResult.Stop, String)] = [
        (.running, .init(metres: 3_204, activeSeconds: 900, target: .metres(5_000), share: 0.64), "Your ghost won. You stopped at 3.2 of 5 km."),
        (.rowing, .init(metres: 1_250, activeSeconds: 300, target: .metres(2_000), share: 0.625), "Your ghost won. You stopped at 1,250 of 2,000 m."),
        (.running, .init(metres: 3_204, activeSeconds: 720, target: .seconds(900), share: 0.8), "Your ghost won. You stopped at 12:00 of 15:00."),
    ]

    @Test("The next race is against the run that beat you, as it was before it was slowed")
    func rematch() {
        let body = Self.run(3, seconds: 600, ghost: Self.past("a", 300), slows: true), results = body.raceResults(at: Self.start + 600)
        let next = results.first.map { Rematch(body, against: $0) }
        #expect(next?.runID == "a" && next?.pace == nil && next?.target == .metres(5_000) && next?.kind == body.kind)
        let paced = Self.run(3, seconds: 600, ghost: Self.five)
        #expect(paced.raceResults(at: Self.start + 600).first.map { Rematch(paced, against: $0).pace } == .some(300))
    }

    // MARK: - The party

    @Test("The bigger the gap, the more laps, and it cheers in its place for as long as anybody looks")
    func party() throws {
        let close = GhostParty(winner: .ghost, joy: 0.25, width: 201, height: 180), wild = GhostParty(winner: .ghost, joy: 1, width: 201, height: 180)
        #expect(close.laps == 1 && wild.laps == 3 && close.cues.map(\.cue) == [.pass, .arrive] && close.frame(at: 0).words == 0)
        for party in [close, wild] {
            for second in stride(from: party.arrives + 0.2, to: 60, by: 0.37) {
                let frame = party.frame(at: second), winner = try #require(frame.figures.last)
                #expect(winner.isGhost && winner.x == 125 && winner.lift >= 0 && frame.words == 1 && frame.figures.first?.pose == .beaten)
                if case .cheers = winner.pose {} else { Issue.record("Its arms are down at \(second)") }
            }
        }
        #expect(close.frame(at: 20).confetti.count < wild.frame(at: 20).confetti.count && close.frame(at: 5).fireworks.isEmpty)
        #expect(stride(from: 0, to: 9, by: 0.5).contains { !wild.frame(at: wild.arrives + $0).fireworks.isEmpty })
        // It goes past you at the moment that is felt.
        let pass = close.cues[0].second
        #expect(Self.near(close.frame(at: pass).figures.last?.x ?? 0, 54, 1))
        // On the Watch its hands stay in the picture, and the clock's corner stays empty.
        let small = GhostParty(winner: .ghost, joy: 1, width: 208, height: 94, corner: .init(width: 64, height: 32))
        for second in stride(from: small.arrives, to: 40, by: 0.21) {
            let frame = small.frame(at: second)
            #expect(frame.figures.allSatisfy { 16 + 67 + $0.lift <= 94 && $0.x + 26 < 144 })
            #expect(frame.confetti.allSatisfy { $0.x <= 144 || $0.up <= 62 } && frame.fireworks.allSatisfy { $0.x < 100 })
        }
        let nobody = GhostParty(winner: .nobody, joy: 1, width: 201, height: 180).frame(at: 3)
        #expect(nobody.confetti.isEmpty && nobody.figures.allSatisfy { $0.pose == .stands } && nobody.words == 1)
    }
}
