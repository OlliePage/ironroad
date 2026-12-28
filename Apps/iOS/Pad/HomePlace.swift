import Foundation
import IronroadCore
import Observation
import SwiftUI

/// What is open over Home, or beside it.
@MainActor @Observable
final class HomePlace {
    /// What the player opened, first to last. Empty while Home shows its own
    /// choice, which is never written here: a window that narrows to the
    /// iPhone's layout opens only what was asked for.
    private(set) var path: [HomeRoute] = []
    /// The month's chosen day, and the set open for changing.
    var monthDay: Date?
    var openSet: HomeOpenSet?
    /// The exercise the open session began at, when the player named none. It
    /// stays, though a session opens at whichever still has no weight, and this
    /// one has just been given its own.
    private(set) var openingExerciseID: String?
    /// The open workout's read, which the pages inside it are drawn from too.
    @ObservationIgnored private var workout: PhoneWorkoutDetailViewModel?
    /// Its row in the Log, for its page to be drawn from if the row goes while
    /// a page inside it is open.
    @ObservationIgnored private var workoutSummary: WorkoutSummaryPayload?

    #if DEBUG
    /// Pictures of what no demo's data can bring about.
    private(set) var showsEnergyFromElsewhere = false
    private(set) var showsIPhonePage = false
    /// Another iPad's page, for a picture taken on this one.
    private(set) var pictureSize: CGSize?
    /// A bonus weekend that has begun, for a picture of its banner.
    private(set) var pictureWeekend: BonusWeekend?
    #endif

    /// Opens `route` beside Home, in place of whatever stood there.
    func open(_ route: HomeRoute) { set([route]) }

    /// Opens `route` over what already stands there, with a way back to it.
    func push(_ route: HomeRoute) { set(path + [route]) }

    func back() { set(Array(path.dropLast())) }

    /// Back to Home's own choice.
    func close() { set([]) }

    /// One exercise of the session that is open, in place of another.
    func choose(exerciseID: String, planID: String) {
        var kept = path
        if case .sets = kept.last { kept.removeLast() }
        if kept.last != .session(planID: planID) { kept.append(.session(planID: planID)) }
        set(kept + [.sets(planID: planID, exerciseID: exerciseID)])
    }

    /// Back from a session that has its sets beside it.
    func leaveSession(staysInWeek: Bool) { set(path.leavingSession(staysInWeek: staysInWeek)) }

    /// The session or the workout on show no longer exists. The month that a
    /// session was opened from stays.
    func closeWhatIsGone() {
        if openPlanID == nil { close() } else { leaveSession(staysInWeek: false) }
    }

    /// The iPad's week draws an open session in its own day, which the iPhone's
    /// Home does not choose when it opens one. `afterPlanning`: the player has
    /// gone to another day since, so the week stays there and the session closes.
    func matchDay(in forecast: XPForecastPhoneStore?, afterPlanning: Bool = false) {
        guard case .session(let planID)? = path.first, let forecast, let tile = forecast.chosenTile,
              !tile.sessions.contains(where: { $0.planID == planID }) else { return }
        if afterPlanning, path.count == 1 { close() } else { forecast.showDay(of: planID) }
    }

    func opened(at exerciseID: String?) { openingExerciseID = exerciseID }

    private func set(_ new: [HomeRoute]) {
        guard new != path else { return }
        path = new
        openSet = nil
        openingExerciseID = nil
        if !new.contains(.month) { monthDay = nil }
        if let id = workout?.workoutID, !new.contains(.workout(id: id)) { forgetWorkout() }
    }

    private func forgetWorkout() {
        workout = nil
        workoutSummary = nil
    }

    /// The read of a workout that is open here. `summary` is its row in the
    /// Log, while it has one.
    func workout(_ id: String, summary: WorkoutSummaryPayload? = nil, settings: ConnectionSettings,
                 request: @escaping @Sendable (URL, String, String) async throws -> WorkoutDetailPayload = PhoneActivityAPI.detail)
        -> PhoneWorkoutDetailViewModel {
        if let summary { workoutSummary = summary }
        if let workout, workout.workoutID == id { return workout }
        let model = PhoneWorkoutDetailViewModel(workoutID: id, settings: settings, request: request)
        workout = model
        return model
    }

    func summary(of id: String) -> WorkoutSummaryPayload? { workoutSummary.flatMap { $0.id == id ? $0 : nil } }

    /// The pages open inside a workout that stands beside Home on iPad.
    func pages(inside id: String) -> Binding<[HomeRoute]> {
        Binding { self.path.inside(workout: id) } set: { self.set(self.path.setting($0, inside: id)) }
    }

    /// The iPhone's pages over Home, in the order they were opened, with
    /// planning the week, which `plan` keeps, on top.
    func pages(with plan: PlanPlace) -> Binding<[HomeRoute]> {
        Binding {
            HomePages(home: self.path, planning: plan.openedOn, planPage: plan.dayPage).routes
        } set: { new in
            let pages = HomePages(routes: new)
            if let day = pages.planning {
                if plan.openedOn != day { plan.open(on: day) }
                plan.dayPage = pages.planPage
            } else if plan.isOpen {
                plan.close()
            }
            self.set(pages.home)
        }
    }

    /// How many pages lie under `route` and with it over Home.
    func depth(of route: HomeRoute, plan: PlanPlace) -> Int {
        let pages = pages(with: plan).wrappedValue
        return (pages.lastIndex(of: route) ?? 0) + 1
    }

    /// The planned session that is open, or whose sets are.
    var openPlanID: String? {
        switch path.last {
        case .session(let planID), .sets(let planID, _): planID
        default: nil
        }
    }

    /// Opens the page a tapped planner notification names, once.
    func follow(_ forecast: XPForecastPhoneStore?, plan: PlanPlace) {
        guard let forecast, let destination = forecast.nudgeDestination else { return }
        switch destination {
        case .session(let planID):
            plan.close()
            open(.session(planID: planID))
        case .plan(let day):
            close()
            plan.open(on: day)
        }
        forecast.nudgeDestination = nil
    }

    func clear() {
        set([])
        monthDay = nil
        openSet = nil
        forgetWorkout()
    }

    #if DEBUG
    /// The words after `home` in `--ironroad-open=`, for a picture or a screen
    /// test that starts with something already open: `month`, `month/2026-10-10`,
    /// `compare`, `energy`, `energy/elsewhere`, `workout/<id>`,
    /// `workout/<id>/<exercise's number>`, `session/<plan>`,
    /// `session/<plan>/<exercise>`. Before any of them, `iphone` for the
    /// iPhone's own layout, a page's size such as `987x605`, or `weekend` for a
    /// bonus weekend.
    func open(_ words: [String]) {
        let sides = (words.first ?? "").split(separator: "x").compactMap { Double($0) }
        if sides.count == 2 {
            pictureSize = CGSize(width: sides[0], height: sides[1])
            return open(Array(words.dropFirst()))
        }
        switch words.first {
        case "iphone":
            showsIPhonePage = true
            open(Array(words.dropFirst()))
        case "weekend":
            pictureWeekend = BonusWeekend(startsAt: Date().addingTimeInterval(-3600))
            open(Array(words.dropFirst()))
        case "month":
            open(.month)
            // The game's days begin at midnight in London.
            let days = Date.ISO8601FormatStyle(timeZone: TimeZone(identifier: "Europe/London") ?? .current).year().month().day()
            monthDay = words.dropFirst().first.flatMap { try? days.parse($0) }
        case "compare": open(.compare)
        case "energy":
            open(.energy)
            showsEnergyFromElsewhere = words.dropFirst().first == "elsewhere"
        case "workout":
            guard words.count > 1 else { return }
            open(.workout(id: words[1]))
            if let exercise = words.dropFirst(2).first.flatMap(Int.init) {
                push(.inWorkout(id: words[1], .exercise(workout: words[1], exercise, under: nil)))
            }
        case "session":
            guard words.count > 1 else { return }
            open(.session(planID: words[1]))
            if words.count > 2 {
                push(.sets(planID: words[1], exerciseID: words[2]))
                openSet = words.dropFirst(3).first.flatMap(Int.init).map { HomeOpenSet(exerciseID: words[2], index: $0, editsWeight: true) }
            }
        default: break
        }
    }
    #endif
}

/// The set of an exercise that is open for changing, and which of its figures.
struct HomeOpenSet: Equatable {
    let exerciseID: String
    let index: Int
    let editsWeight: Bool
}

private struct HomeKeepsPathKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether what Home opens is listed in `HomePlace`, so that the window can
    /// change its layout and find it again. Home drawn by itself, as a preview
    /// is, has no such list.
    var homeKeepsPath: Bool {
        get { self[HomeKeepsPathKey.self] }
        set { self[HomeKeepsPathKey.self] = newValue }
    }
}

/// A link on Home's pages, listed in `HomePlace` wherever the page has a place
/// in that list.
struct HomeLink<Destination: View, Label: View>: View {
    let route: HomeRoute?
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label
    @Environment(\.homeKeepsPath) private var homeKeepsPath

    init(_ route: HomeRoute?, @ViewBuilder destination: @escaping () -> Destination, @ViewBuilder label: @escaping () -> Label) {
        self.route = route
        self.destination = destination
        self.label = label
    }

    var body: some View {
        if homeKeepsPath, let route {
            NavigationLink(value: route, label: label).phoneLinkIndicatorHidden()
        } else {
            NavigationLink(destination: destination, label: label).phoneLinkIndicatorHidden()
        }
    }
}
