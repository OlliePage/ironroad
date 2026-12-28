import Foundation
import IronroadCore

/// A page that Home opens. On iPhone each covers the one before it. On iPad the
/// same list says what stands beside Home, so a window that crosses from one
/// layout to the other keeps its place.
enum HomeRoute: Hashable, Sendable {
    case energy
    case month
    case compare
    case workout(id: String)
    /// A page inside that workout, such as one of its exercises.
    case inWorkout(id: String, LogRoute)
    case session(planID: String)
    case sets(planID: String, exerciseID: String)
    /// One of the player's own workouts, by its `HoldingWorkout` id: what it
    /// would level up and save from atrophy, on the day the player picks.
    case holding(id: String)
    /// Which day is being planned, and what is open over it, is `PlanPlace`'s
    /// to keep. These are only their places among the iPhone's pages.
    case plan(day: Date)
    case planned(PlanDayPage)
}

/// What has opened over the day being planned.
enum PlanDayPage: Hashable, Sendable {
    case session(planID: String)
    /// An exercise's sets, over its session.
    case sets(planID: String, exerciseID: String)
    case compare

    /// The pages it stands on, and then itself.
    var path: [PlanDayPage] {
        if case .sets(let planID, _) = self { return [.session(planID: planID), self] }
        return [self]
    }
}

/// The iPhone's pages over Home as the two places that keep them: Home's own,
/// and planning the week on top. They are one list because a window that turns
/// narrow with several open has to put them all back at once, and pages pushed
/// one from another are dropped when that happens.
struct HomePages: Equatable, Sendable {
    var home: [HomeRoute]
    var planning: Date?
    var planPage: PlanDayPage?

    init(home: [HomeRoute], planning: Date?, planPage: PlanDayPage?) {
        self.home = home
        self.planning = planning
        self.planPage = planPage
    }

    var routes: [HomeRoute] {
        guard let planning else { return home }
        return home + [.plan(day: planning)] + (planPage?.path ?? []).map(HomeRoute.planned)
    }

    init(routes: [HomeRoute]) {
        guard let index = routes.lastIndex(where: { if case .plan = $0 { true } else { false } }),
              case .plan(let day) = routes[index] else {
            self.init(home: routes, planning: nil, planPage: nil)
            return
        }
        let top: PlanDayPage? = if index < routes.count - 1, case .planned(let page) = routes.last { page } else { nil }
        self.init(home: Array(routes[..<index]), planning: day, planPage: top)
    }
}

extension [HomeRoute] {
    /// Without the session on top and its sets, which are one page on iPad and
    /// two on iPhone. `staysInWeek`: the week has the session's breakdown
    /// beside it, so a session opened from there stays chosen in it. Where the
    /// week has no room for that, the session covers Home and Back uncovers it.
    func leavingSession(staysInWeek: Bool) -> [HomeRoute] {
        var kept = self
        if case .sets = kept.last { kept.removeLast() }
        if kept.count > 1 || !staysInWeek { _ = kept.popLast() }
        return kept
    }

    /// The workout that is open, or that one of its pages belongs to.
    var openWorkoutID: String? {
        switch last {
        case .workout(let id), .inWorkout(let id, _): id
        default: nil
        }
    }

    /// The pages open inside workout `id`, which has a stack of its own on iPad.
    func inside(workout id: String) -> [HomeRoute] {
        guard let index = lastIndex(of: .workout(id: id)) else { return [] }
        return Array(self[(index + 1)...])
    }

    /// The same, set. Home may be showing the workout by its own choice, and
    /// what is opened inside it is the player's.
    func setting(_ pages: [HomeRoute], inside id: String) -> [HomeRoute] {
        guard let index = lastIndex(of: .workout(id: id)) else { return pages.isEmpty ? self : [.workout(id: id)] + pages }
        return self[...index] + pages
    }
}

/// What the work area beside Home shows on iPad.
enum HomeWork: Equatable, Sendable {
    /// The week. `breakdown` is the session the player asked for; without one
    /// the page picks the chosen day's first.
    case week(breakdown: String?)
    case month
    case compare
    case energy
    case workout(id: String)
    /// A session with one exercise's sets beside it; without an exercise the page picks one.
    case session(planID: String, exerciseID: String?)
    case holding(id: String)

    /// What the player opened, or nil while the page is left to itself.
    ///
    /// `showsBreakdownBeside`: the week already has room for a session's XP
    /// beside the day, so opening a session from it chooses it there. Only a
    /// session opened from elsewhere, or one exercise of it, takes a page.
    init?(opened path: [HomeRoute], showsBreakdownBeside: Bool) {
        switch path.last {
        case .energy: self = .energy
        case .month: self = .month
        case .compare: self = .compare
        case .workout(let id), .inWorkout(let id, _): self = .workout(id: id)
        case .session(let planID):
            self = showsBreakdownBeside && path.count == 1 ? .week(breakdown: planID) : .session(planID: planID, exerciseID: nil)
        case .sets(let planID, let exerciseID): self = .session(planID: planID, exerciseID: exerciseID)
        case .holding(let id): self = .holding(id: id)
        case .plan, .planned, nil: return nil
        }
    }

    var isForecast: Bool {
        switch self {
        case .week, .month, .compare, .session: true
        case .energy, .workout, .holding: false
        }
    }

    var isWorkout: Bool {
        if case .workout = self { true } else { false }
    }

    var holdingID: String? {
        if case .holding(let id) = self { id } else { nil }
    }

    /// What Home opens on: this week's forecast; without one the latest
    /// workout, or Energy before there is any.
    static func opening(hasForecast: Bool, latestWorkoutID: String?) -> HomeWork {
        if hasForecast { return .week(breakdown: nil) }
        return latestWorkoutID.map { .workout(id: $0) } ?? .energy
    }
}

extension XPForecastWeekModel {
    /// The day the week opens on beside Home, before the player has chosen one.
    /// Today, unless today is empty and there is training still ahead this
    /// week: then the next of it, because an empty day would leave the work
    /// area with nothing to say.
    var openingTile: Tile? {
        func hasTraining(_ tile: Tile) -> Bool { !tile.sessions.isEmpty || tile.actual != nil }
        if let today = tiles.first(where: \.isToday) {
            guard !hasTraining(today) else { return today }
            return tiles.first { $0.day.start > today.day.start && !$0.sessions.isEmpty } ?? today
        }
        return tiles.first(where: hasTraining) ?? tiles.first
    }
}

extension XPForecastWeekModel.Tile {
    /// "+5"; "?" for training whose estimate leaves something out and gains no
    /// level without it, which "+0" would call worth nothing.
    var figure: String? {
        if levels > 0 { return "+\(levels)" }
        return sessions.contains { !$0.coverage.isComplete } ? "?" : nil
    }
}

extension XPForecastSessionPayload {
    /// The exercise whose sets open first: one still waiting for a weight,
    /// otherwise the first.
    var openingExerciseID: String? {
        (exercises.first { ($0.unweightedSetCount ?? 0) > 0 && !$0.usesBodyMass } ?? exercises.first)?.exerciseID
    }
}
