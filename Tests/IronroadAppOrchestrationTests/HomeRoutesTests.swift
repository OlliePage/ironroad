import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("What stands beside Home")
struct HomeRoutesTests {
    @Test("nothing opened leaves the page to choose")
    func nothingOpened() {
        #expect(HomeWork(opened: [], showsBreakdownBeside: true) == nil)
        #expect(HomeWork(opened: [.plan(day: .distantPast)], showsBreakdownBeside: true) == nil)
        #expect(HomeWork.opening(hasForecast: true, latestWorkoutID: "a") == .week(breakdown: nil))
        #expect(HomeWork.opening(hasForecast: false, latestWorkoutID: "a") == .workout(id: "a"))
        #expect(HomeWork.opening(hasForecast: false, latestWorkoutID: nil) == .energy)
    }

    @Test("a session opened from the week is chosen in it where the breakdown has room")
    func sessionInTheWeek() {
        #expect(HomeWork(opened: [.session(planID: "p")], showsBreakdownBeside: true) == .week(breakdown: "p"))
        #expect(HomeWork(opened: [.session(planID: "p")], showsBreakdownBeside: false) == .session(planID: "p", exerciseID: nil))
        #expect(HomeWork(opened: [.month, .session(planID: "p")], showsBreakdownBeside: true) == .session(planID: "p", exerciseID: nil))
        #expect(HomeWork(opened: [.session(planID: "p"), .sets(planID: "p", exerciseID: "e")], showsBreakdownBeside: true)
            == .session(planID: "p", exerciseID: "e"))
    }

    @Test("Back from a session leaves it chosen in a week with room for it, and otherwise uncovers Home")
    func backFromASession() {
        let session = HomeRoute.session(planID: "p"), sets = HomeRoute.sets(planID: "p", exerciseID: "e")
        for path in [[session], [session, sets]] {
            #expect(path.leavingSession(staysInWeek: true) == [session])
            #expect(path.leavingSession(staysInWeek: false).isEmpty)
        }
        for staysInWeek in [true, false] {
            #expect([.month, session].leavingSession(staysInWeek: staysInWeek) == [.month])
            #expect([.month, session, sets].leavingSession(staysInWeek: staysInWeek) == [.month])
        }
    }

    @Test("everything of the forecast's belongs to its card on the left")
    func cards() {
        #expect(HomeWork.month.isForecast && HomeWork.compare.isForecast && HomeWork.week(breakdown: nil).isForecast)
        #expect(!HomeWork.energy.isForecast && !HomeWork.workout(id: "a").isForecast)
        #expect(HomeWork.workout(id: "a").isWorkout && !HomeWork.energy.isWorkout)
    }

    // MARK: The day the week opens on

    private static let calendar = XPForecastCalendar(timeZone: TimeZone(identifier: "Europe/London")!)

    private func week(_ scenario: String = "mid") throws -> XPForecastPayload {
        let fixtures = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Apps/iOS/XPForecast/DemoFixtures/\(scenario)")
        let file = fixtures.standardizedFileURL.appending(path: "forecast-2026-10-04T23:00:00Z.json")
        return try APIJSONCoding.decode(XPForecastPayload.self, from: Data(contentsOf: file))
    }

    private func model(_ payload: XPForecastPayload?, on day: Int, offset: Int = 0) throws -> XPForecastWeekModel {
        let today = try #require(Self.calendar.calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: 12)))
        return XPForecastWeekModel(payload: payload, weekOffset: offset, today: today, calendar: Self.calendar)
    }

    @Test("a week with nothing on today opens on the next day with training")
    func opensOnTheNextTraining() throws {
        let model = try model(week(), on: 7)
        #expect(model.openingTile?.day.day == 8)
        #expect(model.openingTile?.sessions.first?.title == "Legs A")
    }

    @Test("a day with training on it, and a week that has no more, open on today")
    func opensOnToday() throws {
        #expect(try model(week(), on: 8).openingTile?.day.day == 8)
        #expect(try model(week(), on: 11).openingTile?.day.day == 11)
        #expect(try model(nil, on: 7).openingTile?.day.day == 7)
    }

    @Test("a week that has not been read, and is not this one, opens on its Monday")
    func opensOnMonday() throws {
        #expect(try model(nil, on: 7, offset: 1).openingTile?.day.day == 12)
    }

    @Test("a day says how many levels it brings, and does not call an unknown one nothing")
    func figures() throws {
        let figures = try model(week(), on: 7).tiles.map(\.figure)
        #expect(figures.count == 7)
        #expect(figures[0]?.hasPrefix("+") == true)
        #expect(figures[2] == nil)
        #expect(figures[3]?.hasPrefix("+") == true)
        #expect(figures[4] == "?")
        #expect(figures[6] == nil)
    }

    @Test("a session opens on the first exercise still waiting for a weight")
    func openingExercise() throws {
        let sessions = try week().sessions
        let upper = try #require(sessions.first { $0.planID == "plan-18" })
        let legs = try #require(sessions.first { $0.planID == "plan-03" })
        let run = try #require(sessions.first { $0.planID == "plan-04" })
        #expect(upper.openingExerciseID == upper.exercises.first { ($0.unweightedSetCount ?? 0) > 0 }?.exerciseID)
        #expect(upper.openingExerciseID != upper.exercises.first?.exerciseID)
        #expect(legs.openingExerciseID == legs.exercises.first?.exerciseID)
        #expect(run.openingExerciseID == nil)
    }
}
