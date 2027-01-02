import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("The lines on the app's icon")
struct IconShortcutsTests {
    /// Saturday 2 January 2027, at noon.
    private static let now = Date(timeIntervalSince1970: 1_798_891_200)
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private static func card(_ id: String, _ title: String) -> TrainRoutineCard {
        .init(routineID: id, title: title, folderTitle: nil, source: "hevy", exerciseCount: 5, setCount: 16, minutes: 45, lastXP: nil, lastDoneAt: nil,
              skills: [], templateIDs: [], inReach: [])
    }

    private static let push = TrainPlannedToday(planID: "p1", routineID: "push", title: "Push A", xp: nil, plannedAt: now)
    private static let row = TrainPlannedToday(planID: "p2", routineID: nil, title: "Rowing machine, 5000 m", xp: nil, plannedAt: now, pastSessionID: "activity:x",
                                               exercise: .init(kind: .init(activity: .rowing, isIndoor: true), target: .metres(5_000)))

    private static func home(_ planned: [TrainPlannedToday] = [], suggested: Bool = true, parts: Set<TrainPart> = [.lift, .run]) -> TrainHomePayload {
        let cards = [card("push", "Push A"), card("pull", "Pull")]
        return .init(schemaVersion: 1, parts: .init(parts), suggested: suggested ? cards[1] : nil, routines: cards, planned: planned)
    }

    private static func outing(_ activity: ActivityType, metres: Double, seconds: Double, isIndoor: Bool? = nil) -> IconShortcuts.Outing {
        .init(.init(id: "r", recordID: nil, title: "", startedAt: now.addingTimeInterval(-86_400), activeSeconds: seconds, raceSeconds: seconds,
                    distanceMetres: metres, hasTrack: true, source: "ironroad", isIndoor: isIndoor), activity: activity)
    }

    /// Without what fills a gap, which has a test of its own.
    private func lines(_ home: TrainHomePayload?, going: IconShortcuts.Going? = nil, last: IconShortcuts.Outing? = nil,
                       stakes: IconShortcuts.Stakes = .init(), now: Date = now) -> [IconShortcut]? {
        IconShortcuts.lines(home: home, going: going, last: last, stakes: stakes, now: now, calendar: Self.calendar)?
            .filter { ![.stretch, .empty, .page(.result)].contains($0.target) }
    }

    private static func day(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }

    private static func falling(_ drops: [Skill: Double], saves: [(id: String, skills: [Skill])] = [], planned: [(id: String, skills: [Skill], day: Double)] = []) -> IconShortcuts.Stakes {
        var stakes = IconShortcuts.Stakes()
        stakes.fading = drops.compactMapValues { SkillFading(level: 62, best: 64, decayStartsAt: day(-9), dropsAt: day($0), now: now) }
        stakes.levels = drops.mapValues { _ in 62 }
        func workout(_ id: String, _ skills: [Skill]) -> HoldingWorkout { .init(id: id, title: id, skills: skills, lastDoneAt: nil) }
        stakes.holding = .init(workouts: saves.map { workout($0.id, $0.skills) },
                               planned: planned.map { .init(id: "plan-" + $0.id, plannedAt: day($0.day), workout: workout($0.id, $0.skills), topSkill: nil) })
        return stakes
    }

    private static func visit(_ visitor: RandomEventVisitorID, leaves days: Double?, rook: RookVisit? = nil, done: Bool = false) -> RandomEventPayload {
        .init(id: 7, visitorID: visitor, templateID: .distanceOuting, params: .init(target: 5_000), conditionText: "", pitch: .atLevel, targetLevel: 1,
              lampGrade: .allCases[0], cosmeticAlreadyOwned: false, arrivedAt: day(-1), departsAt: days.map(day), completedAt: done ? now : nil,
              reward: [], rewardWorkoutID: nil, rook: rook)
    }

    private static func wager(_ state: SmithWager.State, ends days: Double) -> SmithWager {
        .init(id: "forge", routineID: "push", routineTitle: "Push A", offeredAt: day(-1), expiresAt: day(days), state: state,
              silver: SmithArmour.silver, gold: SmithArmour.gold, targets: [], required: 3)
    }

    private func said(_ stakes: IconShortcuts.Stakes, going: IconShortcuts.Going? = nil, now: Date = now) -> [String] {
        (lines(Self.home(), going: going, stakes: stakes, now: now) ?? []).dropFirst().map { "\($0.title), \($0.subtitle ?? "")" }
    }

    @Test("A skill that drops within two days is there to save, unless a plan saves it in time")
    func save() throws {
        let back = Self.falling([.back: 2], saves: [("routine:legs", [.quads]), ("routine:pull", [.back])])
        #expect(said(back) == ["Save your Back, Drops to 61 on Monday"])
        #expect(lines(Self.home(), stakes: back)?.last?.target == .page(.save(workoutID: "routine:pull")))
        #expect(said(Self.falling([.back: 3])) == [])
        #expect(said(Self.falling([.back: 2], planned: [("routine:pull", [.back], 1)])) == [])
        #expect(said(Self.falling([.back: 1], planned: [("routine:pull", [.back], 2)])) == ["Save your Back, Drops to 61 on Sunday"])
        // Overdue, it goes on the day that the line is written.
        #expect(said(Self.falling([.back: -1])) == ["Save your Back, Drops to 61 on Saturday"])
        #expect(lines(Self.home(), stakes: Self.falling([.back: 1]))?.last?.target == .page(.save(workoutID: nil)))
    }

    @Test("Several to save are counted, the first to go is named, and the workout is the one that saves the most of them")
    func saveSeveral() {
        let many = Self.falling([.back: 2, .chest: 1, .quads: 2, .triceps: 9], saves: [("a", [.chest, .triceps]), ("b", [.back, .quads])])
        #expect(said(many) == ["Save 3 skills, Chest drops to 61 on Sunday"])
        #expect(IconShortcuts.saving(many, now: Self.now, calendar: Self.calendar)?.workoutID == "b")
    }

    @Test("What is live says when it ends, and is gone once it has ended")
    func live() {
        var stakes = IconShortcuts.Stakes()
        stakes.weekend = .init(startsAt: Self.now.addingTimeInterval(-43_200))
        #expect(said(stakes) == ["Bonus weekend, 1.5× XP until the end of Sunday"])
        #expect(said(stakes, now: Self.day(2)) == [])
        stakes = .init()
        stakes.visit = Self.visit(.roadwarden, leaves: 3)
        #expect(said(stakes) == ["See the Roadwarden, Leaves on Tuesday"] && said(stakes, now: Self.day(3)) == [])
        stakes.visit = Self.visit(.roadwarden, leaves: 3, done: true)
        #expect(said(stakes) == [])
        stakes = .init()
        stakes.wager = Self.wager(.offered, ends: 5)
        #expect(said(stakes) == ["The Blacksmith's wager, Open until Thursday"])
        stakes.wager = Self.wager(.accepted, ends: 7)
        #expect(said(stakes) == ["Beat the Blacksmith, Push A by 9 January"] && said(stakes, now: Self.day(7)) == [])
        stakes.wager = Self.wager(.won, ends: 5)
        #expect(said(stakes) == [])
    }

    @Test("A rival goes by the name the player gave him")
    func rival() {
        var stakes = IconShortcuts.Stakes()
        stakes.visit = Self.visit(.rook, leaves: 3, rook: .init(name: "Bramble", race: .init(kind: .running, metres: 5_000, seconds: 1_500)))
        #expect(said(stakes) == ["See Bramble, Leaves on Tuesday"])
    }

    @Test("What ends soonest comes first. A second event takes the place of a skill to save, and a third waits")
    func order() {
        var stakes = IconShortcuts.Stakes()
        stakes.weekend = .init(startsAt: Self.now.addingTimeInterval(-43_200))
        stakes.visit = Self.visit(.roadwarden, leaves: 3)
        stakes.wager = Self.wager(.offered, ends: 1)
        #expect(said(stakes).map { $0.prefix(13) } == ["The Blacksmit", "Bonus weekend"])
        let back = Self.falling([.back: 1])
        (stakes.fading, stakes.levels) = (back.fading, back.levels)
        #expect(said(stakes).map { $0.prefix(13) } == ["Save your Bac", "The Blacksmit"])
        // A lift goes on in its bar. A run stands over every page.
        #expect(said(stakes, going: .lift(title: "Push A")).count == 2 && said(stakes, going: .outing(.running)) == [])
    }

    private static func live(weekend: Bool = false, visit: RandomEventPayload? = nil, wager: SmithWager? = nil, hidden: String? = nil,
                             enabled: Bool = true) -> IconShortcuts.Live {
        var events = RandomEventsPayload(enabled: enabled, active: visit, completed: [])
        events.smithWager = wager
        return .init(weekend: weekend ? .init(startsAt: now.addingTimeInterval(-43_200)) : nil, events: events, hiddenWagerID: hidden)
    }

    /// The menu after a notice, each line kept by its number and each new one by its title.
    private func woken(_ kept: [IconShortcut.Target], _ live: IconShortcuts.Live, hasLift: Bool = false) -> [String]? {
        IconShortcuts.woken(kept, live: live, hasLift: hasLift, at: Self.now, calendar: Self.calendar)?.map {
            switch $0 {
            case .kept(let index): "\(index)"
            case .new(let line): line.title
            }
        }
    }

    @Test("A notice that wakes the app puts the event after the training lines, which stay as they were")
    func wokenByAnEvent() {
        let race = IconShortcut.Target.race(.init(activity: .running, isIndoor: false), startedAt: Self.now)
        let warden = Self.visit(.roadwarden, leaves: 3)
        #expect(woken([.plan("p1"), race, .stretch, .empty], Self.live(visit: warden)) == ["0", "1", "See the Roadwarden", "2"])
        #expect(woken([.routine("pull"), .page(.save(workoutID: nil)), .stretch, .empty], Self.live(weekend: true, visit: warden))
            == ["0", "1", "Bonus weekend", "2"])
        // What is over goes, and the line of one still on is not there twice.
        #expect(woken([.train, .page(.weekend), .page(.visitor), .empty], Self.live(weekend: true)) == ["0", "Bonus weekend", "3"])
        #expect(woken([.train, .page(.visitor), .empty], Self.live(visit: Self.visit(.roadwarden, leaves: 3, done: true))) == ["0", "2"])
        // By a slow phone's clock he has not come yet.
        let early = IconShortcuts.Live(weekend: nil, events: .init(enabled: true, active: warden, completed: [], serverNow: Self.now), hiddenWagerID: nil)
        #expect(IconShortcuts.woken([.train], live: early, hasLift: false, at: Self.day(-1.0001), calendar: Self.calendar)?.count == 2)
    }

    @Test("With a lift open the event joins the way back to it. Under a run, or signed out, the icon is left alone")
    func wokenWithSomethingOpen() {
        let weekend = Self.live(weekend: true)
        #expect(woken([.back], weekend, hasLift: true) == ["0", "Bonus weekend"])
        #expect(woken([.back], weekend) == nil && woken([], weekend) == nil)
    }

    @Test("A wager that the player has hidden, and a visitor who is switched off, do not come back with a notice")
    func wokenByWhatIsHidden() {
        let wager = Self.wager(.offered, ends: 2)
        #expect(woken([.train], Self.live(wager: wager)) == ["0", "The Blacksmith's wager"])
        #expect(woken([.train], Self.live(wager: wager, hidden: wager.id)) == ["0"])
        #expect(woken([.train], Self.live(visit: Self.visit(.roadwarden, leaves: 3), enabled: false)) == ["0"])
    }

    @Test("A gap is filled up to four, and with a workout open nothing could start")
    func fillers() {
        func titles(_ parts: Set<TrainPart>, last: IconShortcuts.Outing? = nil, going: IconShortcuts.Going? = nil, hasResult: Bool = true) -> [String]? {
            var stakes = IconShortcuts.Stakes()
            stakes.hasResult = hasResult
            return IconShortcuts.lines(home: Self.home(parts: parts), going: going, last: last, stakes: stakes, now: Self.now, calendar: Self.calendar)?.map(\.title)
        }
        #expect(titles([.lift, .run, .stretch]) == ["Start Pull", "See your last result", "Stretch", "Empty workout"])
        #expect(titles([.lift, .run, .stretch], last: Self.outing(.running, metres: 5_000, seconds: 1_500))
            == ["Start Pull", "Race your last run", "See your last result", "Stretch"])
        #expect(titles([.lift], hasResult: false) == ["Start Pull", "Empty workout"])
        #expect(titles([.lift, .stretch], going: .lift(title: "Push A")) == ["Back to Push A"])
    }

    @Test("A page opens beside a lift that is open and never under a run, and nothing starts in place of either")
    func pages() {
        #expect(opens(.page(.visitor), nil) == .page(.visitor))
        #expect(opens(.page(.weekend), Self.home(), going: .lift(title: "Push A")) == .page(.weekend))
        #expect(opens(.page(.weekend), Self.home(), going: .outing(.running)) == .back)
        #expect(opens(.empty, Self.home(), going: .lift(title: "Push A")) == .back && opens(.stretch, Self.home()) == .train)
        #expect(opens(.empty, Self.home()) == .empty && opens(.stretch, Self.home(parts: [.stretch])) == .stretch)
    }

    private func opens(_ target: IconShortcut.Target, _ home: TrainHomePayload?, going: IconShortcuts.Going? = nil, now: Date = now) -> IconShortcuts.Opens {
        IconShortcuts.opens(target, home: home, going: going, now: now, calendar: Self.calendar)
    }

    @Test("What is planned comes first and names its day, then what is suggested, then Train")
    func firstLine() throws {
        #expect(lines(Self.home([Self.push])) == [.init(title: "Start Push A", subtitle: "Planned for Saturday", symbol: .lift, target: .plan("p1"))])
        #expect(lines(Self.home([Self.row, Self.push]))?.first
            == .init(title: "Start Rowing machine", subtitle: "Planned for Saturday", symbol: .outing, target: .plan("p2")))
        #expect(lines(Self.home()) == [.init(title: "Start Pull", subtitle: "Suggested", symbol: .lift, target: .routine("pull"))])
        #expect(lines(Self.home(suggested: false)) == [.init(title: "Start a workout", subtitle: nil, symbol: .lift, target: .train)])
        #expect(lines(Self.home(parts: [])) == [])
    }

    @Test("What only Apple Health recorded is passed over, for there is nothing to start")
    func healthOnly() {
        let yoga = TrainPlannedToday(planID: "p3", routineID: nil, title: "Yoga", xp: nil, plannedAt: Self.now, pastSessionID: "activity:y")
        #expect(lines(Self.home([yoga]))?.first?.title == "Start Pull")
        #expect(opens(.plan("p3"), Self.home([yoga])) == .train)
    }

    @Test("The last one to race says how far and how long", arguments: [
        (ActivityType.rowing, 5_000.0, 1_300.0, "Race your last row", "5,000 m in 21:40"),
        (.running, 6_000, 1_930, "Race your last run", "6 km in 32:10"), (.cycling, 20_500, 3_725, "Race your last ride", "20.5 km in 1:02:05"),
    ])
    func race(_ activity: ActivityType, _ metres: Double, _ seconds: Double, _ title: String, _ subtitle: String) throws {
        let last = Self.outing(activity, metres: metres, seconds: seconds, isIndoor: activity == .rowing)
        let line = try #require(lines(Self.home(), last: last)?.last)
        #expect(line.title == title && line.subtitle == subtitle)
        #expect(line.target == .race(.init(activity: activity, isIndoor: activity == .rowing), startedAt: last.item.startedAt))
        #expect(lines(Self.home(parts: [.lift]), last: last)?.count == 1)
    }

    @Test("With something open the only line goes back to it, and no other tap takes its place")
    func somethingOpen() {
        let last = Self.outing(.rowing, metres: 5_000, seconds: 1_300)
        #expect(lines(Self.home([Self.push]), going: .lift(title: "Push A"), last: last)
            == [.init(title: "Back to Push A", subtitle: "Still open", symbol: .back, target: .back)])
        #expect(lines(nil, going: .outing(.rowing))?.map(\.title) == ["Back to your row"])
        for target in [IconShortcut.Target.back, .train, .plan("p1"), .routine("pull"), .race(last.kind, startedAt: last.item.startedAt)] {
            #expect(opens(target, Self.home([Self.push]), going: .lift(title: "Legs")) == .back)
        }
    }

    @Test("A tap is checked first: yesterday's plan, a routine that has gone and a workout that has ended start nothing")
    func aTapIsChecked() {
        let home = Self.home([Self.push, Self.row])
        #expect(opens(.plan("p1"), home) == .startPlan("p1"))
        #expect(opens(.plan("p2"), home) == .setUp(Self.row))
        #expect(opens(.routine("pull"), home) == .startRoutine("pull"))
        #expect(opens(.plan("p1"), home, now: Self.now.addingTimeInterval(86_400)) == .train)
        #expect(opens(.plan("gone"), home) == .train && opens(.routine("gone"), home) == .train)
        #expect(opens(.back, home) == .train && opens(.routine("pull"), nil) == .train)
        #expect(opens(.race(.init(activity: .running, isIndoor: false), startedAt: Self.now), Self.home(parts: [.lift])) == .train)
    }

    @Test("Before anything is read the icon is left alone. Later it is cleared, so that no line outlives its account")
    func whatToPublish() {
        #expect(lines(nil) == nil)
        #expect(IconShortcuts.publish(nil, isFirst: true) == nil && IconShortcuts.publish(nil, isFirst: false) == [])
        #expect(IconShortcuts.publish([], isFirst: true) == [])
    }

    @Test("A target comes back from the icon as it went, and every line passes the copy rules")
    func keptAndSaid() throws {
        let last = Self.outing(.rowing, metres: 5_000, seconds: 1_300, isIndoor: true)
        let all = [lines(Self.home([Self.push]), last: last), lines(Self.home()), lines(Self.home(suggested: false)), lines(nil, going: .outing(.running))]
        var live = Self.falling([.back: 1])
        live.wager = Self.wager(.accepted, ends: 5)
        var events = IconShortcuts.Stakes()
        (events.weekend, events.visit) = (.init(startsAt: Self.now.addingTimeInterval(-43_200)), Self.visit(.roadwarden, leaves: 3))
        for line in (all + [lines(Self.home(), stakes: live), lines(Self.home(), stakes: events)]).compactMap(\.self).joined() {
            #expect(try JSONDecoder().decode(IconShortcut.Target.self, from: JSONEncoder().encode(line.target)) == line.target)
            for words in [line.title, line.subtitle].compactMap(\.self) {
                #expect(DisplayCopyPolicy.violations(in: words, context: "trainRun").isEmpty, "\(words)")
            }
        }
    }
}
