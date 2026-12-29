import Foundation

// What the XP Forecast screens show, worked out from the API payloads with
// no SwiftUI, so the phone's views stay thin and these rules are tested on
// any platform. Copy is UK English and never names the provider.

public enum XPForecastText {
    /// "9,738".
    public static func whole(_ xp: Double) -> String { XPFormat.whole(xp) }

    /// "≈ 9,738": every estimate carries the sign; earned XP never does.
    public static func estimate(_ xp: Double) -> String { "≈ " + XPFormat.whole(xp) }

    /// "+9,214" for XP already earned.
    public static func earned(_ xp: Double) -> String { "+" + XPFormat.whole(xp) }

    /// "7 › 11": so far, then by the end of the period.
    public static func soFarBy(_ soFar: Int, _ byEnd: Int) -> String { "\(soFar) › \(byEnd)" }

    /// "43 in 2 workouts", counted in repeats of the same workout.
    public static func nextLevel(_ next: XPForecastNextLevelPayload) -> String? {
        guard let repeats = next.repeats else { return nil }
        return "\(next.level) in \(repeats) workout\(repeats == 1 ? "" : "s")"
    }

    /// "Sat 3 Oct", in the calendar's zone.
    public static func shortDate(_ date: Date, calendar: XPForecastCalendar) -> String {
        let day = calendar.day(containing: date)
        let weekday = calendar.dayTitle(day).split(separator: " ").first.map { String($0.prefix(3)) } ?? ""
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(weekday) \(day.day) \(months[day.month - 1])"
    }

    /// "6 exercises", or "4 of 6 estimated" where its XP leaves some of them out.
    public static func exercises(_ count: Int, coverage: XPForecastCoveragePayload?) -> String {
        let exercises = "\(count) exercise\(count == 1 ? "" : "s")"
        guard let coverage, !coverage.isComplete, coverage.exerciseCount > 0 else { return exercises }
        // Every one of them may have a figure, and one only for some of its sets.
        return coverage.notEstimatedExerciseCount == 0 ? exercises + " · partly estimated"
            : "\(coverage.estimatedExerciseCount) of \(coverage.exerciseCount) estimated"
    }

    /// A past session's line in the picker: when, then the exercise count
    /// or the distance and time ("Sat 3 Oct · 1.5 km · 35 min").
    public static func pastSessionMeta(_ session: XPForecastPastSessionPayload, calendar: XPForecastCalendar) -> String {
        var parts = [shortDate(session.occurredAt, calendar: calendar)]
        if let count = session.exerciseCount {
            parts.append("\(count) exercise\(count == 1 ? "" : "s")")
        }
        if let metres = session.distanceMetres, metres > 0 {
            if metres < 1_000 {
                parts.append("\(Int(metres.rounded())) m")
            } else {
                let tenths = (metres / 100).rounded() / 10
                parts.append((tenths == tenths.rounded() ? String(Int(tenths)) : String(format: "%.1f", tenths)) + " km")
            }
        }
        if let seconds = session.activeSeconds, seconds > 0 {
            let minutes = Int((seconds / 60).rounded())
            parts.append(minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min")
        }
        return parts.joined(separator: " · ")
    }

    /// Plan your week's line under a repeated past session.
    public static func repeatsSession(from date: Date, calendar: XPForecastCalendar) -> String {
        "Repeats your session from \(shortDate(date, calendar: calendar))."
    }

    /// "+4 levels", "+1 level".
    public static func levels(_ count: Int) -> String { "+\(count) level\(count == 1 ? "" : "s")" }

    /// When something lands, relative to today: "today", "tomorrow", "on
    /// Thursday" this week, "next Monday" next week, else "on 3 Nov".
    public static func when(_ date: Date, today: Date, calendar: XPForecastCalendar) -> String {
        let day = calendar.day(containing: date)
        let todayDay = calendar.day(containing: today)
        if day == todayDay { return "today" }
        if calendar.end(of: todayDay) == day.start { return "tomorrow" }
        let name = calendar.dayTitle(day).split(separator: " ").first.map(String.init) ?? ""
        switch calendar.weekOffset(of: date, from: today) {
        case 0: return "on \(name)"
        case 1: return "next \(name)"
        default:
            let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            return "on \(day.day) \(months[day.month - 1])"
        }
    }

    /// A short day name: "Today", "Tomorrow", a weekday within the next
    /// six days, else "Mon 19 Oct".
    public static func dayName(_ date: Date, today: Date, calendar: XPForecastCalendar) -> String {
        let day = calendar.day(containing: date)
        let todayDay = calendar.day(containing: today)
        if day == todayDay { return "Today" }
        if calendar.end(of: todayDay) == day.start { return "Tomorrow" }
        let full = calendar.dayTitle(day).split(separator: " ").first.map(String.init) ?? ""
        if day.start.timeIntervalSince(todayDay.start) < 6.5 * 86_400 { return full }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(full.prefix(3)) \(day.day) \(months[day.month - 1])"
    }

    /// "≈ Power 40 · Dec", the next round milestone if the plan holds.
    public static func milestone(_ milestone: XPForecastPowerDatePayload, calendar: XPForecastCalendar) -> String {
        guard let date = milestone.reachedAt else { return "Power \(milestone.power)" }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "≈ Power \(milestone.power) · \(months[calendar.day(containing: date).month - 1])"
    }

    /// "Rest 2:30".
    public static func rest(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded())
        return String(format: "Rest %d:%02d", whole / 60, whole % 60)
    }

    /// One set as the routine screens show it: "W 60×8", "100×6",
    /// "90×8–10" for a range, "×12" with no weight, "60 s" for a hold.
    public static func set(_ set: XPForecastRoutineSetPayload) -> String {
        let prefix = set.kind == "warmup" ? "W " : (set.kind == "failure" ? "F " : (set.kind == "dropset" ? "D " : ""))
        let reps: String
        if let start = set.repRangeStart, let end = set.repRangeEnd, end > start {
            reps = "\(number(start))–\(number(end))"
        } else if let count = set.repetitions {
            reps = number(count)
        } else if let seconds = set.durationSeconds {
            return prefix + "\(number(seconds)) s"
        } else if let metres = set.distanceMetres {
            return prefix + (metres >= 1000 ? "\(number(metres / 1000)) km" : "\(number(metres)) m")
        } else {
            reps = "?"
        }
        guard let weight = set.weightKilograms, weight > 0 else { return prefix + "×" + reps }
        return prefix + number(weight) + "×" + reps
    }

    /// "4 × 8 · 80 kg" when every working set matches, otherwise the count.
    public static func summary(_ sets: [XPForecastPlannedSetPayload]) -> String {
        let working = sets.filter { $0.kind != "warmup" }
        guard let first = working.first else { return "\(sets.count) sets" }
        let same = working.allSatisfy { $0.weightKilograms == first.weightKilograms && $0.repetitions == first.repetitions }
        guard same else { return "\(working.count) sets" }
        let weight = first.weightKilograms > 0 ? " · \(number(first.weightKilograms)) kg" : ""
        return "\(working.count) × \(number(first.repetitions))\(weight)"
    }

    /// How many sets there are to do. Warm-ups count only where there is
    /// nothing else, as in `LiveWorkout.setsDone`.
    public static func setCount(_ sets: [XPForecastRoutineSetPayload]) -> Int {
        let working = sets.count { $0.kind != "warmup" }
        return working == 0 ? sets.count : working
    }

    /// A weight or count without a trailing ".0": "82.5", "100".
    public static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    public static func problem(_ problem: XPForecastLibraryProblem) -> String {
        switch problem {
        case .unauthorised: "Your routines could not be read. Check the connection in Settings."
        case .throttled: "Too many requests just now. Try again in a minute."
        case .unavailable: "Your routines could not be reached. Showing the last saved copy."
        }
    }
}

/// The one notice a planned session shows for everything its estimate leaves
/// out, in the game's voice: the exercises with no weight yet (each tappable
/// into the weight editor) and, under the same heading, any other gap on a
/// line of its own.
public struct XPForecastGapNotice: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        /// The gap itself, not its place in the list: the page behind a row
        /// stays open while the rows before it go.
        public let id: String
        public let title: String
        /// The exercise to open in the weight editor; nil when there is nothing to weigh.
        public let exerciseID: String?
        /// The short line for a gap that is not a missing weight.
        public let line: String?
    }

    public static let unweighedHeading = "UNWEIGHED"
    public static let notEstimatedHeading = "NOT ESTIMATED"
    public static let unweighedBody = "No forecast available"
    public static let addWeight = "Add weight ›"

    public let unweighed: [Row]
    public let others: [Row]

    public init(coverage: XPForecastCoveragePayload, exercises: [XPForecastExercisePayload]) {
        var unweighed: [Row] = []
        var others: [Row] = []
        var seen = Set<String>()
        for gap in coverage.notEstimated {
            let key = "\(gap.exerciseIndex ?? -1)|\(gap.notEstimatedKind?.rawValue ?? gap.reason)|\(gap.exerciseTitle)"
            guard seen.insert(key).inserted else { continue }
            if gap.notEstimatedKind == .noWeight {
                let id = exercises.first { exercise in
                    exercise.sets.contains { $0.exerciseIndex == gap.exerciseIndex }
                }?.exerciseID
                unweighed.append(Row(id: key, title: gap.exerciseTitle, exerciseID: id, line: nil))
            } else {
                others.append(Row(id: key, title: gap.exerciseTitle, exerciseID: nil,
                                  line: gap.notEstimatedKind?.shortLine ?? gap.reason))
            }
        }
        self.unweighed = unweighed
        self.others = others
    }

    public var isEmpty: Bool { unweighed.isEmpty && others.isEmpty }
    public var heading: String { unweighed.isEmpty ? Self.notEstimatedHeading : Self.unweighedHeading }
}

extension XPForecastSessionPayload {
    /// What the what-if editor works from. Nil when the server scores under a
    /// version this app has no rules for: it could only show 0 XP there.
    public var whatIfContext: XPForecastScoringContextPayload? {
        guard let scoringContext, ScoringVersion.supported(id: scoringContext.scoringVersion) != nil else { return nil }
        return scoringContext
    }

    /// The editor's line under `XPForecastGapNotice.notEstimatedHeading` when
    /// it has nothing to edit.
    public var whatIfEmptyMessage: String {
        scoringContext != nil && whatIfContext == nil
            ? "Update the app to try changes here."
            : "This exercise has no sets that can be estimated."
    }
}

/// How far Power is through its current level, 0 to 1, from the same
/// weighted sum `HeadlineNumbers.powerLevel` rounds: Power ticks over when
/// the sum passes the next half step.
public enum XPForecastPower {
    public static func progress(_ standing: XPForecastStandingPayload) -> Double {
        let weight = Skill.allCases.reduce(0) { $0 + $1.powerGroup.levelWeight }
        let sum = Skill.allCases.reduce(0) { total, skill in
            total + skill.powerGroup.levelWeight * min(LevelCurve.maximumLevel, max(LevelCurve.minimumLevel, standing.level(skill)))
        }
        let power = Double(HeadlineNumbers.powerLevel(levelsBySkill: Dictionary(uniqueKeysWithValues:
            Skill.allCases.map { ($0, standing.level($0)) })))
        guard power < Double(LevelCurve.maximumLevel) else { return 1 }
        return min(1, max(0, (Double(sum) - (power - 0.5) * Double(weight)) / Double(weight)))
    }
}

private extension XPForecastPayload {
    var missedByDay: [String: [String]] {
        Dictionary(grouping: (endedPlans ?? []).filter { !$0.isDone }, by: \.day).mapValues { $0.map(\.title) }
    }
}

/// The skill that gains the most XP on a day, from what was earned and the
/// sessions still ahead together.
private func leadingSkill(_ actual: XPForecastActualDayPayload?, _ sessions: [XPForecastSessionPayload]) -> Skill? {
    var totals: [Skill: Double] = [:]
    var rows = actual?.skills ?? []
    for session in sessions { rows += session.skills }
    for row in rows { if let skill = Skill(rawValue: row.skill) { totals[skill, default: 0] += row.xp } }
    return Skill.allCases.filter { (totals[$0] ?? 0) > 0 }.max { (totals[$0] ?? 0) < (totals[$1] ?? 0) }
}

/// One week of the strip: seven tiles and the totals under them. A tile's
/// figures cover what was earned that day and what is still ahead on it.
public struct XPForecastWeekModel: Sendable, Equatable {
    public struct Tile: Sendable, Equatable, Identifiable {
        public let day: XPForecastCalendar.Day
        public let weekday: String
        public let state: XPForecastCalendar.DayState
        public let isToday: Bool
        public let canPlan: Bool
        /// The sessions still ahead: none on a done day.
        public let sessions: [XPForecastSessionPayload]
        public let actual: XPForecastActualDayPayload?
        /// The names of what was planned for a day gone by and not done on it,
        /// whatever else was.
        public let missed: [String]

        public var id: Date { day.start }

        /// The one icon: the skill that gains the most XP that day.
        public var topSkill: Skill? {
            if let actual, sessions.isEmpty { return actual.topSkill.flatMap(Skill.init(rawValue:)) }
            return leadingSkill(actual, sessions)
        }

        /// What the tile draws: the day's top skill; without one, a tick once
        /// it is done, a cross where it was missed, a plus while it is empty and
        /// can be planned, else nothing.
        public enum Icon: Sendable, Equatable {
            case skill(Skill)
            case done
            case missed
            case add
            case blank
        }

        public var icon: Icon {
            if let topSkill { return .skill(topSkill) }
            if state == .done { return .done }
            if state == .missed { return .missed }
            return canPlan && sessions.isEmpty ? .add : .blank
        }

        public var levels: Int {
            sessions.reduce(actual?.levelsGained ?? 0) { $0 + $1.levelsGained }
        }

        public var raisesPower: Bool {
            if let actual, actual.raisesPower { return true }
            return sessions.contains { $0.raisesPower }
        }

        public var xp: Double { sessions.reduce(actual?.xp ?? 0) { $0 + $1.xp } }
        public var kinetics: Int64 { sessions.reduce(actual?.kineticsForged ?? 0) { $0 + $1.kineticsForged } }
    }

    public let tiles: [Tile]
    public let label: String
    public let weekOffset: Int
    public let totalLevel: String
    public let levels: String
    public let kinetics: String
    /// "+11 levels" against no training over the same period.
    public let againstRest: String
    public let hasPlan: Bool
    /// How much of its plan a week that has ended kept. Nil while it runs, and
    /// where nothing was planned.
    public let kept: Kept?

    public struct Kept: Sendable, Equatable {
        /// Sessions done on the day they were planned for.
        public let done: Int
        public let planned: Int

        public static let title = "Done as planned"
        public var isShort: Bool { done < planned }
        /// "3 of 5 sessions".
        public var words: String { "\(done) of \(planned) session\(planned == 1 ? "" : "s")" }
    }

    /// Without a payload this is a week that has not been read: only its name
    /// and its days, drawn like days gone by, with nothing to plan on them.
    public init(payload: XPForecastPayload?, weekOffset: Int, today: Date, calendar: XPForecastCalendar) {
        let days = calendar.week(containing: today, offset: weekOffset)
        let sessionsByDay = Dictionary(grouping: payload?.sessions ?? [], by: \.day)
        let actualByDay = Dictionary(uniqueKeysWithValues: (payload?.actualDays ?? []).map { ($0.day, $0) })
        let missedByDay = payload?.missedByDay ?? [:]
        tiles = days.map { day in
            let key = String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
            let actual = actualByDay[key]
            let planned = sessionsByDay[key] ?? [], missed = missedByDay[key] ?? []
            let state = payload == nil ? .past
                : calendar.state(of: day, today: today, hasActual: actual != nil, plannedCount: planned.count, missedCount: missed.count)
            // An answer read before midnight can still list a session on a
            // day that has since passed.
            return Tile(day: day, weekday: calendar.shortWeekday(day).uppercased(), state: state,
                        isToday: calendar.isToday(day, today: today),
                        canPlan: payload != nil && calendar.canPlan(day, today: today),
                        sessions: state == .done ? [] : planned, actual: actual, missed: missed)
        }
        kept = if let payload, payload.isOver, let ended = payload.endedPlans, !ended.isEmpty {
            Kept(done: ended.filter(\.isDone).count, planned: ended.count)
        } else { nil }
        label = calendar.weekLabel(days, today: today)
        self.weekOffset = weekOffset
        guard let payload else {
            (totalLevel, levels, kinetics, againstRest, hasPlan) = ("", "", "", "", false)
            return
        }
        totalLevel = "\(payload.periodStart.totalLevel) › \(payload.plan.end.totalLevel)"
        let soFar = payload.levelsSoFar
        let byEnd = payload.levelsByEnd
        levels = soFar > 0 && weekOffset == 0 ? XPForecastText.soFarBy(soFar, byEnd) : "+\(byEnd)"
        kinetics = payload.kineticsSoFar > 0 && weekOffset == 0
            ? "\(payload.kineticsSoFar) › \(payload.kineticsByEnd)" : "+\(payload.kineticsByEnd)"
        againstRest = XPForecastText.levels(max(0, payload.plan.end.totalLevel - payload.rest.end.totalLevel))
        hasPlan = !payload.sessions.isEmpty
    }

    /// The week the payload covers, as it stood when it was read.
    public init(payload: XPForecastPayload, calendar: XPForecastCalendar) {
        self.init(payload: payload, weekOffset: calendar.weekOffset(of: payload.from, from: payload.asOf),
                  today: payload.asOf, calendar: calendar)
    }
}

/// Home's Your progress, once a plan exists, and the folded summary row.
public struct XPForecastHomeModel: Sendable, Equatable {
    /// "36 on Thursday" and the bar's progress through the current Power.
    public let nextPower: String?
    /// "Next · Monday", "Push A", "+4 levels".
    public let nextSessionWhen: String?
    public let nextSessionTitle: String?
    public let nextSessionLevels: String?
    public let nextSessionPlanID: String?
    /// The folded row: "+11 levels", "+7" Kinetics, "495 › 506".
    public let summaryLevels: String
    public let summaryKinetics: String
    public let summaryTotal: String
    public let hasPlan: Bool
    /// The bar under "36 on Thursday": earned progress now, and the planned
    /// gain to the end of the period (the rest of the bar if Power rises).
    public let powerProgress: Double
    public let powerPlannedGain: Double

    public init(payload: XPForecastPayload, today: Date, calendar: XPForecastCalendar) {
        powerProgress = XPForecastPower.progress(payload.now)
        powerPlannedGain = payload.plan.end.power > payload.now.power
            ? 1 - powerProgress
            : max(0, XPForecastPower.progress(payload.plan.end) - powerProgress)
        if let power = payload.nextPower, let date = power.reachedAt {
            nextPower = "\(power.power) \(XPForecastText.when(date, today: today, calendar: calendar))"
        } else {
            nextPower = nil
        }
        if let id = payload.nextLevellingPlanID, let session = payload.sessions.first(where: { $0.planID == id }) {
            nextSessionWhen = "Next · " + XPForecastText.dayName(session.plannedAt, today: today, calendar: calendar)
            nextSessionTitle = session.title
            nextSessionLevels = XPForecastText.levels(session.levelsGained)
            nextSessionPlanID = session.planID
        } else {
            nextSessionWhen = nil
            nextSessionTitle = nil
            nextSessionLevels = nil
            nextSessionPlanID = nil
        }
        summaryLevels = XPForecastText.levels(payload.levelsByEnd)
        summaryKinetics = "+\(payload.kineticsByEnd)"
        summaryTotal = "\(payload.periodStart.totalLevel) › \(payload.plan.end.totalLevel)"
        // A week whose last session is done still has its figures.
        hasPlan = !payload.sessions.isEmpty || !payload.actualDays.isEmpty || payload.nextPower != nil
    }
}

/// The Month view: a Monday-first grid with neighbouring days greyed, and
/// the end-of-month card.
public struct XPForecastMonthModel: Sendable, Equatable {
    public struct Cell: Sendable, Equatable, Identifiable {
        public let day: XPForecastCalendar.Day
        public let inMonth: Bool
        public let state: XPForecastCalendar.DayState
        public let isToday: Bool
        /// The sessions still ahead: none on a done day.
        public let sessions: [XPForecastSessionPayload]
        public let actual: XPForecastActualDayPayload?
        /// As on a week's tile.
        public let missed: [String]

        public var id: Date { day.start }
        /// The one icon. With nothing earned yet it is the first session's.
        public var topSkill: Skill? {
            if let actual, !sessions.isEmpty { return leadingSkill(actual, sessions) }
            return (actual?.topSkill ?? sessions.first?.topSkill).flatMap(Skill.init(rawValue:))
        }
        public var levels: Int { sessions.reduce(actual?.levelsGained ?? 0) { $0 + $1.levelsGained } }
        public var raisesPower: Bool {
            if let actual, actual.raisesPower { return true }
            return sessions.contains { $0.raisesPower }
        }
        /// A future day with nothing on it: dashed, "Free".
        public var isFree: Bool { inMonth && state == .free }
    }

    public let cells: [Cell]
    public let label: String
    public let monthOffset: Int
    public let endPower: Int
    public let endTotalLevel: Int
    /// More than about three months ahead the end figures are too far out
    /// to show; only the milestone date is given.
    public let showsEndFigures: Bool
    public let milestone: String?

    /// Without a payload this is a month that has not been read: only its name
    /// and its days, drawn like days gone by.
    public init(payload: XPForecastPayload?, monthOffset: Int, today: Date, calendar: XPForecastCalendar) {
        let days = calendar.month(containing: today, offset: monthOffset)
        let first = days.first!
        let leading = calendar.week(containing: first.start)
        let last = days.last!
        let trailing = calendar.week(containing: last.start)
        var grid: [XPForecastCalendar.Day] = leading.filter { $0.start < first.start } + days
        grid += trailing.filter { $0.start > last.start }
        let sessionsByDay = Dictionary(grouping: payload?.sessions ?? [], by: \.day)
        let actualByDay = Dictionary(uniqueKeysWithValues: (payload?.actualDays ?? []).map { ($0.day, $0) })
        let missedByDay = payload?.missedByDay ?? [:]
        cells = grid.map { day in
            let key = String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
            let inMonth = day.month == first.month
            let actual = inMonth ? actualByDay[key] : nil
            let planned = inMonth ? (sessionsByDay[key] ?? []) : [], missed = inMonth ? (missedByDay[key] ?? []) : []
            let state = payload == nil ? .past
                : calendar.state(of: day, today: today, hasActual: actual != nil, plannedCount: planned.count, missedCount: missed.count)
            return Cell(day: day, inMonth: inMonth, state: state, isToday: calendar.isToday(day, today: today),
                        sessions: state == .done ? [] : planned, actual: actual, missed: missed)
        }
        label = calendar.monthLabel(days, today: today)
        self.monthOffset = monthOffset
        endPower = payload?.plan.end.power ?? 0
        endTotalLevel = payload?.plan.end.totalLevel ?? 0
        showsEndFigures = payload != nil && monthOffset <= 3
        milestone = payload?.milestone.map { XPForecastText.milestone($0, calendar: calendar) }
    }
}
