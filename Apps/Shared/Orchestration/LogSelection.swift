import IronroadCore

/// One page of the Log. The iPhone lays these over one another; an iPad stands
/// them side by side. Each names its whole way down from the workout, so a page
/// sliding away still knows what it shows after the choice has moved on.
public enum LogRoute: Hashable, Sendable {
    case workout(String)
    case skill(workout: String, Skill)
    /// `under` is the skill whose sources it was opened from, if it was.
    case exercise(workout: String, Int, under: Skill?)
    case set(workout: String, exercise: Int, Int, under: Skill?)
    case lift(String)
}

/// What an arrow key opens in one of the Log's lists.
public enum LogArrowKeys {
    /// The row `steps` on from the `open` one, or nil at the ends. With none
    /// open, or one that a search has taken off the list, Down opens the first.
    public static func row(_ steps: Int, from open: String?, in rows: [String]) -> Int? {
        guard let place = open.flatMap(rows.firstIndex(of:)) else { return steps > 0 ? rows.indices.first : nil }
        return rows.indices.contains(place + steps) ? place + steps : nil
    }
}

/// Which workout is open in the Log, and what is open inside it.
public struct LogSelection: Equatable, Sendable {
    public enum Part: Hashable, Sendable {
        case exercise(Int)
        /// The exercise of a new best, opened from the new best's own card.
        case best(Int)
        case skill(Skill)
    }

    public private(set) var workoutID: String?
    /// False while the workout is only the one the page settled on by itself.
    /// An iPad always shows one; an iPhone then stays on its list.
    public private(set) var isOpened = false
    /// Nil until the player opens something inside the workout.
    public private(set) var part: Part?
    /// An exercise opened from a skill's sources, which it covers.
    public private(set) var sourceExercise: Int?
    public private(set) var openSet: Int?
    /// The list as last seen, to find what stood beside a workout now gone.
    private var order: [String] = []

    public init() {}

    // MARK: - The list

    /// The newest workout when nothing is open yet. A new one arriving moves
    /// nothing, and a deleted one gives way to the one below it, or above it
    /// when it was the last.
    public mutating func settle(on ids: [String]) {
        defer { order = ids }
        guard let open = workoutID, !ids.contains(open) else {
            if workoutID == nil { workoutID = ids.first }
            return
        }
        let present = Set(ids)
        let place = order.firstIndex(of: open)
        let below = place.flatMap { order[($0 + 1)...].first(where: present.contains) }
        let above = place.flatMap { order[..<$0].last(where: present.contains) }
        reset(to: below ?? above ?? ids.first)
    }

    public mutating func open(_ id: String) {
        if id != workoutID { reset(to: id) }
        isOpened = true
    }

    /// Back to the list, which then settles on the newest again.
    public mutating func closeWorkout() { reset(to: order.first) }

    // MARK: - Inside the workout

    public mutating func show(_ part: Part, set: Int? = nil) {
        isOpened = true
        self.part = part
        sourceExercise = nil
        openSet = set
    }

    public mutating func closePart() {
        part = nil
        sourceExercise = nil
        openSet = nil
    }

    /// Opens an exercise over the sources it was tapped in, or goes back to them.
    public mutating func showSource(_ exercise: Int?) {
        guard case .skill = part else { return }
        sourceExercise = exercise
        openSet = nil
    }

    /// Opens a set under its own row, one at a time.
    public mutating func toggle(set: Int, of exercise: Int) {
        isOpened = true
        if part == nil { part = .exercise(exercise) }
        openSet = openSet == set ? nil : set
    }

    /// The exercise in view: the one opened, or `first` when the player has
    /// opened nothing and there is room to show one.
    public func exercise(first: Int?) -> Int? {
        if let sourceExercise { return sourceExercise }
        switch part {
        case .exercise(let index), .best(let index): return index
        case .skill: return nil
        case nil: return first
        }
    }

    // MARK: - The iPhone's stack

    /// The pages over the list. Reading and writing this keeps the two layouts
    /// at one place: what was pushed is what is open, and the other way round.
    public var path: [LogRoute] {
        get {
            guard isOpened, let id = workoutID else { return [] }
            return [.workout(id)] + partPath(id) + setPath(id)
        }
        set {
            guard case .workout(let id)? = newValue.first else {
                if isOpened { closeWorkout() }
                return
            }
            open(id)
            readPart(Array(newValue.dropFirst()))
        }
    }

    /// What lies over the workout where its page has no second column. A set
    /// opens under its row there, so it is not a page.
    public var partRoutes: [LogRoute] {
        get { workoutID.map(partPath) ?? [] }
        set {
            guard newValue != partRoutes else { return }
            let set = newValue.last == partRoutes.last ? openSet : nil
            readPart(newValue)
            openSet = set
        }
    }

    private func partPath(_ id: String) -> [LogRoute] {
        switch part {
        case nil: []
        case .exercise(let index), .best(let index): [.exercise(workout: id, index, under: nil)]
        case .skill(let skill):
            [.skill(workout: id, skill)]
                + (sourceExercise.map { [.exercise(workout: id, $0, under: skill)] } ?? [])
        }
    }

    private func setPath(_ id: String) -> [LogRoute] {
        guard let openSet, let exercise = exercise(first: nil) else { return [] }
        var under: Skill?
        if case .skill(let skill) = part { under = skill }
        return [.set(workout: id, exercise: exercise, openSet, under: under)]
    }

    private mutating func readPart(_ routes: [LogRoute]) {
        let best: Int? = if case .best(let index) = part { index } else { nil }
        closePart()
        for route in routes {
            switch route {
            case .skill(_, let skill): part = .skill(skill)
            case .exercise(_, let index, let under):
                if under != nil { sourceExercise = index } else { part = index == best ? .best(index) : .exercise(index) }
            case .set(_, _, let index, _): openSet = index
            case .workout, .lift: break
            }
        }
    }

    private mutating func reset(to id: String?) {
        workoutID = id
        isOpened = false
        closePart()
    }
}
