import Foundation
import Testing

@testable import IronroadCore

/// Ten minutes is the longest that trains Conditioning, so a row set to exactly that must not waver into Endurance.
@Suite("A row of exactly ten minutes")
struct TenMinuteRowTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func row(from level: Int = 14) -> RunBody {
        let totals = [Skill.conditioning, .endurance, .back, .hamstrings, .core].map { skill in
            XPForecastScoringContextPayload.Totals(skill: skill.rawValue, earned: Double(LevelCurve.xp(forLevel: skill == .conditioning ? level : 30)) - 30,
                                                   granted: 0, decayed: 0, muscleMemory: 0)
        }
        let figures = TrainPlayerFigures(schemaVersion: 1, scoringVersion: ScoringVersion.v9.id, instant: start, bodyMassKilograms: 80, energyMultiplier: 1,
                                         trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: totals)
        var body = RunBody(runID: UUID(), activity: .rowing, isIndoor: true, plannedMetres: nil, plannedSeconds: 600, startedAt: start,
                           distanceSource: .machine, figures: figures)
        body.race = RaceState(activity: .rowing, plannedMetres: nil, ghost: nil,
                              levels: [.conditioning: level - 1, .endurance: 29, .back: 29, .hamstrings: 29, .core: 29])
        return body
    }

    /// Told once a second, by a player whose pace is never quite even.
    private func row(_ body: inout RunBody, seconds: Int, then: (RunPreviewFigures) -> Void) {
        var metres = 0.0
        for second in 1...seconds {
            let now = start + Double(second)
            metres += second < 140 ? 2.59 : 1.9 + 0.7 * sin(Double(second))
            body.reach(metres, at: now)
            guard case .figures(let worth) = RunPreview.read(body, at: now) else { continue }
            body.reachRace(at: now, isLooking: false, worth: worth)
            then(worth)
        }
    }

    @Test func itPaysConditioningAllTheWay() {
        var body = row(), leads: Set<Skill> = []
        row(&body, seconds: 599) { leads.insert($0.lead) }
        #expect(leads == [.conditioning])
        #expect(body.race?.stones.passed.contains { $0.skill == .conditioning } == true)
        #expect(body.race?.stones.passed.contains { $0.skill == .endurance } == false)
    }

    /// Quick for four minutes and slow from there on: what it foretells is what then happens.
    @Test func everyLevelToTheFinishIsForetoldFromTheLastHalfMinute() throws {
        var body = row(from: 3), metres = 0.0, foretold: [LevelAhead] = [], share = 0.0
        for second in 1...600 {
            let now = start + Double(second)
            metres += second <= 240 ? 3.2 : 2.8
            body.reach(metres, at: now)
            guard case .figures(let worth) = RunPreview.read(body, at: now) else { continue }
            body.reachRace(at: now, isLooking: false, worth: worth)
            if second == 280 {
                foretold = try #require(body.race).stones.ahead
                let strip = try #require(body.strip(at: now))
                share = strip.you
                #expect(strip.levels.filter { !$0.isPassed }.count == foretold.count && strip.levels.allSatisfy { (0...1).contains($0.at) })
                #expect(abs((body.flagMetres(at: now) ?? 0) - (240 * 3.2 + 360 * 2.8)) < 1)
            }
        }
        let came = try #require(body.race).stones.passed.filter { $0.atMetres > 240 * 3.2 + 40 * 2.8 }
        #expect(foretold.count > 1 && foretold.map { "\($0.skill) \($0.level)" } == came.map { "\($0.skill) \($0.level)" })
        for (said, was) in zip(foretold, came) { #expect(abs(said.atMetres - was.atMetres) < 8, "\(said.skill) \(said.level)") }
        // The line fills as the clock does, however quick the start was.
        #expect(abs(share - 280.0 / 600) < 0.005)
    }

    @Test func aLevelInASkillNoLongerPaidIsTakenBack() {
        var body = row()
        row(&body, seconds: 60) { _ in }
        let now = start + 61
        body.reachRace(at: now, isLooking: false, worth: .init(total: 500, bySkill: [.endurance: 500], lead: .endurance, nextLevel: nil))
        #expect(body.race?.stones.passed.map(\.skill) == [.endurance])
        body.reachRace(at: now, isLooking: false, worth: .init(total: 500, bySkill: [.conditioning: 500], lead: .conditioning, nextLevel: nil))
        #expect(body.race?.stones.passed.map(\.skill) == [.conditioning])
    }
}
