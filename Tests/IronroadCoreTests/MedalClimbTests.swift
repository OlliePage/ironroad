import Foundation
import Testing
@testable import IronroadCore

private func run(_ id: String, day: Int, pace: Double) -> MedalEffort {
    MedalEffort(id: id, workoutID: id, startedAt: Date(timeIntervalSince1970: Double(day) * 86_400), raceSeconds: pace * 6, metres: 6_000)
}

/// Today's 6 km at 5:35, after others at these paces, the newest of them last.
private func win(after paces: [Double]) throws -> MedalWin {
    let others = paces.enumerated().map { run(DiaryFormat.trimmed($1, maximumDecimals: 1), day: $0, pace: $1) }
    return try #require(Medals(others + [run("today", day: 90, pace: 335)], kind: .running).win(ofWorkout: "today"))
}

// The boards `MedalBronze`, `MedalSilver`, `MedalGold` and `MedalFirst`.
private func bronze() throws -> MedalClimb { try MedalClimb(win: win(after: [321, 330, 337, 350, 340])) }
private func silver() throws -> MedalClimb { try MedalClimb(win: win(after: [333, 336, 350, 338])) }
private func gold() throws -> MedalClimb { try MedalClimb(win: win(after: [338, 341, 350, 336])) }
private func first() throws -> MedalClimb { try MedalClimb(win: win(after: [350])) }

private func held(_ frame: MedalClimb.Frame) -> [String?] { frame.steps.map(\.holder?.workoutID) }
private func near(_ point: MedalClimb.Point, _ x: Double, _ y: Double) -> Bool { abs(point.x - x) < 0.01 && abs(point.y - y) < 0.01 }

@Suite struct MedalClimbTests {
    @Test func takesAsLongAsTheBoards() throws {
        #expect(try [bronze(), silver(), gold(), first()].map(\.seconds) == [3.26, 4.0, 4.89, 4.89])
    }

    @Test func theStepsGoFromBeforeToAfter() throws {
        // Bronze, silver, gold.
        #expect(try held(bronze().frame(at: 0)) == ["337", "330", "321"])
        #expect(try held(bronze().frame(at: 9)) == ["today", "330", "321"])
        #expect(try held(silver().frame(at: 0)) == ["338", "336", "333"])
        #expect(try held(silver().frame(at: 9)) == ["336", "today", "333"])
        #expect(try held(gold().frame(at: 0)) == ["341", "338", "336"])
        #expect(try held(gold().frame(at: 1.5)) == ["338", "today", "336"])
        #expect(try held(gold().frame(at: 9)) == ["338", "336", "today"])
        for climb in try [bronze(), silver(), gold(), first()] {
            let after = Dictionary(uniqueKeysWithValues: climb.win.after.map { ($0.medal, $0.effort) })
            for step in climb.frame(at: climb.seconds).steps { #expect(step.holder == after[step.medal]) }
        }
    }

    @Test func aStepNobodyHoldsIsEmpty() throws {
        let climb = try first()
        #expect(held(climb.frame(at: 0)) == [nil, nil, nil])
        #expect(held(climb.frame(at: 9)) == [nil, nil, "today"])
        for tenth in 0...50 { #expect(climb.frame(at: Double(tenth) / 10).ghosts.isEmpty) }
        // Two held medals and nobody on the bronze step until silver steps down.
        let two = try MedalClimb(win: win(after: [330, 340, 350]))
        #expect(held(two.frame(at: 0)) == [nil, "340", "330"])
        #expect(held(two.frame(at: 9)) == ["340", "today", "330"])
    }

    /// Worked out by the boards' own script at the same moments.
    @Test func standsWhereTheBoardsHaveIt() throws {
        let bronze = try bronze(), silver = try silver(), gold = try gold()
        #expect(near(bronze.frame(at: 0.5).you, 13.871, 352))
        #expect(bronze.frame(at: 0.5).stride == 9)
        #expect(near(bronze.frame(at: 1).ghosts[0].feet, 60.738, 325.992))
        #expect(abs(bronze.frame(at: 1).ghosts[0].opacity - 0.5985) < 0.001)
        #expect(near(silver.frame(at: 1.5).you, 234, 280))
        #expect(near(silver.frame(at: 1.5).ghosts[1].feet, 156.755, 293.387))
        #expect(silver.frame(at: 1.5).ghosts.map(\.medal) == [.bronze, .bronze, .gold])
        #expect(near(gold.frame(at: 3).you, 344, 229.137))
        #expect(gold.frame(at: 3).fireworks.map(\.drawing) == [14, 5])
        let flying = try #require(gold.frame(at: 2.1).prize), landing = try #require(bronze.frame(at: 3).prize)
        #expect(near(flying.corner, 319.120, 134.052))
        #expect(abs(flying.turn - 0.9969) < 0.001)
        #expect(near(landing.corner, 22, 145.651))
        let spark = gold.frame(at: 3).sparks[0]
        #expect(near(spark.centre, 92.331, 167.372))
        #expect(gold.frame(at: 3).sparks.count == 30)
        #expect(abs(gold.frame(at: 4.8).scene - 0.15625) < 0.0001)
    }

    @Test func onlyGoldHasRaysAndFireworks() throws {
        for tenth in 0...50 {
            for climb in try [bronze(), silver()] {
                let frame = climb.frame(at: Double(tenth) / 10)
                #expect(frame.rays == 0 && frame.fireworks.isEmpty)
            }
        }
        #expect(try gold().frame(at: 3).rays > 0.9)
    }

    /// A tap goes straight to here: the medal and its words are all that is left.
    @Test func endsWithTheMedalAtTheMapsFoot() throws {
        for climb in try [bronze(), silver(), gold(), first()] {
            let end = climb.frame(at: .infinity)
            #expect(end == climb.frame(at: climb.seconds))
            #expect(end.scene == 0 && end.shade == 0 && end.words == 1 && end.settled == 1 && end.sparks.isEmpty)
            #expect(end.prize == .init(corner: .init(x: 22, y: 248), width: 46, turn: 1))
        }
    }

    @Test func tapsOnEachStepAndWithTheMedal() throws {
        #expect(try gold().cues.map(\.second) == [0.98, 1.47, 1.96, 2.51])
        #expect(try gold().cues.map(\.cue) == [.step, .step, .step, .medal])
        #expect(try bronze().cues.map(\.second) == [0.98, 1.53])
    }
}

@Suite struct MedalWordsTests {
    private func words(_ paces: [Double]) throws -> [String] {
        let win = try win(after: paces)
        return [MedalWords.title(win, kind: .running), MedalWords.story(win, kind: .running), MedalWords.rank(win)]
    }

    @Test func sayHowFarThePlayerHasCome() throws {
        #expect(try words([350]) == ["Gold, 6 km", "Your first medal at 6 km", "Fastest of 2"])
        #expect(try words([333, 336, 350, 338]) == ["Silver, 6 km", "Up from bronze last time", "Second fastest of 5"])
        #expect(try words([321, 330, 337, 350, 340]) == ["Bronze, 6 km", "Up from fourth last time", "Third fastest of 6"])
        #expect(try words([336, 350, 333]) == ["Silver, 6 km", "Down from gold last time", "Second fastest of 4"])
        #expect(try words([336, 337, 338, 339, 340, 341, 342, 343, 344, 344.2, 350, 344.5])[1] == "Fastest of 13")
        #expect(try words([336, 337, 338, 339, 340, 341, 342, 343, 344, 350, 344.5])[1] == "Up from tenth last time")
    }

    @Test func sayItInOneLineOnAWrist() throws {
        func short(_ paces: [Double]) throws -> String { MedalWords.short(try win(after: paces), kind: .running) }
        #expect(try short([333, 336, 350, 338]) == "6 km, up from bronze")
        #expect(try short([321, 330, 337, 350, 340]) == "6 km, up from fourth")
        #expect(try short([350]) == "6 km, your first medal")
        #expect(try short([336, 350, 333]) == "6 km, down from gold")
    }

    @Test func nameDistancesAsTheirRacesAre() {
        #expect(MedalWords.distance(6_500, kind: .running) == "6.5 km")
        #expect(MedalWords.distance(21_097.5, kind: .walking) == "Half marathon")
        #expect(MedalWords.distance(42_195, kind: .rowing) == "Marathon")
        #expect(MedalWords.distance(2_000, kind: .rowing) == "2,000 m")
        #expect(MedalWords.distance(750, kind: .swimming) == "750 m")
        #expect(MedalWords.distance(40_000, kind: .outdoorCycling) == "40 km")
    }

    @Test func pacesAreForTheUsualDistance() {
        let effort = MedalEffort(id: "a", workoutID: "a", startedAt: .distantPast, raceSeconds: 500, metres: 2_000)
        #expect(MedalWords.pace(effort, kind: .running) == "4:10")
        #expect(MedalWords.pace(effort, kind: .rowing) == "2:05")
        #expect(MedalWords.pace(effort, kind: .swimming) == "0:25")
        #expect(MedalWords.pace(effort, kind: .indoorCycling) == "14.4")
    }
}
