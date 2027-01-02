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

    private func lines(_ home: TrainHomePayload?, going: IconShortcuts.Going? = nil, last: IconShortcuts.Outing? = nil, now: Date = now) -> [IconShortcut]? {
        IconShortcuts.lines(home: home, going: going, last: last, now: now, calendar: Self.calendar)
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
        for line in all.compactMap(\.self).joined() {
            #expect(try JSONDecoder().decode(IconShortcut.Target.self, from: JSONEncoder().encode(line.target)) == line.target)
            for words in [line.title, line.subtitle].compactMap(\.self) {
                #expect(DisplayCopyPolicy.violations(in: words, context: "trainRun").isEmpty, "\(words)")
            }
        }
    }
}
