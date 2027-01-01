import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Your routines, from the week and from TRAIN")
struct ChooserModelTests {
    /// Monday 28 December 2026, at noon.
    private static let now = Date(timeIntervalSince1970: 1_798_459_200)
    private static let calendar = XPForecastCalendar(timeZone: TimeZone(identifier: "Europe/London")!)

    private static func estimate(_ xp: Double, of count: Int = 6, estimated: Int = 6) -> XPForecastRoutineEstimatePayload {
        .init(xp: xp, coverage: .init(exerciseCount: count, estimatedExerciseCount: estimated, isComplete: count == estimated, notEstimated: []),
              topSkill: estimated == 0 ? nil : "chest")
    }

    /// Push, Pull and Legs in a folder, and Circuit in none.
    private static func library(_ xp: [String: Double] = ["push": 8_000, "pull": 6_000, "legs": 9_000, "circuit": 2_000], week: Double? = 50_000)
        -> XPForecastRoutineLibraryPayload {
        func routine(_ id: String) -> XPForecastRoutineSummaryPayload {
            .init(id: id, title: id.capitalized, revision: nil, exerciseCount: 6, estimate: xp[id].map { estimate($0) }, isFromHevy: id != "circuit",
                  isNewerInHevy: id == "legs")
        }
        return .init(fetchedAt: now, problem: nil, folders: [
            .init(folderID: 4, title: "Split", routines: ["push", "pull", "legs"].map(routine)),
            .init(folderID: nil, title: "No folder", routines: [routine("circuit")]),
        ], weekXP: week, weekKinetics: 12, weekKineticsRemainderXP: 1_000)
    }

    private static func card(_ id: String, daysAgo: Double?, folder: Int? = 4) -> TrainRoutineCard {
        .init(routineID: id, title: id.capitalized, folderTitle: folder == nil ? nil : "Split", source: folder == nil ? "ironroad" : "hevy",
              exerciseCount: 6, setCount: 18, minutes: 50, lastXP: nil, lastDoneAt: daysAgo.map { now.addingTimeInterval(-$0 * 86_400) },
              skills: ["back"], templateIDs: [], inReach: ["chest", "back", "biceps"].map { .init(skill: $0, from: 40, to: 41) },
              isFromHevy: folder != nil, isNewerInHevy: id == "legs", folderID: folder)
    }

    private static func plan(_ id: String, _ routineID: String?, _ title: String, xp: Double? = 8_000, hours: Double = 5, past: String? = nil) -> TrainPlannedToday {
        .init(planID: id, routineID: routineID, title: title, xp: xp, plannedAt: now.addingTimeInterval(hours * 3_600), pastSessionID: past)
    }

    /// Most recent first, as the server sends it. Legs were done longest ago.
    private static func home(_ planned: [TrainPlannedToday]? = [], suggested: String? = nil) -> TrainHomePayload {
        let cards = [card("circuit", daysAgo: 1, folder: nil), card("pull", daysAgo: 2), card("push", daysAgo: 4), card("legs", daysAgo: 9)]
        return .init(schemaVersion: 1, parts: TrainParts([.lift]), suggested: cards.first { $0.routineID == suggested }, routines: cards,
                     folders: [.init(folderID: 4, title: "Split", count: 3)], planned: planned)
    }

    private static let past = XPForecastPastSessionListPayload(sessions: [
        .init(id: "workout:a", source: .workout, title: "Old push", occurredAt: now.addingTimeInterval(-20 * 86_400), exerciseCount: 5,
              activeSeconds: nil, distanceMetres: nil, estimate: estimate(7_000)),
        .init(id: "activity:run", source: .activity, title: "Running", occurredAt: now.addingTimeInterval(-3 * 86_400), exerciseCount: nil,
              activeSeconds: 1_800, distanceMetres: 5_000, estimate: estimate(3_000)),
        .init(id: "activity:yoga", source: .activity, title: "Yoga", occurredAt: now.addingTimeInterval(-4 * 86_400), exerciseCount: nil,
              activeSeconds: 1_800, distanceMetres: nil, estimate: estimate(500)),
    ], days: 90)

    private static func model(_ way: ChooserWay = .training, home: TrainHomePayload? = home(), library: XPForecastRoutineLibraryPayload? = library(),
                              past: XPForecastPastSessionListPayload? = past, ticked: Set<ChooserPick>? = nil, search: String = "",
                              newIDs: Set<String> = []) -> ChooserModel {
        ChooserModel(way: way, home: home, library: library, past: past, ticked: ticked, search: search, newIDs: newIDs, now: now, calendar: calendar)
    }

    private static func rows(_ model: ChooserModel) -> [ChooserModel.Row] { model.groups.flatMap(\.rows) }
    private static func row(_ model: ChooserModel, _ pick: ChooserPick) throws -> ChooserModel.Row { try #require(rows(model).first { $0.id == pick }) }

    @Test("Both ways in have the same folders, names, order and XP, and only the words, the ticks and the button differ")
    func theSameListBothWays() {
        let planning = Self.model(.planning(day: Self.now), newIDs: ["pull"]), training = Self.model(newIDs: ["pull"])
        #expect(planning.groups.map(\.id) == ["f4", "none", "past"] && training.groups.map(\.id) == planning.groups.map(\.id))
        #expect(planning.groups.map(\.title) == ["Split", "No folder", "Past sessions"] && training.groups.map(\.title) == planning.groups.map(\.title))
        #expect(planning.groups.map(\.summary) == ["3 routines", "1 routine", "3 sessions"])
        #expect(training.groups.map(\.summary) == ["3 routines · 1 ticked", "1 routine", "3 sessions"])
        let theirs = Self.rows(planning), ours = Self.rows(training)
        #expect(theirs.map(\.title) == ["Push", "Pull", "Legs", "Circuit", "Old push", "Running", "Yoga"] && ours.map(\.title) == theirs.map(\.title))
        #expect(theirs.map(\.xpText) == ["≈ 8,000", "≈ 6,000", "≈ 9,000", "≈ 2,000", "≈ 7,000", "≈ 3,000", "≈ 500"] && ours.map(\.xpText) == theirs.map(\.xpText))
        #expect(theirs[0].meta == "6 exercises" && theirs[4].meta == "Tue 8 Dec · 5 exercises" && ours.map(\.meta) == theirs.map(\.meta))
        for marks in [\ChooserModel.Row.isFromHevy, \.isNew, \.isNewer, \.hasPage, \.isEstimated] {
            #expect(theirs.map { $0[keyPath: marks] } == ours.map { $0[keyPath: marks] })
        }
        #expect(theirs.map(\.isFromHevy) == [true, true, true, false, false, false, false] && theirs.map(\.hasPage) == [true, true, true, true, true, false, false])
        #expect(theirs[1].isNew && theirs[2].isNewer && ours.map(\.topSkill) == theirs.map(\.topSkill))

        #expect(planning.topLine == "ADD TO MONDAY 28" && planning.button == "Add to Monday" && planning.goesBack && !planning.canPress)
        #expect(planning.weekHead == "THIS WEEK" && training.weekHead == "THIS WEEK")
        #expect(Self.model(.planning(day: Self.now.addingTimeInterval(7 * 86_400))).weekHead == "THAT WEEK")
        #expect(training.topLine == "TRAIN NOW" && training.button == "START" && !training.goesBack && training.canPress)
        #expect(planning.ticked.isEmpty && planning.opensAt == nil && theirs.allSatisfy { !$0.isTicked && $0.reason == nil && !$0.isPlanned })
        #expect(planning.xp == "≈ 0" && planning.week == "≈ 50,000" && planning.weekKinetics == "+12" && planning.inReach.isEmpty)
    }

    @Test("TRAIN ticks today's plan, else the routine done longest ago, and says why")
    func trainTicksTodaysPlan() throws {
        let planned = Self.model(home: Self.home([Self.plan("p", "push", "Push", xp: 8_400), Self.plan("q", "pull", "Pull", hours: 8)]))
        #expect(planned.ticked == [.routine("push")] && planned.opensAt == .routine("push") && planned.startsPlan == "p")
        let push = try Self.row(planned, .routine("push")), pull = try Self.row(planned, .routine("pull"))
        #expect(push.isTicked && push.isPlanned && push.reason == "Planned for today" && push.xpText == "≈ 8,400", "with the changes made for the day")
        #expect(!pull.isTicked && pull.isPlanned && pull.reason == "Planned for today")
        #expect(try Self.row(planned, .routine("legs")).reason == nil)
        #expect(planned.inReach.map(\.skill) == ["chest", "back"] && planned.xp == "≈ 8,400")

        // One of yesterday's, in a list kept since then, is not today's.
        for home in [Self.home(), Self.home([Self.plan("p", "push", "Push", hours: -24)])] {
            let model = Self.model(home: home), legs = try Self.row(model, .routine("legs"))
            #expect(model.ticked == [.routine("legs")] && model.opensAt == .routine("legs") && model.startsPlan == nil)
            #expect(legs.isTicked && legs.reason == "Longest since you did it" && !legs.isPlanned)
            #expect(Self.rows(model).filter { $0.reason != nil }.count == 1)
        }
        // An older server says only which. With nothing ever done it is the first.
        #expect(Self.model(home: Self.home(nil, suggested: "pull")).ticked == [.routine("pull")])
        let never = TrainHomePayload(schemaVersion: 1, parts: TrainParts([.lift]), routines: [Self.card("legs", daysAgo: nil), Self.card("push", daysAgo: nil)], planned: [])
        let first = Self.model(home: never)
        #expect(first.ticked == [.routine("push")] && Self.rows(first).allSatisfy { $0.reason == nil })
    }

    @Test("While planning, what is in the week already says on which days, and TRAIN says only of today")
    func whatIsInTheWeekAlready() throws {
        let monday = Self.now, wednesday = monday.addingTimeInterval(2 * 86_400)
        let week = ["push": [wednesday, monday, monday.addingTimeInterval(3_600)], "activity:run": [wednesday]]
        func model(_ way: ChooserWay) -> ChooserModel {
            ChooserModel(way: way, home: Self.home(), library: Self.library(), past: Self.past, ticked: nil, search: "", newIDs: [], week: week, now: Self.now,
                         calendar: Self.calendar)
        }
        let planning = model(.planning(day: wednesday)), push = try Self.row(planning, .routine("push"))
        #expect(push.reason == "Planned for Monday, Wednesday" && push.isPlanned && !push.isTicked && planning.ticked.isEmpty)
        #expect(try Self.row(planning, .pastSession("activity:run")).reason == "Planned for Wednesday")
        #expect(Self.rows(planning).filter { $0.reason != nil }.count == 2)
        #expect(try Self.row(model(.training), .routine("push")).reason == nil)
    }

    @Test("In TRAIN a tick takes the last one's place, and in planning it is added or taken out")
    func trainTicksOnePlanningSeveral() {
        let planning = ChooserWay.planning(day: Self.now), push = ChooserPick.routine("push"), old = ChooserPick.pastSession("workout:a")
        #expect(ChooserModel.tick(old, in: [push], way: .training) == [old])
        #expect(ChooserModel.tick(old, in: [push], way: planning) == [push, old] && ChooserModel.tick(push, in: [push, old], way: planning) == [old])

        let several = Self.model(planning, ticked: [push, old, .routine("gone")])
        #expect(several.ticked == [push, old] && several.canPress && several.xp == "≈ 15,000" && several.week == "≈ 65,000")
        #expect(several.weekKinetics == "+16" && several.notEstimated == 0)
        #expect(several.button == "Add 2 to Monday" && Self.model(planning, ticked: [push]).button == "Add to Monday")
        // As TRAIN has them. One that two of the ticked reach is said once.
        #expect(several.inReach.map(\.skill) == ["chest", "back"] && Self.model(planning, home: nil, ticked: [push]).inReach.isEmpty)
        #expect(Self.model(planning, ticked: [push, .routine("pull")]).inReach.map(\.to) == [41, 41] && Self.model(planning, ticked: [old]).inReach.isEmpty)
        #expect(several.groups.map(\.summary) == ["3 routines · 1 ticked", "1 routine", "3 sessions · 1 ticked"])
        // The list stays where it opened.
        let other = Self.model(ticked: [push])
        #expect(other.ticked == [push] && other.opensAt == .routine("legs"))
        // One that has been deleted since leaves TRAIN with its own choice again.
        #expect(Self.model(ticked: [.routine("gone")]).ticked == [.routine("legs")])
        // Yoga is not one that START can begin.
        #expect(Self.model(ticked: [.pastSession("activity:run")]).canPress && !Self.model(ticked: [.pastSession("activity:yoga")]).canPress)
    }

    @Test("In TRAIN pressing the ticked one takes its tick off, whoever put it there, and START waits for another")
    func trainUnticks() {
        // The one that TRAIN ticked by itself.
        let opened = Self.model(), legs = ChooserPick.routine("legs")
        #expect(opened.ticked == [legs] && opened.canPress)
        let ticked = ChooserModel.tick(legs, in: opened.ticked, way: .training)
        #expect(ticked.isEmpty)
        let none = Self.model(ticked: ticked)
        #expect(none.ticked.isEmpty && !Self.rows(none).contains(where: \.isTicked), "TRAIN does not tick for itself again")
        #expect(!none.canPress && none.inReach.isEmpty && none.week == "≈ 50,000")
        #expect(Self.model(ticked: ChooserModel.tick(legs, in: none.ticked, way: .training)).ticked == [legs])
    }

    @Test("THIS WEEK is the week if the ticked one is done now, in place of today's plan")
    func theWeekIfDoneNow() {
        let home = Self.home([Self.plan("p", "push", "Push"), Self.plan("q", "legs", "Legs", xp: 9_000, hours: 8)])
        func week(_ pick: ChooserPick?, home: TrainHomePayload = home) -> [String?] {
            let model = Self.model(home: home, ticked: pick.map { [$0] })
            return [model.week, model.weekKinetics]
        }
        #expect(week(nil) == ["≈ 50,000", "+12"] && week(.routine("legs")) == ["≈ 50,000", "+12"], "both are in it already")
        #expect(week(.routine("pull")) == ["≈ 48,000", "+11"])
        // A run does not settle a planned lift, and settles a planned run.
        #expect(week(.pastSession("activity:run")) == ["≈ 53,000", "+13"])
        let run = Self.home([Self.plan("p", "push", "Push"), Self.plan("r", nil, "Running", xp: 2_500, past: "activity:older")])
        #expect(week(.pastSession("activity:run"), home: run) == ["≈ 50,500", "+12"])
        #expect(week(.routine("pull"), home: Self.home()) == ["≈ 56,000", "+13"], "with none planned it is added")
    }

    @Test("With no signal every routine is there and START can be pressed, with no XP and no week")
    func withNoSignal() throws {
        let home = Self.home([Self.plan("p", "push", "Push")])
        let model = Self.model(home: home, library: nil, past: nil)
        #expect(model.groups.map(\.id) == ["f4", "none"] && model.groups.map(\.title) == ["Split", "No folder"])
        #expect(Self.rows(model).map(\.title) == ["Pull", "Push", "Legs", "Circuit"] && Self.rows(model).allSatisfy { $0.xpText == nil && $0.isEstimated })
        #expect(Self.rows(model).allSatisfy { $0.topSkill == "back" && $0.meta == "6 exercises" })
        #expect(model.canPress && model.startsPlan == "p" && model.xp == nil && model.week == nil && model.weekKinetics == nil && model.notEstimated == 0)
        #expect(try Self.row(model, .routine("push")).reason == "Planned for today")
        #expect(try Self.row(Self.model(library: nil), .pastSession("workout:a")).xpText == nil, "it may have been read for another day")
        #expect(!Self.model(home: nil, library: nil, past: nil).canPress)
    }

    @Test("A plan whose routine is gone has a row of its own above the folders, and one of a past session has that session's")
    func aPlanWhoseRoutineIsGone() throws {
        let model = Self.model(home: Self.home([Self.plan("p", nil, "Old legs"), Self.plan("q", nil, "Old push", past: "workout:a")]))
        #expect(model.groups.map(\.id) == [ChooserModel.plansGroup, "f4", "none", "past"] && model.groups[0].title.isEmpty && model.groups[0].isTicked)
        #expect(model.groups[0].rows.map(\.title) == ["Old legs"] && model.ticked == [.plan("p")] && model.startsPlan == "p")
        let row = try Self.row(model, .plan("p"))
        #expect(row.isTicked && row.isPlanned && row.reason == "Planned for today" && row.xpText == "≈ 8,000" && row.meta.isEmpty && row.hasPage)
        #expect(try Self.row(model, .pastSession("workout:a")).isPlanned)
        // Ticked before the past sessions had been read, when it had no other row.
        let later = Self.model(home: Self.home([Self.plan("q", nil, "Old push", past: "workout:a")]), ticked: [.plan("q")])
        #expect(later.ticked == [.pastSession("workout:a")] && later.startsPlan == "q")
        // The week's list has no place for either.
        #expect(Self.model(.planning(day: Self.now), home: Self.home([Self.plan("p", nil, "Old legs")])).groups.map(\.id) == ["f4", "none", "past"])
    }

    /// Fifteen minutes on a treadmill, by itself.
    private static func run(hours: Double) -> TrainPlannedToday {
        let run = PlannedExercisePayload(kind: .init(activity: .running, isIndoor: true), target: .seconds(900))
        return .init(planID: "r", routineID: nil, title: run.title, xp: 3_070, plannedAt: now.addingTimeInterval(hours * 3_600),
                     pastSessionID: "activity:exercise-running-indoor-900s", exercise: run)
    }

    @Test("A run planned first today opens TRAIN on Exercises at its target, and START in Routines is still a routine's")
    func aPlannedRunIsTicked() {
        let run = Self.run(hours: 2)
        let first = Self.model(home: Self.home([run, Self.plan("p", "push", "Push")]))
        #expect(first.opensExercise == run && first.planned(.init(activity: .running, isIndoor: true)) == run)
        #expect(first.planned(.init(activity: .running, isIndoor: false)) == nil, "outdoors is another exercise")
        #expect(first.ticked == [.routine("push")] && first.startsPlan == "p" && first.canPress)
        #expect(!first.groups.contains { $0.id == ChooserModel.plansGroup }, "it has its place in Exercises")

        let second = Self.model(home: Self.home([Self.plan("p", "push", "Push"), Self.run(hours: 8)]))
        #expect(second.opensExercise == nil && second.planned(run.exercise!.kind)?.exercise?.target == .seconds(900) && second.ticked == [.routine("push")])
        let yesterdays = Self.model(home: Self.home([Self.run(hours: -24)]))
        #expect(yesterdays.opensExercise == nil && yesterdays.planned(run.exercise!.kind) == nil)
        #expect(Self.model(.planning(day: Self.now), home: Self.home([run])).opensExercise == nil)

        // A lift done now leaves the run in the week, and a run done now settles it.
        #expect(Self.model(home: Self.home([run]), ticked: [.routine("pull")]).week == "≈ 56,000")
        #expect(Self.model(home: Self.home([run]), ticked: [.pastSession("activity:run")]).week == "≈ 49,930")
    }

    @Test("The week takes an exercise by itself only where the server says that it does")
    func noSwitchOnAnOlderServer() {
        let library = Self.library()
        let newer = XPForecastRoutineLibraryPayload(fetchedAt: library.fetchedAt, problem: nil, folders: library.folders, weekXP: 0, weekKinetics: 0, takesExercises: true)
        #expect(Self.model(.planning(day: Self.now), library: newer).takesExercises && !Self.model(.planning(day: Self.now), library: newer).takesLifts)
        #expect(!Self.model(.planning(day: Self.now), library: library).takesExercises && !Self.model(.planning(day: Self.now), library: nil).takesExercises)
    }

    @Test("A returning player without saved routines can find and start a past lift")
    func historyAlone() {
        let empty = TrainHomePayload(schemaVersion: 1, parts: TrainParts([.lift]), suggested: nil,
                                     routines: [], folders: [], planned: [])
        let pick = ChooserPick.pastSession("workout:a")
        let found = Self.model(home: empty, library: nil, ticked: [pick], search: "OLD PUSH")
        #expect(Self.rows(found).map(\.id) == [pick])
        #expect(found.ticked == [pick] && found.canPress)
    }

    @Test("A search finds in both, and what is ticked but not found stays ticked")
    func aSearch() {
        for way in [ChooserWay.training, .planning(day: Self.now)] {
            let model = Self.model(way, ticked: [.routine("pull")], search: "PUSH")
            #expect(model.groups.map(\.id) == ["f4", "past"] && Self.rows(model).map(\.title) == ["Push", "Old push"])
            #expect(model.groups[0].summary == "3 routines · 1 ticked" && model.ticked == [.routine("pull")] && model.xp == "≈ 6,000" && model.canPress)
        }
        #expect(Self.model(search: "nothing").groups.isEmpty)
        let none = Self.model(past: .init(sessions: [], days: 90))
        #expect(none.groups.last?.empty == "No past sessions in the last 90 days" && none.groups.last?.rows.isEmpty == true)
    }

    @Test("What could not be estimated says so, on its row and in the tally")
    func notEstimated() throws {
        let library = XPForecastRoutineLibraryPayload(fetchedAt: Self.now, problem: nil, folders: [
            .init(folderID: 4, title: "Split", routines: [
                .init(id: "push", title: "Push", revision: nil, exerciseCount: 6, estimate: Self.estimate(5_000, estimated: 5)),
                .init(id: "legs", title: "Legs", revision: nil, exerciseCount: 6, estimate: Self.estimate(0, estimated: 0)),
            ]),
        ], weekXP: 0, weekKinetics: nil)
        let model = Self.model(.planning(day: Self.now), library: library, ticked: [.routine("push"), .routine("legs")])
        let push = try Self.row(model, .routine("push")), legs = try Self.row(model, .routine("legs"))
        #expect(push.xpText == "≈ 5,000" && push.meta == "5 of 6 estimated" && !push.isEstimated)
        #expect(legs.xpText == "?" && legs.meta == "0 of 6 estimated" && !legs.isEstimated && legs.topSkill == nil)
        #expect(model.notEstimated == 2 && model.xp == "≈ 5,000" && model.weekKinetics == nil)
        // One that is planned with nothing in it to estimate.
        let planned = Self.model(home: Self.home([Self.plan("p", "push", "Push", xp: nil)]))
        #expect(try Self.row(planned, .routine("push")).xpText == "?" && planned.notEstimated == 1 && planned.xp == "≈ 0")
    }

    @Test("One made here with no signal stands first in its folder until the library has it")
    func oneTheLibraryDoesNotHaveYet() {
        let cards = [Self.card("push", daysAgo: 4), Self.card("mine", daysAgo: nil)]
        let model = Self.model(home: .init(schemaVersion: 1, parts: TrainParts([.lift]), routines: cards, planned: []))
        #expect(model.groups.map(\.id) == ["f4", "past"] && model.groups[0].rows.map(\.title) == ["Mine", "Push"] && model.groups[0].rows[0].xpText == nil)
    }

    /// An iPhone's list as `Update` has it: the line of a folder, 49 high, and rows of 81 to 105 under it, 389 of them in sight.
    private static let places: [String: ClosedRange<CGFloat>] = ["folder": 0...49, "a": 49...154, "b": 154...235, "c": 235...316, "d": 316...421, "e": 421...502]

    @Test("The list opens with something whole at its head: its own top, or the first row from which the ticked one is whole", arguments: [
        // In sight from the top already, so the folder's line is too.
        ("a", nil), ("c", nil),
        // `d` ends 32 below the window: the list starts at `a`, not in the middle of the folder's line.
        ("d", "a"), ("e", "b"),
    ] as [(String, String?)])
    func opensOnAWholeRow(ticked: String, head: String?) {
        #expect(ChooserOpening.head(for: ticked, among: Self.places, window: 389) == head)
    }

    @Test("A ticked row taller than what is in sight opens at its own top, and one not laid out yet leaves the list alone")
    func opensOnATallRow() {
        #expect(ChooserOpening.head(for: "d", among: Self.places, window: 90) == "d")
        #expect(ChooserOpening.head(for: "gone", among: Self.places, window: 389) == nil)
    }

    @Test("Near its end the list is made as much longer as the head needs to reach the top")
    func roomAtTheEnd() {
        // From `b`, at 154, 389 are in sight: 543 of a list of 502.
        #expect(ChooserOpening.short(of: "b", among: Self.places, window: 389, length: 502) == 41)
        #expect(ChooserOpening.short(of: "b", among: Self.places, window: 389, length: 900) == 0)
        #expect(ChooserOpening.short(of: nil, among: Self.places, window: 389, length: 100) == 0)
    }
}
