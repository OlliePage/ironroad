import Foundation
import IronroadCore

/// One line of the menu that opens when the app's icon is held down.
public struct IconShortcut: Equatable, Sendable {
    /// What the line was about when it was written. A tap is checked against what is true by then (`IconShortcuts.opens`).
    public enum Target: Codable, Equatable, Sendable {
        case back, train
        case plan(String), routine(String)
        case race(WorkoutRecordingKind, startedAt: Date)
    }

    /// Apple's own symbols, which the menu draws in one colour.
    public enum Symbol: String, Sendable {
        case back = "arrow.uturn.backward", lift = "dumbbell", outing = "figure.run", race = "flag.checkered"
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

    /// Those that the menu offers to race.
    public static let raced: [ActivityType] = [.running, .rowing, .cycling]

    /// Nil while the app cannot say yet: what stands on the icon is then left alone.
    public static func lines(home: TrainHomePayload?, going: Going?, last: Outing?, now: Date, calendar: Calendar) -> [IconShortcut]? {
        switch going {
        case .lift(let title): return [back(to: title)]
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
        return lines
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
    }

    /// A line that is no longer true starts nothing, and nothing takes the place of what is open.
    public static func opens(_ target: IconShortcut.Target, home: TrainHomePayload?, going: Going?, now: Date, calendar: Calendar) -> Opens {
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
        }
    }

    /// What to put on the icon as the lines change, or nil to leave it alone. As the app opens it cannot say yet, and the
    /// lines there are still the player's. After that, not knowing means that the account has changed.
    public static func publish(_ lines: [IconShortcut]?, isFirst: Bool) -> [IconShortcut]? {
        lines ?? (isFirst ? nil : [])
    }
}
