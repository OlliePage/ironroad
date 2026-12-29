import Foundation
import Testing
@testable import IronroadCore

/// Three medals at 6 km, 5:33, 5:38 and 5:41 a kilometre, and you at 5:35.
@Suite struct MedalGhostsTests {
    private static let start = Date(timeIntervalSince1970: 1_798_300_000)

    private static func run(_ id: String, _ pace: Double, metres: Double = 6_000) -> RunHistoryItem {
        RunHistoryItem(id: id, recordID: nil, title: "Run", startedAt: start - 86_400 * (pace - 300), activeSeconds: pace * metres / 1_000,
                       raceSeconds: pace * metres / 1_000, distanceMetres: metres, hasTrack: false, source: "health")
    }

    private static let history = [run("four", 350), run("gold", 333), run("silver", 338), run("bronze", 341)]
    private static let holders = GhostChoices.medals(from: history, target: .metres(6_000), kind: .running)?.holders ?? []

    private func ghost(_ row: GhostOffer.Row) -> Ghost? {
        GhostChoices.offers(from: Self.history, target: .metres(6_000), activity: .running, pace: 335, picked: "silver", now: Self.start, calendar: .current)
            .first { $0.row == row }.flatMap { GhostChoices.ghost(for: $0, track: nil, activity: .running) }
    }

    private func race(_ on: Set<Medal>, ghost: Ghost? = .pace(335, kit: .running), pace: Double = 335, seconds: Int = 0) -> RaceState {
        var race = RaceState(activity: .running, plannedMetres: 6_000, ghost: ghost, medals: MedalGhosts.make(Self.holders, on: on))
        for second in 0..<max(1, seconds) { read(&race, second + 1, pace) }
        return race
    }

    private func read(_ race: inout RaceState, _ second: Int, _ pace: Double) {
        race.read(metres: Double(second) / pace * 1_000, raceSeconds: Double(second), activeSeconds: Double(second), speed: 1_000 / pace)
    }

    @Test("Only what is switched on runs, by its own track, or at its average where there is none yet")
    func made() {
        #expect(Self.holders.map(\.effort.id) == ["gold", "silver", "bronze"])
        #expect(MedalGhosts.make(Self.holders, on: []).isEmpty)
        let track = ActivityTrackPayload(activeSeconds: 1_998, raceSeconds: 1_998, distanceMetres: 6_000, stepSeconds: 10, metres: [50, 100])
        let made = MedalGhosts.make(Self.holders, on: [.bronze, .gold], tracks: ["gold": track])
        #expect(made.map(\.medal) == [.gold, .bronze] && made[0].ghost.track == [50, 100] && made[1].ghost.track.isEmpty)
        #expect(made[0].ghost.metres(atRaceSeconds: 10, you: 0) == 50)
        #expect(abs(made[1].ghost.metres(atRaceSeconds: 341, you: 0) - 1_000) < 0.01)
    }

    @Test("Whoever you run with wears the medal, and is one figure")
    func withYou() {
        #expect(MedalGhosts.withYou(Self.holders, ghost: ghost(.best)) == .gold && MedalGhosts.withYou(Self.holders, ghost: ghost(.history)) == .silver)
        #expect(MedalGhosts.withYou(Self.holders, ghost: ghost(.setPace)) == nil && MedalGhosts.withYou(Self.holders, ghost: nil) == nil)
        let race = race([.gold, .silver], ghost: ghost(.best), seconds: 600), instant = race.instant(atRaceSeconds: 600)
        #expect(instant.ghosts.map(\.medal) == [.gold, .silver] && instant.ghosts.map(\.isMain) == [true, false])
        #expect(race.strip(instant, flagMetres: 6_000).ghost == nil && race.strip(instant, flagMetres: 6_000).medals.map(\.medal) == [.gold, .silver])
        // Nobody switched it on, and its name wears it all the same.
        var best = ghost(.best)
        best?.medal = .gold
        let alone = self.race([], ghost: best, seconds: 600)
        #expect(alone.medals.isEmpty && alone.instant(atRaceSeconds: 600).ghosts.map(\.medal) == [.gold])
    }

    @Test("Switched on at ten minutes, it is where its own run was then")
    func midRun() {
        var race = race([.gold], seconds: 600)
        let before = race.instant(atRaceSeconds: 600).medals
        race.race(medals: MedalGhosts.make(Self.holders, on: [.gold, .bronze]))
        let after = race.instant(atRaceSeconds: 600).medals
        #expect(after.first == before.first && after.last?.medal == .bronze)
        #expect(abs((after.last?.metres ?? 0) - 600_000 / 341) < 0.01)
        race.race(medals: [])
        #expect(race.instant(atRaceSeconds: 600).medals.isEmpty)
    }

    @Test("A closed app takes them up again, and a run from an older app has none")
    func kept() throws {
        let race = race([.gold, .bronze], seconds: 60)
        let data = try JSONEncoder().encode(race)
        #expect(try JSONDecoder().decode(RaceState.self, from: data) == race)
        var older = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let pacers = older.removeValue(forKey: "pacers")
        #expect(pacers != nil)
        #expect(try JSONDecoder().decode(RaceState.self, from: JSONSerialization.data(withJSONObject: older)).medals.isEmpty)
    }

    /// Ollie saw gold on the level's stone on the bar and beside the runner on the road.
    @Test("At every ten metres the road, the tabs, the strip, the figures and the chart agree about who is in front")
    func oneList() {
        var race = race(Set(Medal.allCases)), lifted = 0
        for second in 1...2_010 {
            read(&race, second, 335)
            guard second.isMultiple(of: 3) else { continue }
            let instant = race.instant(atRaceSeconds: Double(second)), strip = race.strip(instant, flagMetres: 6_000), places = strip.places(width: 342)
            let frame = JourneyFrame(instant, kit: .running, width: 402, height: 318)
            #expect(frame.ghosts.count + frame.edges.count == 4 && places.count == 3)
            for ghost in instant.medals {
                let gap = instant.gap(to: ghost), place = places.first { $0.id == ghost.medal }
                #expect(place.map { abs($0.x - 342 * ghost.metres / 6_000) < 0.5 || ghost.metres > 6_000 && $0.x == 342 } == true)
                if let lift = place?.lift, lift != 0 { #expect((lift < 0) == (gap < 0)); lifted += 1 }
                if let runner = frame.ghosts.first(where: { $0.ghost.medal == ghost.medal }) {
                    #expect(abs(gap) <= 48 && (runner.middle > frame.middle) == (gap < 0))
                } else {
                    #expect(abs(gap) > 47 && frame.edges.first { $0.ghost.medal == ghost.medal }?.side == (gap < 0 ? .ahead : .behind))
                }
            }
            #expect(Set(places.map { "\($0.x) \($0.lift)" }).count == 3)
            for side in [JourneyFrame.Side.behind, .ahead] {
                let rows = frame.edges.filter { $0.side == side && !$0.ghost.isMain }.sorted { abs($0.gap) < abs($1.gap) }.map(\.row)
                #expect(rows == Array(0..<rows.count))
            }
        }
        #expect(lifted > 0)
    }

    @Test("A medal is on the same side of a level on the road as on the strip")
    func besideAStone() {
        let race = race([.gold], pace: 335, seconds: 1_600)
        var instant = race.instant(atRaceSeconds: 1_600)
        let gold = instant.medals[0].metres
        for away in [-20.0, -4, 4, 20] {
            instant.stones = [.init(skill: .endurance, level: 62, atMetres: gold + away)]
            let frame = JourneyFrame(instant, kit: .running, width: 402, height: 318)
            #expect(frame.stones.first.map { ($0.middle > frame.ghosts.first { !$0.ghost.isMain }!.middle) == (away > 0) } == true)
        }
    }

    @Test("Going past one turns it over once, and says nothing")
    func passing() {
        // Behind all of them for five minutes, and then much quicker.
        var race = race([.silver], ghost: nil), metres = 0.0, turns = 0
        for second in 1...900 {
            metres += second < 300 ? 2.6 : 3.4
            race.read(metres: metres, raceSeconds: Double(second), activeSeconds: Double(second), speed: second < 300 ? 2.6 : 3.4)
            let instant = race.instant(atRaceSeconds: Double(second))
            if instant.medals[0].passedFor == 0 { turns += 1 }
            #expect(instant.inFrontFor == nil && instant.name == nil)
            #expect(race.instant(atRaceSeconds: Double(second) + 0.75).medals[0].passedFor == nil)
        }
        #expect(turns == 1)
        #expect(MedalTurn.width(at: 0) == 1 && abs(MedalTurn.width(at: 0.175) - 0.1) < 0.001 && abs(MedalTurn.width(at: 0.35) - 1) < 0.001 && MedalTurn.width(at: 0.7) == 1)
    }

    @Test("In the chart you are above a medal's line where you are in front of it, and with nobody there are no lines")
    func chart() {
        func body(_ ghost: Ghost?) -> RunBody {
            var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: 6_000, startedAt: Self.start, distanceSource: .gps)
            body.race = RaceState(activity: .running, plannedMetres: 6_000, ghost: ghost, medals: MedalGhosts.make(Self.holders, on: Set(Medal.allCases)))
            for second in 1...600 {
                body.reach(Double(second) / 335 * 1_000, at: Self.start + Double(second))
                body.reachRace(at: Self.start + Double(second))
            }
            return body
        }
        let now = Self.start + 600, paced = body(.pace(340, kit: .running)), yours = paced.raceChart(at: now)?.last?.value ?? 0
        let lines = paced.medalLines(at: now)
        #expect(lines.map(\.medal) == [.gold, .silver, .bronze])
        #expect(lines.map { yours > ($0.points.last?.value ?? 0) } == [false, true, true])
        #expect(body(ghost(.best)).medalLines(at: now).map(\.medal) == [.silver, .bronze])
        #expect(body(nil).medalLines(at: now).isEmpty && body(.justAhead(kit: .running)).medalLines(at: now).isEmpty)
    }

    @Test func marksAtTheEndsOfLinesNeverHideEachOther() {
        #expect(GapChart.apart([50, 52, 51], by: 19, within: 8...120) == [50, 88, 69])
        #expect(GapChart.apart([119, 10, 120], by: 19, within: 8...120) == [101, 10, 120])
    }

    @Test("What stands under Run with, for each number of runs there has been")
    func words() {
        func offer(_ runs: [RunHistoryItem], _ metres: Double) -> MedalOffer? { GhostChoices.medals(from: runs, target: .metres(metres), kind: .running) }
        #expect(RaceWords.medalsAt(offer(Self.history, 6_000)!, kind: .running) == "6 km")
        #expect(RaceWords.medalsAt(offer(Self.history, 15_000)!, kind: .running) == "From 6 km")
        let again = RaceWords.firstMedal(offer([Self.history[0]], 6_000)!.prompt!, activity: .running, kind: .running)
        #expect(again.first == "Run 6 km again" && again.second == "The faster of the two wins gold")
        let twice = RaceWords.firstMedal(offer([Self.history[0]], 9_000)!.prompt!, activity: .walking, kind: .walking)
        #expect(twice.first == "Walk any distance twice" && twice.second == "Your faster walk wins gold")
        #expect(offer([], 6_000) == nil)
    }
}
