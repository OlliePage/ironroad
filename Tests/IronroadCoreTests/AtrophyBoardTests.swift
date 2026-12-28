import Foundation
import Testing
@testable import IronroadCore

@Suite("What Home says about atrophy")
struct AtrophyBoardTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    /// Monday 28 December 2026, 12:41.
    private let now = Date(timeIntervalSince1970: 1_798_461_660)
    private func day(_ days: Int, hour: Int = 18) -> Date {
        calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now))!.addingTimeInterval(Double(hour) * 3_600)
    }
    private func fades(_ drops: Int...) -> SkillFading {
        SkillFading(level: 40, peakLevel: 41, decayStartsAt: now, dropsAt: drops.first.map { day($0) },
                    laterDropsAt: drops.dropFirst().map { day($0) }, now: now)!
    }
    private func workout(_ id: String, _ skills: [Skill], levels: [Skill] = []) -> HoldingWorkout {
        .init(id: "routine:\(id)", title: id, skills: skills, lastDoneAt: nil,
              levelUps: levels.map { .init(skill: $0.rawValue, from: 40, to: 41) })
    }
    private func plan(_ workout: HoldingWorkout, on days: Int) -> HoldingPlan {
        .init(id: "plan-\(workout.title)", plannedAt: day(days), workout: workout, topSkill: nil)
    }
    private func board(_ fading: [Skill: SkillFading], _ workouts: [HoldingWorkout], planned: [HoldingPlan] = []) -> AtrophyBoard {
        .init(fading: fading, answer: .init(workouts: workouts, planned: planned), now: now, calendar: calendar)
    }

    @Test("Nothing planned: every skill in atrophy, the soonest first, and a level up is not counted as saved as well")
    func nothingPlanned() {
        let full = workout("Full", [.chest, .back, .core], levels: [.chest, .quads])
        let board = board([.chest: fades(9), .back: fades(), .conditioning: fades(0), .forearms: fades(0)], [full, workout("Run", [.conditioning])])
        #expect(board.uncovered == [.forearms, .conditioning, .chest, .back] || board.uncovered == [.conditioning, .forearms, .chest, .back])
        #expect(board.line == "2 drop today")
        #expect(board.suggestions.map(\.workout.title) == ["Full", "Run"])
        #expect(board.suggestions[0].worth.levelWords == "2 level ups" && board.suggestions[0].worth.savedWords == "saves 1")
        #expect(board.suggestions[1].worth.levelWords == nil && board.suggestions[1].worth.savedWords == "Saves 1")
    }

    @Test("A planned workout takes its skills out of the list, and the others are suggested for the rest only")
    func planned() {
        let push = workout("Push", [.chest, .triceps]), pull = workout("Pull", [.back, .chest])
        let board = board([.chest: fades(3), .triceps: fades(5), .back: fades(4)], [push, pull], planned: [plan(push, on: 0)])
        #expect(board.uncovered == [.back])
        #expect(board.planned.map(\.skills) == [[.chest, .triceps]])
        #expect(board.suggestions.map(\.workout.title) == ["Pull"] && board.suggestions[0].skills == [.back])
        #expect(board.line == "Back drops Friday")
    }

    @Test("A skill that drops before its planned day still warns; one that drops on that day does not")
    func tooLate() {
        let push = workout("Push", [.chest])
        #expect(board([.chest: fades(1)], [push], planned: [plan(push, on: 3)]).line == "Chest drops tomorrow")
        #expect(board([.chest: fades(3)], [push], planned: [plan(push, on: 3)]).line == "All planned")
    }

    @Test("A plan that saves nothing in atrophy is left out, and two that save the same skill count it once")
    func plansThatDoNotMatter() {
        let push = workout("Push", [.chest]), again = workout("Again", [.chest]), legs = workout("Legs", [.quads])
        let board = board([.chest: fades(5)], [], planned: [plan(again, on: 2), plan(legs, on: 0), plan(push, on: 1)])
        #expect(board.planned.map(\.plan.workout.title) == ["Push"])
    }

    @Test("Another day counts the levels lost before it, and puts each skill in one place")
    func laterDay() {
        let fading: [Skill: SkillFading] = [.chest: fades(0, 1, 9), .back: fades(2), .core: fades(0)]
        let levels: [Skill: Int] = [.chest: 55, .back: 58, .core: 33]
        func visit(_ days: Int) -> AtrophyVisit {
            .init(paid: [.chest, .core, .quads], levelUps: [.init(skill: "core", from: 32, to: 34), .init(skill: "quads", from: 49, to: 50)],
                  levels: levels, fading: fading, on: day(days), now: now, calendar: calendar)
        }
        let today = visit(0), wednesday = visit(2)
        #expect(today.dropsFirst.isEmpty)
        #expect(today.saved.map(\.skill) == [.chest] && today.saved[0].level == 55)
        #expect(today.still.map(\.skill) == [.back])
        #expect(today.levelUps.map(\.gained) == [2, 1])
        #expect(Set(wednesday.dropsFirst.map { "\($0.skill) \($0.from)-\($0.to)" }) == ["chest 55-53", "core 33-32"])
        #expect(wednesday.saved.map(\.level) == [53] && wednesday.saved[0].dropsAt == day(9))
        #expect(wednesday.still.map(\.level) == [58])
    }
}
