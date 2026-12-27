import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// The page as it is measured on each iPad: 13-inch on its side, 11-inch, mini,
/// then the same three upright.
private let pages: [CGSize] = [
    CGSize(width: 1_214, height: 877), CGSize(width: 1_048, height: 679), CGSize(width: 971, height: 589),
    CGSize(width: 870, height: 1_221), CGSize(width: 684, height: 1_061), CGSize(width: 594, height: 984)
]

@Suite("Plan week layout")
struct PlanWeekLayoutTests {
    private static func parts(_ layout: PlanPageLayout) -> [CGRect] {
        [layout.navigation, layout.strip, layout.day, layout.routines, layout.foot]
    }

    @Test("On every iPad the whole page is in view, and no part covers another", arguments: pages)
    func fits(size: CGSize) {
        let layout = PlanPageLayout.make(size: size)
        let page = CGRect(origin: .zero, size: size)
        #expect(!layout.scrolls)
        #expect(layout.viewport == page)
        #expect(layout.contentHeight == size.height)
        let parts = Self.parts(layout)
        for (index, part) in parts.enumerated() {
            #expect(page.contains(part), "\(part)")
            for other in parts[(index + 1)...] { #expect(!part.intersects(other), "\(part) \(other)") }
        }
        #expect(layout.day.height >= 320)
        #expect(layout.routines.height >= 320)
    }

    @Test("The routines stand beside the week where there is the width for both")
    func beside() {
        #expect(pages.map { PlanPageLayout.make(size: $0).isBeside } == [true, true, true, false, false, false])
        let wide = PlanPageLayout.make(size: pages[0])
        #expect(wide.routines == CGRect(x: 790, y: 0, width: 424, height: 877))
        #expect(wide.strip == CGRect(x: 0, y: 58, width: 772, height: 172))
        #expect(wide.day == CGRect(x: 0, y: 244, width: 772, height: 553))
        #expect(wide.foot == CGRect(x: 0, y: 811, width: 772, height: 66))
    }

    @Test("A window too short for both panes scrolls them between the week and the totals")
    func short() {
        let size = CGSize(width: 620, height: 590)
        let layout = PlanPageLayout.make(size: size)
        #expect(layout.scrolls)
        #expect(layout.viewport.minY == layout.strip.maxY + PlanPageLayout.gap)
        #expect(layout.viewport.maxY == layout.foot.minY - PlanPageLayout.gap)
        #expect(layout.foot.maxY == size.height)
        #expect(layout.contentHeight == layout.routines.maxY - layout.viewport.minY)
        #expect(layout.contentHeight > layout.viewport.height)
        // The routines show under the day, so that it can be seen there is more.
        #expect(layout.routines.minY < layout.viewport.maxY)
    }

    @Test("Upright, a search goes up over the day, so that what it finds is in view above the on-screen keyboard",
          arguments: [(pages[3], 420), (pages[4], 330), (pages[5], 320), (CGSize(width: 620, height: 820), 330)] as [(CGSize, CGFloat)])
    func searching(size: CGSize, covered: CGFloat) {
        let layout = PlanPageLayout.make(size: size), searching = layout.searching(covered: covered)
        #expect(searching.coversDay && !layout.coversDay)
        #expect(searching.routines.minY == layout.day.minY)
        #expect(searching.routines.maxY == size.height - covered - PlanPageLayout.gap)
        #expect(searching.routines.height >= 240)
        #expect(!searching.scrolls && searching.contentHeight == size.height)
        // The week stays where it was, and a day of it can still be chosen or dropped on.
        #expect(searching.strip == layout.strip && searching.navigation == layout.navigation && !searching.coversWeek)
    }

    @Test("In a wide but low window a search goes up over the week as well",
          arguments: [(CGSize(width: 645, height: 679), 385), (CGSize(width: 645, height: 640), 340)] as [(CGSize, CGFloat)])
    func searchingInALowWindow(size: CGSize, covered: CGFloat) {
        let searching = PlanPageLayout.make(size: size).searching(covered: covered)
        #expect(searching.coversDay && searching.coversWeek)
        #expect(searching.routines == CGRect(x: 0, y: 0, width: 645, height: size.height - covered - PlanPageLayout.gap))
        #expect(searching.routines.height >= 240)
    }

    @Test("Nothing moves for a hardware keyboard's low bar, a floating keyboard, or with the routines beside the week")
    func searchingInPlace() {
        for size in pages + [CGSize(width: 620, height: 590)] {
            let layout = PlanPageLayout.make(size: size)
            for covered in [0, 55, 80] { #expect(layout.searching(covered: CGFloat(covered)) == layout) }
            if layout.isBeside { #expect(layout.searching(covered: 400) == layout) }
        }
    }

    @Test("Nothing has a size below nothing in a window of no size")
    func empty() {
        let layout = PlanPageLayout.make(size: .zero)
        #expect(Self.parts(layout).allSatisfy { $0.width >= 0 && $0.height >= 0 })
    }
}

@Suite("Plan week drag")
struct PlanDragTests {
    private let days = week()

    @Test("A ticked routine takes everything ticked along, and any other goes alone")
    func cargo() {
        #expect(PlanDrag.routine("push", picked: ["push", "pull"], pickedPast: ["swim"])
            == .adding(routineIDs: ["push", "pull"], pastSessionIDs: ["swim"]))
        #expect(PlanDrag.routine("legs", picked: ["push"], pickedPast: ["swim"]) == .adding(routineIDs: ["legs"], pastSessionIDs: []))
        #expect(PlanDrag.pastSession("swim", picked: ["push"], pickedPast: ["swim"])
            == .adding(routineIDs: ["push"], pastSessionIDs: ["swim"]))
        #expect(PlanDrag.pastSession("run", picked: ["push"], pickedPast: ["swim"]) == .adding(routineIDs: [], pastSessionIDs: ["run"]))
        let both = PlanDrag.routine("push", picked: ["push"], pickedPast: ["swim"])
        #expect(both.carries(routineID: "push") && both.carries(pastSessionID: "swim") && !both.carries(routineID: "pull"))
    }

    @Test("Only a day that can be planned takes it, and a session is not moved to its own day")
    func landing() {
        let adding = PlanDrag.adding(routineIDs: ["push"], pastSessionIDs: [])
        #expect(days.map(adding.canLand) == [false, false, true, true, true, true, true])
        let moving = PlanDrag.moving(planID: "plan", from: days[2].day.start)
        #expect(days.map(moving.canLand) == [false, false, false, true, true, true, true])
        // One left behind on a day that is over can still be done later in the week.
        let slipped = PlanDrag.moving(planID: "plan", from: days[0].day.start)
        #expect(days.map(slipped.canLand) == [false, false, true, true, true, true, true])
    }

    @Test("A day is given only what it does not have yet, which the same routine planned there before does not count for")
    func arrival() {
        let old = PlanWeekWordsTests.session("old", routineID: "push"), new = PlanWeekWordsTests.session("new", routineID: "push")
        let swim = PlanWeekWordsTests.session("swim", routineID: "past-swim")
        let adding = PlanDrag.adding(routineIDs: ["push"], pastSessionIDs: ["past-swim"])
        #expect(adding.waiting(for: week([old])[2], before: ["old"]) == adding)
        #expect(adding.waiting(for: week([old, new])[2], before: ["old"]) == .adding(routineIDs: [], pastSessionIDs: ["past-swim"]))
        #expect(adding.waiting(for: week([old, new, swim])[2], before: ["old"]) == nil)
        let moving = PlanDrag.moving(planID: "old", from: days[3].day.start)
        #expect(moving.waiting(for: week([new])[2], before: ["old"]) == moving)
        #expect(moving.waiting(for: week([old])[2], before: ["old"]) == nil)
    }

    @Test("It is the same once it has been carried")
    func survivesTheTrip() throws {
        for drag in [PlanDrag.moving(planID: "plan", from: today), .adding(routineIDs: ["push"], pastSessionIDs: ["swim"])] {
            #expect(try JSONDecoder().decode(PlanDrag.self, from: JSONEncoder().encode(drag)) == drag)
        }
    }
}

@Suite("Plan week folders")
struct PlanFoldersTests {
    private let folders = [(key: "f1", rows: 3), (key: "f2", rows: 2), (key: "none", rows: 3), (key: "past", rows: 4)]

    @Test("Folders open from the top for as long as their rows fit under every heading",
          arguments: [(576, ["f1", "f2", "none"]), (575, ["f1", "f2"]), (330, ["f1"]), (300, ["f2"]), (100, ["f1"])]
            as [(CGFloat, [String])])
    func openAtFirst(height: CGFloat, open: [String]) {
        #expect(PlanFolders.openAtFirst(folders, headings: 4, height: height) == Set(open))
    }

    @Test("Two columns share the folders, in order, the shorter one first")
    func columns() {
        let sides = PlanFolders.columns(folders)
        #expect(sides.left == ["f1", "past"])
        #expect(sides.right == ["f2", "none"])
    }
}

@Suite("Plan week words")
struct PlanWeekWordsTests {
    fileprivate static func session(_ title: String, routineID: String? = nil, levels: Int = 0,
                                    complete: Bool = true) -> XPForecastSessionPayload {
        XPForecastSessionPayload(
            planID: title, routineID: routineID, title: title, plannedAt: today, day: "2026-10-07",
            xp: 0, skills: [], muscleMemoryXP: 0, powerBefore: 1, powerAfter: 1, totalLevelBefore: 1, totalLevelAfter: 1 + levels,
            levelUps: levels == 0 ? [] : [.init(skill: "back", from: 1, to: 1 + levels)], nextLevels: [], kineticsForged: 0, topSkill: nil,
            coverage: .init(exerciseCount: 2, estimatedExerciseCount: complete ? 2 : 1, isComplete: complete, notEstimated: complete ? [] : [
                .init(exerciseTitle: "Nordic Curl", reason: "Not yet known to the road", exerciseIndex: 1, setIndex: nil)
            ]),
            assumptions: [], exercises: [], activities: [.init(title: "Running", xp: 58_021, skills: [])], scoringContext: nil)
    }

    private func tile(_ sessions: [XPForecastSessionPayload]) -> XPForecastWeekModel.Tile { week(sessions)[2] }

    @Test("A day says the levels it brings, or that they are not known")
    func levels() {
        #expect(PlanDayText.levels(tile([Self.session("Legs A", levels: 5)])) == "+5")
        #expect(PlanDayText.levels(tile([Self.session("Upper", complete: false)])) == "?")
        #expect(PlanDayText.levels(tile([Self.session("Upper", levels: 2, complete: false)])) == "+2")
        #expect(PlanDayText.levels(tile([Self.session("Walk")])) == nil)
        #expect(PlanDayText.levels(tile([])) == nil)
    }

    @Test("Two sessions are named on their day, and more are counted")
    func titles() {
        let names = ["5 km easy", "Mobility flow", "Legs A"].map { Self.session($0) }
        #expect(PlanDayText.titles(tile(Array(names.prefix(2)))) == ["5 km easy", "Mobility flow"])
        #expect(PlanDayText.titles(tile(names)) == ["3 sessions"])
    }

    @Test("A session's card lists what has an estimate, then what has none and why")
    func lines() {
        let lines = PlanSessionLine.lines(for: Self.session("Mixed", complete: false))
        #expect(lines.map(\.title) == ["Running", "Nordic Curl"])
        #expect(lines.map(\.detail) == ["", "Not yet known to the road"])
        #expect(lines.map(\.xp) == [58_021, nil])
    }
}

/// Monday 5 to Sunday 11 October 2026, on the Wednesday, with these planned for today.
private func week(_ sessions: [XPForecastSessionPayload] = []) -> [XPForecastWeekModel.Tile] {
    let standing = XPForecastStandingPayload(power: 1, totalLevel: 1, skills: [])
    let nothing = XPForecastScenarioPayload(end: standing, xpEarned: 0, xpEarnedBySkill: [], atrophy: 0, atrophyBySkill: [],
                                            kineticsForged: 0)
    let monday = today.addingTimeInterval(-2 * 86_400), calendar = XPForecastCalendar(timeZone: TimeZone(identifier: "UTC")!)
    let payload = XPForecastPayload(
        asOf: today, from: calendar.day(containing: monday).start, to: calendar.day(containing: monday.addingTimeInterval(7 * 86_400)).start,
        timeZone: "UTC", periodStart: standing, now: standing, rest: nothing, plan: nothing, sessions: sessions, actualDays: [],
        nextPower: nil, nextLevellingPlanID: nil, milestone: nil, assumptions: [], kineticsBalance: 0, kineticsRemainderXP: 0)
    return XPForecastWeekModel(payload: payload, calendar: calendar).tiles
}

/// Noon on Wednesday 7 October 2026.
private let today = Date(timeIntervalSince1970: 1_791_374_400)
