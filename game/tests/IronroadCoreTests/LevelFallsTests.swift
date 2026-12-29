import Foundation
import Testing

@testable import IronroadCore

private let day: Double = 86_400
private let fed = Date(timeIntervalSince1970: 1_700_000_000)
private func at(_ days: Double) -> Date { fed.addingTimeInterval(days * day) }

@Suite("Levels lost")
struct LevelFallsTests {
    /// A fifth of the way through level 56.
    private let best56 = 0.8 * Double(LevelCurve.xp(forLevel: 56)) + 0.2 * Double(LevelCurve.xp(forLevel: 57))

    private func award(_ id: String, _ xp: Double, on date: Date) -> ProjectionEntry {
        .derivedAward(DerivedAwardEntry(id: id, occurredAt: date, scoringVersion: 1, xpBySkill: [.chest: xp], source: "test"))
    }

    private func fold(_ stream: [ProjectionEntry], since: Date?) throws -> Projection.Accumulator {
        try Projection.folded(stream: stream, versions: ScoringVersion.registry,
                              decaySpeeds: [.init(startsAt: at(-100), speed: .normal)], levelFallsSince: since)
    }

    /// `record` is where its sessions are looked up, which is `stream` unless a test says otherwise.
    private func falls(_ stream: [ProjectionEntry], since: Date = .distantPast, to date: Date, record: [ProjectionEntry]? = nil) throws -> [LevelFall] {
        let fold = try fold(stream, since: since)
        return LevelFall.all(in: try fold.snapshot(evaluateDecayThrough: date), of: fold, stream: record ?? stream, at: date)
    }

    private func chest(_ stream: [ProjectionEntry], at date: Date) throws -> SkillTotals {
        try #require(try fold(stream, since: nil).snapshot(evaluateDecayThrough: date).totals[.chest])
    }

    // MARK: - What is noted

    @Test("Every level on the way down is noted once, highest first")
    func everyLevel() throws {
        let stream = [award("a", best56, on: fed)]
        let falls = try falls(stream, to: at(84))
        let left = try chest(stream, at: at(84)).level
        #expect(falls.map(\.level) == Array(stride(from: 56, to: left, by: -1)))
        #expect(falls.map(\.day) == falls.map(\.day).sorted())
        #expect(falls.allSatisfy { $0.lastTrainedAt == fed && $0.trainedAgainAt == nil })
    }

    @Test("No level lost before the day it starts is ever named")
    func onlyFromTheStart() throws {
        let stream = [award("a", best56, on: fed)]
        let since = Date(timeIntervalSince1970: (at(28).timeIntervalSince1970 / day).rounded(.down) * day)
        let held = try chest(stream, at: since).level, left = try chest(stream, at: at(84)).level
        #expect(held < 56 && held > left)
        #expect(try falls(stream, since: since, to: at(84)).map(\.level) == Array(stride(from: held, to: left, by: -1)))
        #expect(try fold(stream, since: nil).snapshot(evaluateDecayThrough: at(84)).levelFalls.isEmpty)
        #expect(LevelFall.since(LevelFall.announcedFrom.addingTimeInterval(-day)) == LevelFall.announcedFrom)
    }

    @Test("A fall has the same name whenever it is read")
    func sameNameEachRead() throws {
        let stream = [award("a", best56, on: fed)]
        let all = try falls(stream, to: at(60)).map(\.id)
        for days in stride(from: 7.0, to: 60, by: 0.7) {
            let early = try falls(stream, to: at(days)).map(\.id)
            #expect(early == Array(all.prefix(early.count)))
        }
    }

    @Test("The sessions it asks for win the level back, and one fewer does not")
    func sessionsAreEnough() throws {
        // The large session is older than the last five, so it is not what is asked for.
        let recent = (0..<5).map { award("s\($0)", 2_000, on: at(Double($0) - 5)) }
        let stream = [award("a", best56 - 10_000, on: at(-20))] + recent
        let now = at(28)
        let falls = try falls(stream, to: now)
        #expect(falls.count > 1)
        for fall in falls {
            let count = try #require(fall.sessionsToWinBack)
            func level(after sessions: Int) throws -> Int {
                try chest(stream + (0..<sessions).map { award("z\(10 + $0)", 2_000, on: now) }, at: now).level
            }
            #expect(try level(after: count) >= fall.level)
            #expect(try level(after: count - 1) < fall.level)
        }
    }

    @Test("Trained again, it says when, and asks for nothing once the level is back")
    func trainedAgain() throws {
        let fall = try #require(try falls([award("a", best56, on: fed)], to: at(20)).first)
        let after = try falls([award("a", best56, on: fed), award("b", 40_000, on: at(20))], to: at(20.1))
        #expect(after.first?.id == fall.id)
        #expect(after.first?.trainedAgainAt == at(20))
        #expect(after.first?.sessionsToWinBack == nil)
    }

    // MARK: - The page

    private func payload(_ levels: [Skill: Int], _ falls: [LevelFall]) -> SkillsPayload {
        SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: levels[$0] ?? 10, earnedXP: 0, grantedXP: 0, totalXP: 0,
                  xpToNextLevel: nil, progress: 0)
        }, totalLevel: Skill.allCases.reduce(0) { $0 + (levels[$1] ?? 10) }, levelFalls: falls)
    }

    private func fell(_ skill: Skill, _ levels: ClosedRange<Int>, untrained: Double = 24, again: Date? = nil, sessions: Int? = 2) -> [LevelFall] {
        levels.reversed().enumerated().map { index, level in
            LevelFall(skill: skill, day: 100 + index, level: level, lastTrainedAt: at(-untrained), trainedAgainAt: again,
                      sessionsToWinBack: sessions)
        }
    }

    private func page(_ levels: [Skill: Int], _ falls: [LevelFall], told: Set<String> = []) -> LevelsLost? {
        LevelsLost(payload(levels, falls), now: fed) { told.contains($0.id) }
    }

    @Test("One level: what fell, why, what wins it back, and the total")
    func one() throws {
        let lost = try #require(page([.chest: 68], fell(.chest, 69...69)))
        let row = try #require(lost.rows.first)
        #expect(LevelsLostCopy.title(lost) == "CHEST FELL TO 68")
        #expect(row.from == 69 && row.to == 68)
        #expect(LevelsLostCopy.why(row) == "No chest work for 24 days.")
        #expect(LevelsLostCopy.winsBack(row) == "Two hard chest sessions win it back.")
        #expect(lost.totalLevelBefore == lost.totalLevel + 1)
    }

    @Test("Several share one page, the worst first, and nothing is left out")
    func several() throws {
        let lost = try #require(page([.chest: 65, .back: 68, .prayer: 20], fell(.prayer, 21...21) + fell(.back, 69...71) + fell(.chest, 66...69)))
        #expect(lost.rows.map(\.skill) == [.chest, .back, .prayer])
        #expect(LevelsLostCopy.title(lost) == "8 LEVELS LOST")
        #expect(lost.totalLevelBefore == lost.totalLevel + 8)
        #expect(lost.fallIDs.count == 8)
        #expect(LevelsLostCopy.why(lost.rows[2]) == "No mindful minutes for 24 days.")
    }

    @Test("A level lost and won back the same day is told once, as both")
    func wonBackSameDay() throws {
        let falls = fell(.chest, 69...69, again: fed.addingTimeInterval(-3_600), sessions: nil)
        let lost = try #require(page([.chest: 69], falls))
        #expect(LevelsLostCopy.title(lost) == "CHEST FELL TO 68")
        #expect(LevelsLostCopy.winsBack(lost.rows[0]) == "You have won it back.")
        #expect(LevelsLostCopy.why(lost.rows[0]) == "No chest work for 23 days.")
        #expect(lost.totalLevelBefore == lost.totalLevel)
        #expect(page([.chest: 69], falls, told: lost.fallIDs) == nil)
    }

    @Test("Partly won back, it still shows the whole fall and asks for what is left")
    func partlyBack() throws {
        let lost = try #require(page([.chest: 67], fell(.chest, 66...69, sessions: 5)))
        #expect(lost.rows[0].from == 69 && lost.rows[0].to == 65)
        #expect(LevelsLostCopy.winsBack(lost.rows[0]) == "Five hard chest sessions win both back.")
        #expect(lost.totalLevelBefore == lost.totalLevel + 2)
    }

    @Test("Only what has not been told is on the next page")
    func onlyTheNew() throws {
        let falls = fell(.chest, 68...69)
        let lost = try #require(page([.chest: 67], falls, told: [falls[0].id]))
        #expect(lost.rows[0].from == 68 && lost.rows[0].to == 67)
        #expect(page([.chest: 67], falls, told: Set(falls.map(\.id))) == nil)
        #expect(page([.chest: 67], []) == nil)
    }

    @Test("With no session in the record it names the work and no number")
    func noSession() throws {
        let counted = try falls([award("a", best56, on: fed)], to: at(28), record: [])
        #expect(!counted.isEmpty && counted.allSatisfy { $0.sessionsToWinBack == nil })

        for (skill, long) in [(Skill.chest, "Chest work wins it back."), (.prayer, "Mindful minutes win it back."),
                              (.flexibility, "Stretching wins it back.")] {
            let row = try #require(page([skill: 20], fell(skill, 21...21, sessions: nil))?.rows.first)
            #expect(LevelsLostCopy.winsBack(row) == long)
            #expect(LevelsLostCopy.shortWinsBack(row) == "Train it to win it back")
        }
        let two = try #require(page([.chest: 20], fell(.chest, 21...22, sessions: nil))?.rows.first)
        #expect(LevelsLostCopy.winsBack(two) == "Chest work wins both back.")
    }

    @Test("A count is never none and never endless")
    func countsAreBounded() throws {
        #expect(XPForecast.repeats(remaining: 0.001, rate: 5_000) == 1)
        #expect(XPForecast.repeats(remaining: 9_000, rate: 0) == nil)
        #expect(XPForecast.repeats(remaining: 9_000, rate: .leastNonzeroMagnitude) == nil)
        let row = try #require(page([.chest: 68], fell(.chest, 69...69, sessions: 4_812))?.rows.first)
        #expect(LevelsLostCopy.winsBack(row) == "Over 99 hard chest sessions win it back.")
        #expect(LevelsLostCopy.shortWinsBack(row) == "Over 99 hard sessions to win back")
    }

    @Test("An answer from an older server has no levels lost, and a newer one survives the wire")
    func wire() throws {
        let sent = payload([.chest: 68], fell(.chest, 69...69))
        let read = try JSONDecoder().decode(SkillsPayload.self, from: JSONEncoder().encode(sent))
        #expect(read.levelFalls == sent.levelFalls)
        let old = SkillsPayload(skills: sent.skills, totalLevel: sent.totalLevel)
        #expect(try JSONDecoder().decode(SkillsPayload.self, from: JSONEncoder().encode(old)).levelFalls == nil)
    }
}
