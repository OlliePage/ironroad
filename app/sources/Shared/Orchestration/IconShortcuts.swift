import Foundation
import IronroadCore

/// One line of the menu that opens when the app's icon is held down.
public struct IconShortcut: Equatable, Sendable {
    /// What the line was about when it was written. A tap is checked against what is true by then (`IconShortcuts.opens`).
    public enum Target: Codable, Equatable, Sendable {
        case back, train
        case plan(String), routine(String)
        case race(WorkoutRecordingKind, startedAt: Date)
        case stretch, empty
        case page(Page)
    }

    /// A page to look at. Opening one starts, spends and answers nothing.
    public enum Page: Codable, Equatable, Sendable {
        /// The workout that saves the most of what is about to drop, by its `HoldingWorkout` id.
        case save(workoutID: String?)
        case weekend, visitor, result
        case smith(String)
    }

    /// Apple's own symbols, which the menu draws in one colour.
    public enum Symbol: String, Sendable {
        case back = "arrow.uturn.backward", lift = "dumbbell", outing = "figure.run", race = "flag.checkered"
        case save = "chart.line.downtrend.xyaxis", weekend = "flag.fill", visitor = "person.wave.2", smith = "hammer"
        case result = "doc.text", stretch = "figure.flexibility", empty = "plus"
    }

    public let title: String
    public let subtitle: String?
    public let symbol: Symbol
    public let target: Target
}

/// Picks those lines from what the app already knows. iPhone keeps them as they
/// were while the app is closed, so a line names its day and never says "today".
public enum IconShortcuts {
    /// What is open now. There is only ever one.
    public enum Going: Equatable, Sendable {
        case lift(title: String), outing(ActivityType)
    }

    /// A run, a row or a ride done before.
    public struct Outing: Equatable, Sendable {
        public let kind: WorkoutRecordingKind
        public let item: RunHistoryItem

        public init(_ item: RunHistoryItem, activity: ActivityType) {
            kind = .init(activity: activity, isIndoor: item.isIndoor ?? false)
            self.item = item
        }
    }

    /// What can be lost, and what is live, as the app last heard.
    public struct Stakes: Equatable, Sendable {
        public var fading: [Skill: SkillFading] = [:]
        public var levels: [Skill: Int] = [:]
        public var holding: HoldingWorkoutsPayload?
        public var weekend: BonusWeekend?
        public var visit: RandomEventPayload?
        public var wager: SmithWager?
        /// The last result has not been seen, or its chest has not been opened.
        public var hasResult = false

        public init() {}

        /// With what is live as it was read when a notice woke the app.
        public func with(_ live: Live?) -> Self {
            guard let live else { return self }
            var stakes = self
            (stakes.weekend, stakes.visit, stakes.wager) = (live.weekend, live.visit, live.wager)
            return stakes
        }
    }

    /// The events that are on, as the server says.
    public struct Live: Equatable, Sendable {
        public let weekend: BonusWeekend?
        public let visit: RandomEventPayload?
        public let wager: SmithWager?
        /// The server's own time. A notice comes the moment an event begins, which a slow phone would call the future.
        let serverNow: Date?

        public init(weekend: BonusWeekend?, events: RandomEventsPayload, hiddenWagerID: String?) {
            self.weekend = weekend
            serverNow = events.serverNow
            visit = events.active.flatMap { events.shows($0.visitorID) ? $0 : nil }
            wager = events.smithWager.flatMap { $0.id == hiddenWagerID ? nil : $0 }
        }
    }

    /// As many of our own as iPhone shows.
    public static let most = 4

    /// Those that the menu offers to race.
    public static let raced: [ActivityType] = [.running, .rowing, .cycling]

    /// Nil while the app cannot say yet: what stands on the icon is then left alone.
    public static func lines(home: TrainHomePayload?, going: Going?, last: Outing?, stakes: Stakes = .init(), now: Date, calendar: Calendar) -> [IconShortcut]? {
        let save = saving(stakes, now: now, calendar: calendar).map { line($0, stakes, now, calendar) }
        // A second live event has the place of a skill to save.
        let atStake = ([save].compactMap(\.self) + live(stakes, now: now, calendar: calendar)).prefix(2)
        switch going {
        case .lift(let title): return [back(to: title)] + atStake
        // It stands over every page, so there is nowhere else to go.
        case .outing(let activity): return [back(to: "your \(RunCopy.outing(activity))")]
        case nil: break
        }
        guard let home else { return nil }
        var lines = [first(home, now: now, calendar: calendar)].compactMap(\.self)
        if home.parts[.run], let last {
            let far = last.kind.activity.isToldInMetres ? RunCopy.metres(last.item.distanceMetres) : RunCopy.kilometres(last.item.distanceMetres / 1_000)
            lines.append(.init(title: "Race your last \(RunCopy.outing(last.kind.activity))", subtitle: "\(far) in \(WorkoutLogCopy.clock(last.item.raceSeconds))",
                               symbol: .race, target: .race(last.kind, startedAt: last.item.startedAt)))
        }
        return Array((lines + atStake + fillers(home, stakes)).prefix(most))
    }

    /// A place in the menu after a notice has woken the app: a line already on the icon, or a new one.
    public enum Place: Equatable, Sendable {
        case kept(Int), new(IconShortcut)
    }

    /// The menu with what is live now among the lines already there. A woken app may have no window, and knows neither
    /// today's plan nor the last run, so those lines stay as they are. Nil leaves the icon alone.
    public static func woken(_ kept: [IconShortcut.Target], live now: Live, hasLift: Bool, at date: Date, calendar: Calendar) -> [Place]? {
        // None at all: nobody is signed in. Only the way back and no lift: a run is open, and it stands over every page.
        guard !kept.isEmpty, kept != [.back] || hasLift else { return nil }
        var training: [Place] = [], saves: [Place] = [], fillers: [Place] = []
        for (index, target) in kept.enumerated() {
            switch target {
            case .back, .train, .plan, .routine, .race: training.append(.kept(index))
            case .page(.save): saves.append(.kept(index))
            case .stretch, .empty, .page(.result): fillers.append(.kept(index))
            case .page(.weekend), .page(.visitor), .page(.smith): break
            }
        }
        let events = live(Stakes().with(now), now: max(date, now.serverNow ?? date), calendar: calendar).map(Place.new)
        return Array((training + (saves + events).prefix(2) + fillers).prefix(most))
    }

    // MARK: What is at stake

    /// What drops within two days with nothing planned to save it in time.
    public struct Saving: Equatable, Sendable {
        public let falling: [AtrophyBoard.Falling]
        /// The player's workout that saves the most of them.
        public let workoutID: String?
    }

    public static func saving(_ stakes: Stakes, now: Date, calendar: Calendar) -> Saving? {
        let answer = stakes.holding ?? .init(workouts: [])
        let board = AtrophyBoard(fading: stakes.fading, answer: answer, now: now, calendar: calendar)
        guard let last = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) else { return nil }
        let falling = board.dropping.filter { $0.day <= last }
        guard !falling.isEmpty else { return nil }
        let skills = Set(falling.map(\.skill))
        return .init(falling: falling, workoutID: HoldingWorkout.ranked(answer.workouts, fading: stakes.fading.filter { skills.contains($0.key) }).first?.id)
    }

    private static func line(_ saving: Saving, _ stakes: Stakes, _ now: Date, _ calendar: Calendar) -> IconShortcut {
        let first = saving.falling[0], name = first.skill.displayName, isOnly = saving.falling.count == 1
        let to = stakes.levels[first.skill].map { " to \($0 - 1)" } ?? ""
        return .init(title: isOnly ? "Save \(Skill.lifting.contains(first.skill) ? "your " : "")\(name)" : "Save \(saving.falling.count) skills",
                     subtitle: "\(isOnly ? "Drops" : "\(name) drops")\(to) on \(day(first.day, now, calendar))",
                     symbol: .save, target: .page(.save(workoutID: saving.workoutID)))
    }

    /// What is on now, the soonest to end first.
    private static func live(_ stakes: Stakes, now: Date, calendar: Calendar) -> [IconShortcut] {
        var events: [(ends: Date, line: IconShortcut)] = []
        if let weekend = stakes.weekend, weekend.contains(now) {
            events.append((weekend.endsAt, .init(title: "Bonus weekend", subtitle: "1.5× XP until \(weekend.endDescription(in: calendar.timeZone))",
                                                 symbol: .weekend, target: .page(.weekend))))
        }
        if let visit = stakes.visit, visit.completedAt == nil, visit.arrivedAt <= now, !visit.hasDeparted(at: now) {
            let name = visit.rook?.name ?? RandomEventVisitors.visitor(for: visit.visitorID).name
            let said = name.hasPrefix("The ") ? "the " + name.dropFirst(4) : name
            events.append((visit.departsAt ?? .distantFuture,
                           .init(title: "\(visit.rook?.needsReply == true ? "Answer" : "See") \(said)",
                                 subtitle: visit.departsAt.map { "Leaves on \(day($0, now, calendar))" }, symbol: .visitor, target: .page(.visitor))))
        }
        if let wager = stakes.wager, wager.state == .offered || wager.state == .accepted, now < wager.expiresAt {
            let until = day(wager.expiresAt, now, calendar), isTaken = wager.state == .accepted
            events.append((wager.expiresAt, .init(title: isTaken ? "Beat the Blacksmith" : "The Blacksmith's wager",
                                                  subtitle: isTaken ? "\(wager.routineTitle) by \(until)" : "Open until \(until)",
                                                  symbol: .smith, target: .page(.smith(wager.id)))))
        }
        return events.sorted { $0.ends < $1.ends }.map(\.line)
    }

    private static func fillers(_ home: TrainHomePayload, _ stakes: Stakes) -> [IconShortcut] {
        var lines: [IconShortcut] = []
        if stakes.hasResult { lines.append(.init(title: "See your last result", subtitle: nil, symbol: .result, target: .page(.result))) }
        if home.parts[.stretch] { lines.append(.init(title: "Stretch", subtitle: nil, symbol: .stretch, target: .stretch)) }
        if home.parts[.lift] { lines.append(.init(title: "Empty workout", subtitle: nil, symbol: .empty, target: .empty)) }
        return lines
    }

    /// "Monday" within the week, and "9 January" after it. Never "today": the line may be read tomorrow.
    private static func day(_ date: Date, _ now: Date, _ calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        guard days >= 7 else { return weekday(date, calendar) }
        return date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB"), calendar: calendar, timeZone: calendar.timeZone).day().month(.wide))
    }

    private static func back(to title: String) -> IconShortcut {
        .init(title: "Back to \(title)", subtitle: "Still open", symbol: .back, target: .back)
    }

    private static func first(_ home: TrainHomePayload, now: Date, calendar: Calendar) -> IconShortcut? {
        if let plan = home.plannedToday(now: now, calendar: calendar).first(where: { canStart($0, home) }) {
            return .init(title: "Start \(plan.exercise?.name ?? plan.title)", subtitle: "Planned for \(weekday(now, calendar))",
                         symbol: plan.exercise == nil ? .lift : .outing, target: .plan(plan.planID))
        }
        if home.parts[.lift], let card = home.suggested {
            return .init(title: "Start \(card.title)", subtitle: "Suggested", symbol: .lift, target: .routine(card.routineID))
        }
        return home.parts[.lift] || home.parts[.run] ? .init(title: "Start a workout", subtitle: nil, symbol: .lift, target: .train) : nil
    }

    /// An activity that only Apple Health recorded has nothing to start.
    private static func canStart(_ plan: TrainPlannedToday, _ home: TrainHomePayload) -> Bool {
        if plan.exercise != nil { return home.parts[.run] }
        return home.parts[.lift] && plan.pastSessionID?.hasPrefix("activity:") != true
    }

    private static func weekday(_ date: Date, _ calendar: Calendar) -> String {
        var style = Date.FormatStyle(locale: Locale(identifier: "en_GB"), calendar: calendar, timeZone: calendar.timeZone)
        style = style.weekday(.wide)
        return date.formatted(style)
    }

    /// What a tap opens.
    public enum Opens: Equatable, Sendable {
        /// What is open already.
        case back
        /// TRAIN, with nothing started.
        case train
        case startPlan(String), startRoutine(String)
        /// The page before START. Nothing is recorded until the player presses it.
        case setUp(TrainPlannedToday)
        case race(WorkoutRecordingKind, startedAt: Date)
        case stretch, empty
        case page(IconShortcut.Page)
    }

    /// A line that is no longer true starts nothing, and nothing takes the place of what is open.
    /// A lift goes on in its bar while the player looks at a page.
    public static func opens(_ target: IconShortcut.Target, home: TrainHomePayload?, going: Going?, now: Date, calendar: Calendar) -> Opens {
        if case .page(let page) = target {
            if case .outing = going { return .back }
            return .page(page)
        }
        if going != nil { return .back }
        guard let home else { return .train }
        switch target {
        case .back, .train: return .train
        case .plan(let id):
            guard let plan = home.plannedToday(now: now, calendar: calendar).first(where: { $0.planID == id }), canStart(plan, home) else { return .train }
            return plan.exercise == nil ? .startPlan(id) : .setUp(plan)
        case .routine(let id):
            return home.parts[.lift] && home.routines.contains { $0.routineID == id } ? .startRoutine(id) : .train
        case .race(let kind, let startedAt): return home.parts[.run] ? .race(kind, startedAt: startedAt) : .train
        case .stretch: return home.parts[.stretch] ? .stretch : .train
        case .empty: return home.parts[.lift] ? .empty : .train
        case .page(let page): return .page(page)
        }
    }

    /// What to put on the icon as the lines change, or nil to leave it alone. As the app opens it cannot say yet, and the
    /// lines there are still the player's. After that, not knowing means that the account has changed.
    public static func publish(_ lines: [IconShortcut]?, isFirst: Bool) -> [IconShortcut]? {
        lines ?? (isFirst ? nil : [])
    }
}
