import Foundation
import IronroadCore
import Testing

/// The Watch has one list and no search, so what is wanted now stands at its head.
struct TrainHomeOrderTests {
    private static let now = Date(timeIntervalSince1970: 1_798_455_600)
    private static let london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private static func home(planned: [TrainPlannedToday]?) -> TrainHomePayload {
        let cards = ["push", "pull", "legs", "arms"].map {
            TrainRoutineCard(routineID: $0, title: $0, folderTitle: nil, source: "hevy", exerciseCount: 1, setCount: 3, minutes: nil, lastXP: nil,
                             lastDoneAt: nil, skills: [], templateIDs: [], inReach: [], recordInReach: nil)
        }
        return TrainHomePayload(schemaVersion: 1, parts: TrainParts([.lift]), suggested: cards[1], routines: cards, planned: planned)
    }

    private static func plan(_ routineID: String?, at date: Date = now) -> TrainPlannedToday {
        TrainPlannedToday(planID: "plan-\(routineID ?? "gone")", routineID: routineID, title: routineID ?? "Gone", xp: nil, plannedAt: date)
    }

    private static func order(_ home: TrainHomePayload, new: Set<String> = []) -> [String] {
        home.listed(new: new, now: now, calendar: london).map(\.routineID)
    }

    @Test("What is planned for today comes first and in its order, and without a plan the suggested one")
    func todaysPlanIsFirst() {
        #expect(Self.order(Self.home(planned: [Self.plan("legs"), Self.plan("push")])) == ["legs", "push", "pull", "arms"])
        #expect(Self.order(Self.home(planned: [])) == ["pull", "push", "legs", "arms"])
        #expect(Self.order(Self.home(planned: nil)) == ["pull", "push", "legs", "arms"])
        // Each once, whatever is planned twice or has gone.
        #expect(Self.order(Self.home(planned: [Self.plan("legs"), Self.plan(nil), Self.plan("legs")])) == ["legs", "push", "pull", "arms"])
    }

    @Test("What is new stands straight after them")
    func newIsNext() {
        #expect(Self.order(Self.home(planned: [Self.plan("legs")]), new: ["arms", "legs"]) == ["legs", "arms", "push", "pull"])
        #expect(Self.order(Self.home(planned: []), new: ["arms"]) == ["pull", "arms", "push", "legs"])
    }

    @Test("A list kept since yesterday says nothing of today's plan")
    func yesterdaysPlan() {
        let home = Self.home(planned: [Self.plan("legs", at: Self.now.addingTimeInterval(-86_400))])
        #expect(Self.order(home) == ["pull", "push", "legs", "arms"])
        #expect(home.plan(of: "legs", now: Self.now, calendar: Self.london) == nil)
        #expect(Self.home(planned: [Self.plan("legs")]).plan(of: "legs", now: Self.now, calendar: Self.london)?.planID == "plan-legs")
    }
}
