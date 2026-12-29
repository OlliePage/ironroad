import Foundation
import IronroadCore

/// Which way "Your routines" was opened: from a day in the week, or from TRAIN.
public enum ChooserWay: Equatable, Sendable {
    case planning(day: Date), training
}

public enum ChooserPick: Hashable, Sendable {
    case routine(String), pastSession(String)
    /// Today's plan of a routine that has gone, or of a past session that is
    /// not in the list.
    case plan(String)

    /// What the lists and the plans call it. Nil for a plan with no row of its own there.
    fileprivate var listedID: String? {
        switch self {
        case .routine(let id), .pastSession(let id): id
        case .plan: nil
        }
    }
}

/// "Your routines", the same list for planning a workout and for starting one.
/// It is only words and marks; the screen draws them.
public struct ChooserModel: Equatable, Sendable {
    /// One thing that can be ticked.
    public struct Row: Equatable, Sendable, Identifiable {
        public let id: ChooserPick
        public let title, meta: String
        /// "≈ 9,738", or "?" when nothing in it could be estimated. Nil with no
        /// estimate.
        public let xpText: String?
        /// Why TRAIN ticks it, or the days that it is in the week already.
        public let reason: String?
        /// `reason` is that it is planned.
        public let isPlanned: Bool
        /// The raw skill it trains most, for its picture.
        public let topSkill: String?
        /// False when something in it is left out of its XP.
        public let isEstimated: Bool
        public let isTicked, isFromHevy, isNew, isNewer, hasPage: Bool
    }

    /// A folder, or the past sessions below the folders. Today's plans with no
    /// row of their own stand above them, in a group with no title.
    public struct Group: Equatable, Sendable, Identifiable {
        /// What an open folder is remembered by (`XPForecastFolderFolding`).
        public let id: String
        public let title, summary: String
        public let isTicked: Bool
        /// What a search left of it.
        public let rows: [Row]
        /// Said in place of the rows when there have never been any.
        public let empty: String?
    }

    /// The `id` of the group with no title, which is always open.
    public static let plansGroup = "planned"

    public let topLine, button: String
    public let canPress, goesBack: Bool
    public let groups: [Group]
    /// What is ticked, whether or not a search shows it.
    public let ticked: Set<ChooserPick>
    /// What TRAIN ticks by itself, to have in view when the list opens. It stays
    /// when the player ticks another, so that nothing moves under their finger.
    public let opensAt: ChooserPick?
    /// Today's plan that START begins, by its own ID, so that the changes made
    /// for the day are done and the finished workout settles it. Nil when it is
    /// a run or a swim, which has no sets.
    public let startsPlan: String?
    /// The exercise START opens, for a run or a swim that has no sets.
    public let startsExercise: WorkoutRecordingKind?
    /// The run or the swim that is first of today's plans. TRAIN's list opens
    /// on Exercises for it, set to what was planned.
    public let opensExercise: TrainPlannedToday?
    /// An exercise can be added to the week by itself. An older server takes none.
    public let takesExercises: Bool
    /// So can one lift, from All exercises.
    public let takesLifts: Bool
    /// What is planned by itself for today, wherever in the day it stands.
    private let exercises: [TrainPlannedToday]
    /// What is ticked, and the week with it. Nil without a reading.
    public let xp, week, weekKinetics: String?
    /// "THIS WEEK", or "THAT WEEK" for a day in a later one.
    public let weekHead: String
    /// How many of those ticked are not in `xp` whole.
    public let notEstimated: Int
    /// The levels that the ticked would bring if they were done now, two at most.
    public let inReach: [XPForecastLevelUpPayload]

    /// Planning asks `home` only for the levels in reach, which are then the same
    /// in both. `library` as it was read for the day being planned, or, in training, for
    /// today: leave out one read for another day. `past` is read with it, and
    /// with no `library` its rows have no XP. `ticked` is one place's alone, and
    /// nil until the player ticks something there, or empty once they have unticked it. `week` is for planning: when
    /// each routine and past session is planned for in the day's week, by its ID.
    public init(way: ChooserWay, home: TrainHomePayload?, library: XPForecastRoutineLibraryPayload?, past: XPForecastPastSessionListPayload?,
                ticked: Set<ChooserPick>?, search: String, newIDs: Set<String>, week plannedFor: [String: [Date]] = [:], now: Date,
                calendar: XPForecastCalendar) {
        let isTraining = way == .training
        let folders = isTraining ? home.map { Folder.training($0, in: library) } ?? Folder.planning(library) : Folder.planning(library)
        let routines = folders.flatMap(\.routines), sessions = past?.sessions ?? []

        // A list kept since yesterday has yesterday's plans in it.
        let today = calendar.day(containing: now)
        let everyPlan = isTraining ? (home?.planned ?? []).filter { calendar.day(containing: $0.plannedAt) == today } : []
        // A run by itself is in Exercises, and has no row among the routines.
        let plans = everyPlan.filter { $0.exercise == nil }
        exercises = everyPlan.filter { $0.exercise != nil }
        opensExercise = everyPlan.first?.exercise == nil ? nil : everyPlan.first
        takesExercises = library?.takesExercises == true
        takesLifts = library?.takesLifts == true
        let routineIDs = Set(routines.map(\.id)), sessionIDs = Set(sessions.map(\.id))
        func pick(of plan: TrainPlannedToday) -> ChooserPick {
            if let id = plan.routineID, routineIDs.contains(id) { return .routine(id) }
            if let id = plan.pastSessionID, sessionIDs.contains(id) { return .pastSession(id) }
            return .plan(plan.planID)
        }
        let planned = Dictionary(plans.map { (pick(of: $0), $0) }, uniquingKeysWith: { first, _ in first })
        let loose = plans.filter { pick(of: $0) == .plan($0.planID) }

        // What TRAIN ticks by itself.
        let longest = routines.filter { $0.lastDoneAt != nil }.min { $0.lastDoneAt! < $1.lastDoneAt! }?.id
        var suggested = plans.first.map(pick)
        if suggested == nil, home?.planned == nil, let id = home?.suggested?.routineID, routineIDs.contains(id) {
            // An older server says which, and not why.
            suggested = .routine(id)
        }
        suggested = suggested ?? (longest ?? routines.first?.id).map(ChooserPick.routine)
        let reasonForLongest = suggested == longest.map(ChooserPick.routine) ? suggested : nil

        // What has gone from the list since it was ticked is ticked no more. A
        // plan may have a row by another name by now.
        var figures: [(pick: ChooserPick, figure: Figure)] = []
        // A plan is worth what it is with the changes made for its day.
        func list(_ pick: ChooserPick, _ estimate: XPForecastRoutineEstimatePayload?) {
            figures.append((pick, Figure(estimate: estimate, plan: library == nil ? nil : planned[pick])))
        }
        for plan in loose { list(.plan(plan.planID), nil) }
        for routine in routines { list(.routine(routine.id), routine.estimate) }
        for session in sessions { list(.pastSession(session.id), library == nil ? nil : session.estimate) }
        let worth = Dictionary(figures.map { ($0.pick, $0.figure) }, uniquingKeysWith: { first, _ in first })
        let asked = Set((ticked ?? []).map { asked -> ChooserPick in
            if case .plan(let id) = asked, let plan = plans.first(where: { $0.planID == id }) { return pick(of: plan) }
            return asked
        })
        let kept = figures.map(\.pick).filter(asked.contains)
        // One that has gone leaves TRAIN with its own choice again. One that the player unticked does not.
        let chosen: [ChooserPick] = !isTraining || ticked?.isEmpty == true ? kept : (kept.first ?? suggested).map { [$0] } ?? []
        let marks = Set(chosen)

        func row(_ pick: ChooserPick, title: String, meta: String, skill: String? = nil, isFromHevy: Bool = false,
                 isNew: Bool = false, isNewer: Bool = false, hasPage: Bool) -> Row {
            let figure = worth[pick] ?? Figure()
            var plannedWords = planned[pick] == nil ? nil : WorkoutLogCopy.plannedForToday
            if !isTraining, let id = pick.listedID, let dates = plannedFor[id] { plannedWords = ChooserCopy.planned(for: dates, in: calendar) }
            return Row(id: pick, title: title, meta: meta, xpText: figure.xpText,
                       reason: plannedWords ?? (isTraining && pick == reasonForLongest ? WorkoutLogCopy.longestSince : nil),
                       isPlanned: plannedWords != nil, topSkill: figure.estimate == nil ? skill : figure.estimate?.topSkill, isEstimated: figure.isEstimated,
                       isTicked: marks.contains(pick), isFromHevy: isFromHevy, isNew: isNew, isNewer: isNewer, hasPage: hasPage)
        }
        func isFound(_ title: String) -> Bool { search.isEmpty || title.localizedCaseInsensitiveContains(search) }
        var groups: [Group] = []
        let plansFound = loose.filter { isFound($0.title) }
        if !plansFound.isEmpty {
            let rows = plansFound.map { plan in
                row(.plan(plan.planID), title: plan.title, meta: "", hasPage: !plan.isActivity)
            }
            groups.append(Group(id: Self.plansGroup, title: "", summary: "", isTicked: rows.contains(where: \.isTicked), rows: rows, empty: nil))
        }
        for folder in folders {
            let found = folder.routines.filter { isFound($0.title) }
            guard !found.isEmpty else { continue }
            let count = folder.routines.filter { marks.contains(.routine($0.id)) }.count
            groups.append(Group(
                id: folder.key, title: folder.title, summary: XPForecastFolderFolding.summary(routineCount: folder.routines.count, tickedCount: count),
                isTicked: count > 0, rows: found.map { routine in
                    row(.routine(routine.id), title: routine.title,
                        meta: XPForecastText.exercises(routine.exerciseCount, coverage: routine.estimate?.coverage),
                        skill: routine.firstSkill, isFromHevy: routine.isFromHevy, isNew: newIDs.contains(routine.id), isNewer: routine.isNewer, hasPage: true)
                }, empty: nil))
        }
        if let past {
            let found = sessions.filter { isFound($0.title) }
            if !found.isEmpty || search.isEmpty {
                let count = sessions.filter { marks.contains(.pastSession($0.id)) }.count
                groups.append(Group(
                    id: XPForecastFolderFolding.pastSessionsKey, title: "Past sessions",
                    summary: XPForecastFolderFolding.summary(sessionCount: sessions.count, tickedCount: count), isTicked: count > 0,
                    rows: found.map { session in
                        // A Health activity has nothing more to show than its row.
                        row(.pastSession(session.id), title: session.title, meta: XPForecastText.pastSessionMeta(session, calendar: calendar),
                            skill: session.estimate?.topSkill, hasPage: session.source == .workout)
                    },
                    empty: sessions.isEmpty ? "No past sessions in the last \(past.days) days" : nil))
            }
        }
        self.groups = groups

        let added = chosen.reduce(0) { $0 + (worth[$1]?.xp ?? 0) }
        var difference = added
        if isTraining, let pick = chosen.first {
            // It is done in place of today's first plan. A run or a swim settles
            // only a plan of the same, and is left waiting by a lift.
            let activity = sessions.first { .pastSession($0.id) == pick && $0.source == .activity }
            let replaced = everyPlan.first { activity == nil ? !$0.isActivity : $0.isActivity && $0.activityTitle == activity?.title }
            difference = planned[pick] != nil ? 0 : added - (replaced?.xp ?? 0)
        }
        xp = library.map { _ in XPForecastText.estimate(added) }
        week = library?.weekXP.map { XPForecastText.estimate(max(0, $0 + difference)) }
        weekKinetics = library?.weekKinetics(adding: difference).map { "+\($0)" }
        notEstimated = library == nil ? 0 : chosen.filter { worth[$0]?.isWhole != true }.count
        func levels(of pick: ChooserPick) -> [XPForecastLevelUpPayload] {
            home?.routines.first { ChooserPick.routine($0.routineID) == pick }?.inReach ?? []
        }
        // Two of them may reach the same skill, which is said once, at the higher level.
        var reached: [XPForecastLevelUpPayload] = []
        for level in chosen.flatMap(levels) {
            if let index = reached.firstIndex(where: { $0.skill == level.skill }) {
                if level.to > reached[index].to { reached[index] = level }
            } else {
                reached.append(level)
            }
        }
        inReach = Array(reached.prefix(2))

        self.ticked = marks
        startsPlan = chosen.first.flatMap { planned[$0] }.flatMap { $0.isActivity ? nil : $0.planID }
        // What only Health recorded, by what the list calls it.
        let activity = !isTraining ? nil : chosen.first.flatMap { pick in
            sessions.first { .pastSession($0.id) == pick && $0.source == .activity }?.title ?? planned[pick].flatMap { $0.isActivity ? $0.title : nil }
        }
        startsExercise = activity.flatMap { ChooserText.recorded[$0] }
        opensAt = isTraining ? suggested : nil
        goesBack = !isTraining
        switch way {
        case .training:
            topLine = WorkoutLogCopy.trainNow
            weekHead = ChooserText.thisWeek
            button = WorkoutLogCopy.start
            // Of what only Health recorded, START begins what Ironroad records too.
            canPress = !chosen.isEmpty && (activity == nil || startsExercise != nil)
        case .planning(let day):
            topLine = ChooserCopy.addTo(day, in: calendar)
            weekHead = calendar.weekOffset(of: day, from: now) == 0 ? ChooserText.thisWeek : "THAT WEEK"
            button = ChooserCopy.add(chosen.count, to: day, in: calendar)
            canPress = !chosen.isEmpty
        }
    }

    /// Today's plan of `kind` by itself. Nil where it is not planned.
    public func planned(_ kind: WorkoutRecordingKind) -> TrainPlannedToday? { exercises.first { $0.exercise?.kind == kind } }

    /// Planning adds to what is ticked, or takes it out. Training puts it in place, and the one that is ticked it takes out.
    public static func tick(_ pick: ChooserPick, in ticked: Set<ChooserPick>, way: ChooserWay) -> Set<ChooserPick> {
        way == .training && !ticked.contains(pick) ? [pick] : ticked.symmetricDifference([pick])
    }
}

/// Where the list stands as it opens. The row TRAIN ticks is in sight, and whatever is first in sight is whole.
public enum ChooserOpening {
    /// The heading or the row to have at the head of the list, or nil for its own top, which it leaves only when `pick` would not be
    /// whole from there. `window` is what is in sight at a time, and `places` are from the list's top.
    public static func head<Spot: Hashable>(for pick: Spot, among places: [Spot: ClosedRange<CGFloat>], window: CGFloat) -> Spot? {
        guard let row = places[pick], row.upperBound > window else { return nil }
        let enough = places.filter { $0.value.lowerBound >= row.upperBound - window && $0.value.lowerBound <= row.lowerBound }
        return enough.min { $0.value.lowerBound < $1.value.lowerBound }?.key ?? pick
    }

    /// How much longer than `length` the list has to be for `head` to come to the top.
    public static func short<Spot: Hashable>(of head: Spot?, among places: [Spot: ClosedRange<CGFloat>], window: CGFloat, length: CGFloat) -> CGFloat {
        guard let top = head.flatMap({ places[$0]?.lowerBound }) else { return 0 }
        return max(0, top + window - length)
    }
}

/// The words round the list, which are the same for both ways in.
public enum ChooserCopy {
    public static let selected = "SELECTED", inReach = "In reach"
    /// Under a START that does nothing.
    public static let cannotRecord = "Ironroad can't record this one yet"

    /// As drawn: with "Search" before them the longer words are cut off on an iPhone.
    public static func search(withPast: Bool) -> String { withPast ? "Routines and past sessions" : "Routines" }
    public static func nothingFound(_ search: String, withPast: Bool) -> String {
        "No routine\(withPast ? " or past session" : "") has \u{201C}\(search)\u{201D} in its name"
    }
    public static func notEstimated(_ count: Int) -> String { "+ \(count) not estimated" }

    /// On the page of one exercise, where its XP would stand.
    public static let needsTarget = "Set a distance or a time to see its XP", noEstimate = "XP not estimated"
    /// The page of one that is planned already.
    public static let save = "Save", remove = "Remove"
    /// Under the name of the kind that is planned for today.
    public static let plannedToday = "Planned today"

    /// "ADD TO WEDNESDAY 7".
    public static func addTo(_ day: Date, in calendar: XPForecastCalendar) -> String {
        "ADD TO \(calendar.dayTitle(calendar.day(containing: day)).uppercased())"
    }

    /// "Add to Wednesday", or "Add 2 to Wednesday".
    public static func add(_ count: Int = 1, to day: Date, in calendar: XPForecastCalendar) -> String {
        "Add \(count > 1 ? "\(count) " : "")to \(weekday(day, in: calendar))"
    }

    /// "Planned for Monday, Wednesday".
    static func planned(for dates: [Date], in calendar: XPForecastCalendar) -> String {
        var days: [String] = []
        for day in dates.sorted().map({ weekday($0, in: calendar) }) where !days.contains(day) { days.append(day) }
        return "Planned for " + days.joined(separator: ", ")
    }

    private static func weekday(_ day: Date, in calendar: XPForecastCalendar) -> String {
        let title = calendar.dayTitle(calendar.day(containing: day))
        return title.split(separator: " ").first.map(String.init) ?? title
    }
}

/// What a row is worth.
private struct Figure {
    var estimate: XPForecastRoutineEstimatePayload?
    /// Set for one that is planned today, once there has been a reading.
    var plan: TrainPlannedToday?

    var xp: Double { plan.map { $0.xp ?? 0 } ?? estimate?.xp ?? 0 }
    var xpText: String? {
        if let plan { return plan.xp.map(XPForecastText.estimate) ?? "?" }
        return estimate.map { $0.coverage.estimatedExerciseCount == 0 ? "?" : XPForecastText.estimate($0.xp) }
    }
    /// Everything in it is in its XP, or it has none to doubt.
    var isEstimated: Bool { (plan == nil || plan?.xp != nil) && estimate?.coverage.isComplete ?? true }
    /// The same, and there is a figure.
    var isWhole: Bool { isEstimated && (plan != nil || estimate != nil) }
}

/// A routine as either place has it.
private struct Routine {
    let id, title: String
    let exerciseCount: Int
    let estimate: XPForecastRoutineEstimatePayload?
    let isFromHevy, isNewer: Bool
    var firstSkill: String?
    var lastDoneAt: Date?

    init(_ summary: XPForecastRoutineSummaryPayload) {
        id = summary.id
        title = summary.title
        exerciseCount = summary.exerciseCount
        estimate = summary.estimate
        isFromHevy = summary.isFromHevy == true
        isNewer = summary.isNewerInHevy == true
    }

    init(_ card: TrainRoutineCard, estimate: XPForecastRoutineEstimatePayload?) {
        id = card.routineID
        title = card.title
        exerciseCount = card.exerciseCount
        self.estimate = estimate
        // An older server says so only of one the player has not changed.
        isFromHevy = card.isFromHevy ?? (card.source == "hevy")
        isNewer = card.isNewerInHevy == true
        firstSkill = card.skills.first
        lastDoneAt = card.lastDoneAt
    }
}

private struct Folder {
    let key, title: String
    var routines: [Routine]

    static func planning(_ library: XPForecastRoutineLibraryPayload?) -> [Folder] {
        (library?.folders ?? []).map { folder in
            Folder(key: XPForecastFolderFolding.key(forFolderID: folder.folderID), title: folder.title, routines: folder.routines.map(Routine.init))
        }
    }

    /// TRAIN's own routines, which are on the device, in the library's order once
    /// that has been read. One the library does not have yet, made or changed
    /// here with no signal, stands first in its folder.
    static func training(_ home: TrainHomePayload, in library: XPForecastRoutineLibraryPayload?) -> [Folder] {
        let listed = (library?.folders ?? []).flatMap(\.routines)
        let places = Dictionary(listed.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let cards = home.routines.enumerated().sorted {
            (places[$0.element.routineID] ?? -1, $0.offset) < (places[$1.element.routineID] ?? -1, $1.offset)
        }.map(\.element)
        let shelves = (home.folders ?? []).map { (key: XPForecastFolderFolding.key(forFolderID: $0.folderID), title: $0.title) }
        var folders: [Folder] = []
        for card in cards {
            // Where the library has it, so that both ways in agree.
            let place = library?.folders.first { $0.routines.contains { $0.id == card.routineID } }
            let key = XPForecastFolderFolding.key(forFolderID: place.map(\.folderID) ?? card.folderID)
            let routine = Routine(card, estimate: places[card.routineID].map { listed[$0].estimate } ?? nil)
            if let index = folders.firstIndex(where: { $0.key == key }) {
                folders[index].routines.append(routine)
            } else {
                let title = key == XPForecastFolderFolding.noFolderKey ? nil : place?.title ?? shelves.first { $0.key == key }?.title ?? card.folderTitle
                folders.append(Folder(key: key, title: title ?? WorkoutLogCopy.noFolder, routines: [routine]))
            }
        }
        var order = (library?.folders ?? []).map { XPForecastFolderFolding.key(forFolderID: $0.folderID) }
        order += shelves.map(\.key).filter { !order.contains($0) }
        func rank(_ folder: Folder) -> Int {
            // Those in no folder are last.
            folder.key == XPForecastFolderFolding.noFolderKey ? .max : order.firstIndex(of: folder.key) ?? order.count
        }
        return folders.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}

private enum ChooserText {
    static let thisWeek = "THIS WEEK"

    /// What the list calls the activities that Ironroad can record itself.
    static let recorded: [String: WorkoutRecordingKind] = Dictionary(uniqueKeysWithValues: WorkoutRecordingKind.exercises.map { kinds in
        // Its row does not say where it was done: most swim in a pool and row on a machine.
        (ActivityDisplayCopy.title(for: kinds[0].activity), kinds[0].activity.isToldInMetres ? kinds[1] : kinds[0])
    })
}

private extension TrainPlannedToday {
    /// It is a run or a swim, and has no sets: planned by itself, or as one
    /// that only Health recorded.
    var isActivity: Bool { exercise != nil || pastSessionID?.hasPrefix("activity:") == true }
    /// As the past sessions name it.
    var activityTitle: String { exercise.map { ActivityDisplayCopy.title(for: $0.kind.activity) } ?? title }
}
