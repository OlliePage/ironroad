import CoreTransferable
import IronroadCore
import Observation
import SwiftUI

/// Whether the week is being planned, which is a page over Home on iPad, and
/// everything that is open, typed or under way on it. The iPhone's page draws
/// from the same place, so a window can go from one to the other mid-thought.
@MainActor @Observable
final class PlanPlace {
    typealias DayPage = PlanDayPage

    /// A routine, or a past session, open in full from the list on a server that
    /// has no page to change it on. Otherwise that page opens (`TrainPlace.open`).
    enum RoutinePage: Hashable {
        case routine(String)
        case pastSession(String)

        /// Its row in the list.
        var pick: ChooserPick {
            switch self {
            case .routine(let id): .routine(id)
            case .pastSession(let id): .pastSession(id)
            }
        }
    }

    /// An exercise by itself, open in full: to add to a day, or as it is planned there.
    struct OpenExercise: Equatable {
        var aim: RunAim
        var day: Date
        /// The plan it stands in. Nil for one to add.
        var plan: (id: String, exercise: PlannedExercisePayload)?

        var exercise: PlannedExercisePayload { PlannedExercisePayload(kind: aim.kind, target: aim.target) }

        static func == (one: Self, other: Self) -> Bool { one.aim == other.aim && one.day == other.day && one.plan?.id == other.plan?.id }
    }

    /// Something let go of over a day, until the week it changed is read again.
    struct Landing: Identifiable, Equatable {
        let id = UUID()
        let day: Date
        let drag: PlanDrag
        /// The plans the week had then.
        let before: Set<String>

        /// What the day still has to be shown it is being given.
        func waiting(for tile: XPForecastWeekModel.Tile) -> PlanDrag? {
            day == tile.day.start ? drag.waiting(for: tile, before: before) : nil
        }
    }

    /// Set while the plan is open: the day it opens on.
    private(set) var openedOn: Date?
    var isOpen: Bool { openedOn != nil }

    var dayPage: DayPage? {
        didSet { if dayPage != oldValue { openSet = nil } }
    }
    /// The set open for changing, among those of `dayPage`.
    var openSet: HomeOpenSet?
    var routinePage: RoutinePage?
    var exercise: OpenExercise?
    /// The list of every exercise, to plan one of them by itself.
    var isEveryExerciseOpen = false
    /// Which of its two lists is open. It stays so until the app is closed.
    var list = ChooserList.routines
    /// What each exercise was last set to here. TRAIN keeps its own, which is what was done.
    private var aim: RunAim?
    var search = ""
    /// The day the iPhone's list of routines stands in the week's place for.
    private(set) var pickerDay: Date?
    var showsReveal = false
    /// The week was left before the first forecast had played.
    private var owesForecast = false
    /// How far the first forecast has played.
    var revealStep = 0

    /// The week has been turned to the day the plan opened on. A page drawn
    /// again must not turn it back.
    private(set) var hasArrived = false
    /// The iPad's page was the last to draw this plan.
    private(set) var isOnPad = false

    // While something is dragged, and once it is let go.
    private(set) var dragging: PlanDrag?
    private(set) var target: Date?
    private(set) var landings: [Landing] = []

    /// Folders open before the player has touched any; worked out once, so
    /// that turning the iPad opens and folds nothing.
    private var openAtFirst: Set<String>?
    /// Folders the player has folded on iPad, where not every one starts so.
    private var folded = XPForecastFolderFolding(defaults: .standard, storageKey: nil)

    func open(on day: Date) {
        begin()
        openedOn = day
    }

    func close() {
        openedOn = nil
        begin()
    }

    func clear() {
        close()
        owesForecast = false
        (list, aim) = (.routines, nil)
        folded = XPForecastFolderFolding(defaults: .standard, storageKey: nil)
        openAtFirst = nil
    }

    /// Everything but what is being saved starts afresh.
    func begin() {
        dayPage = nil
        routinePage = nil
        exercise = nil
        isEveryExerciseOpen = false
        search = ""
        pickerDay = nil
        showsReveal = false
        revealStep = 0
        hasArrived = false
        isOnPad = false
        dragging = nil
        target = nil
    }

    // MARK: Going from one layout to the other

    /// The iPad's page is drawn. True the first time, when the week has still
    /// to be turned to the day the plan opened on.
    func arriveOnPad(scope: String?) -> Bool {
        isOnPad = true
        // The routines are in view here, so nothing covers the page for them.
        pickerDay = nil
        folded = XPForecastFolderFolding(defaults: .standard,
                                         storageKey: scope.map { "ironroad.xpForecast.padFoldedFolders.\($0)" })
        defer { hasArrived = true }
        return !hasArrived
    }

    /// The iPhone's page is drawn. True when it was only just opened; false
    /// when it takes over from the iPad's. Then a half-made choice comes with
    /// it, in the list of routines the iPhone keeps on a page of its own.
    func arriveOnPhone(on day: Date?, hasPicked: Bool) -> Bool {
        defer { hasArrived = true }
        guard isOnPad else { return !hasArrived }
        isOnPad = false
        if let day, hasPicked || routinePage != nil || isEveryExerciseOpen || !search.isEmpty { pickerDay = day }
        return false
    }

    /// The iPhone's list of routines, opened for one day with nothing ticked.
    func pick(for day: Date, in store: XPForecastPhoneStore?) {
        store?.ticked = []
        search = ""
        routinePage = nil
        pickerDay = day
    }

    /// Back to the week, with what to say if something was not added. What was
    /// ticked and not added is not ticked again beside the week either.
    func closePicker(notAdded: String?, in store: XPForecastPhoneStore) {
        if pickerDay != nil {
            if notAdded == nil { store.ticked = [] }
            search = ""
            routinePage = nil
            pickerDay = nil
        }
        if let notAdded { store.actionMessage = notAdded }
    }

    /// A row of the list in full. It is the page that TRAIN opens, where the
    /// workout can be changed; an older server has only the words of it.
    func open(_ row: ChooserModel.Row, for day: Date, live: LiveWorkoutStore?, train: TrainPlace) {
        if let live, live.home?.parts[.lift] == true { return train.open(row, live, for: day) }
        switch row.id {
        case .routine(let id): routinePage = .routine(id)
        case .pastSession(let id): routinePage = .pastSession(id)
        case .plan: break
        }
    }

    // MARK: An exercise by itself

    /// It opens as it was last set, here or in TRAIN.
    func openExercise(_ kind: WorkoutRecordingKind, for day: Date) {
        var aim = aim ?? .kept(in: .standard)
        aim.kind = kind
        exercise = OpenExercise(aim: aim, day: day)
    }

    /// One that is in the week, to set to something else or to take out.
    func openExercise(_ planned: PlannedExercisePayload, planID: String, on day: Date) {
        var aim = aim ?? .kept(in: .standard)
        aim.kind = planned.kind
        aim.target = planned.target
        exercise = OpenExercise(aim: aim, day: day, plan: (planID, planned))
    }

    /// Its button: into the week as it is set now, and back to the week.
    func saveExercise(in store: XPForecastPhoneStore) async {
        guard let open = exercise, !store.isSaving else { return }
        aim = open.aim
        if let plan = open.plan {
            exercise = nil
            if plan.exercise != open.exercise { await store.replan(open.exercise, planID: plan.id) }
        } else {
            let refusal = await store.add(open.exercise, to: open.day)
            // The player may have gone back to the list while it was on its way.
            if exercise == open { exercise = nil }
            closePicker(notAdded: refusal, in: store)
        }
    }

    /// One of the list of every exercise. A run is planned as one, whichever list it
    /// was found in, and a lift goes into the week at once with last time's sets.
    func choose(_ listing: TrainExerciseListing, for day: Date, in store: XPForecastPhoneStore) async {
        if let kind = WorkoutRecordingKind(templateID: listing.id) {
            isEveryExerciseOpen = false
            return openExercise(kind, for: day)
        }
        guard !store.isSaving else { return }
        let refusal = await store.add(lift: listing.id, to: day)
        // The player may have gone back while it was on its way.
        guard isEveryExerciseOpen || refusal != nil else { return }
        isEveryExerciseOpen = false
        closePicker(notAdded: refusal, in: store)
    }

    func removeExercise(in store: XPForecastPhoneStore) async {
        guard let plan = exercise?.plan else { return }
        exercise = nil
        await store.remove(planID: plan.id)
    }

    /// "Add to Wednesday" on the page of one row of the list: that one, ticked or
    /// not, goes into the week, and the week is what it goes back to.
    func add(_ pick: ChooserPick, to day: Date, in store: XPForecastPhoneStore) async {
        guard !store.isSaving else { return }
        dayPage = nil
        let page = routinePage, drag: PlanDrag
        switch pick {
        case .pastSession(let id): drag = .adding(routineIDs: [], pastSessionIDs: [id])
        case .routine(let id), .plan(let id): drag = .adding(routineIDs: [id], pastSessionIDs: [])
        }
        let isAdded = await save(drag, to: day, in: store)
        // The player may have gone back to the list while it was on its way.
        if routinePage == page { routinePage = nil }
        if isAdded { closePicker(notAdded: nil, in: store) }
    }

    /// The first forecast plays the week out as it was saved, over everything. It
    /// waits for what is on its way there, and for the word that it was refused.
    func canPlayForecast(in store: XPForecastPhoneStore) -> Bool {
        store.hasSeenReveal || (!store.isSaving && landings.isEmpty)
    }

    /// The week has come in front, or was left with something in it, or on its way there.
    func weekIsInFront(_ isInFront: Bool, in store: XPForecastPhoneStore) {
        owesForecast = !isInFront && !store.hasSeenReveal && (store.isSaving || !store.plans.isEmpty || store.week?.sessions.isEmpty == false)
    }

    func isForecastDue(in store: XPForecastPhoneStore) -> Bool {
        owesForecast && store.showsFirstForecast && store.week != nil && canPlayForecast(in: store)
    }

    /// For a week that was left. What was open on it is there to come back to.
    func playForecast() {
        owesForecast = false
        revealStep = 0
        showsReveal = true
    }

    /// Over the week itself.
    func showReveal() {
        dayPage = nil
        revealStep = 0
        showsReveal = true
    }

    /// A session the week no longer holds would leave its page blank.
    func forgetMissingSession(in week: XPForecastPayload?) {
        if let plan = exercise?.plan, week?.sessions.contains(where: { $0.planID == plan.id }) != true { exercise = nil }
        switch dayPage {
        case .session(let planID), .sets(let planID, _):
            if week?.sessions.contains(where: { $0.planID == planID }) != true { dayPage = nil }
        case .compare: if week == nil { dayPage = nil }
        case nil: break
        }
    }

    // MARK: Folders

    func settleFolders(_ folders: [(key: String, rows: Int)], headings: Int, height: CGFloat) {
        guard openAtFirst == nil, height > 0, !folders.isEmpty else { return }
        openAtFirst = PlanFolders.openAtFirst(folders, headings: headings, height: height)
    }

    /// A search shows what it found, whether its folder is open or not.
    func isOpen(folder key: String, in store: XPForecastPhoneStore) -> Bool {
        !search.isEmpty || stands(open: key, in: store)
    }

    private func stands(open key: String, in store: XPForecastPhoneStore) -> Bool {
        store.folderFolding.isExpanded(key) || (openAtFirst?.contains(key) == true && !folded.isExpanded(key))
    }

    func toggle(folder key: String, in store: XPForecastPhoneStore) {
        let folds = stands(open: key, in: store)
        if folded.isExpanded(key) != folds { folded.toggle(key) }
        // The narrow layout remembers the folders the player opens, so it hears of it too.
        if store.folderFolding.isExpanded(key) == folds { store.toggleFolder(key) }
    }

    // MARK: Dragging

    /// What is picked up is remembered, so that a day can show what it is about to be given.
    func lift(_ drag: PlanDrag) { dragging = drag }

    func aim(at day: Date, _ isOver: Bool) {
        if isOver { target = day } else if target == day { target = nil }
    }

    func isTarget(_ tile: XPForecastWeekModel.Tile) -> Bool {
        target == tile.day.start && dragging?.canLand(on: tile) != false
    }

    /// Lets go over a day: saves it there, and turns to that day. False where
    /// the day cannot take it, which sends it back where it came from.
    func land(_ drag: PlanDrag, on tile: XPForecastWeekModel.Tile, in store: XPForecastPhoneStore) -> Bool {
        dragging = nil
        target = nil
        guard drag.canLand(on: tile) else { return false }
        store.selectedDay = tile.day.start
        dayPage = nil
        Task { await save(drag, to: tile.day.start, in: store) }
        return true
    }

    /// True once it is in the plan. Otherwise the player has been told why not.
    @discardableResult
    func save(_ drag: PlanDrag, to day: Date, in store: XPForecastPhoneStore) async -> Bool {
        let landing = Landing(day: day, drag: drag, before: Set(store.week?.sessions.map(\.planID) ?? []))
        landings.append(landing)
        defer { landings.removeAll { $0.id == landing.id } }
        switch drag {
        case .adding(let routines, let past):
            let refusal = await store.add(routineIDs: routines, pastSessionIDs: past, to: day)
            // The window may have been made narrow since, with the list in the week's place.
            if let refusal { closePicker(notAdded: refusal, in: store) }
            return refusal == nil
        case .moving(let planID, _):
            await store.move(planID: planID, to: day)
            return true
        }
    }

    #if DEBUG
    /// Routines to tick once the page is up: `plan/tick=r-hills`.
    private(set) var ticksOnArrival: [String] = []

    /// The words after `plan` in `--ironroad-open=`, for a picture or a screen
    /// test that starts with something already open: a day (`2026-10-08`), a
    /// session's breakdown (`session=plan-03`), `compare`, a routine
    /// (`routine=r-push-a`), ticks (`tick=r-hills`), a search (`search=run`),
    /// a routine held over a day (`over=r-full-a:2026-10-11`) or `reveal`.
    func open(_ words: [String]) {
        let days = Date.ISO8601FormatStyle(timeZone: TimeZone(identifier: "Europe/London")!).year().month().day()
        open(on: words.compactMap { try? days.parse($0) }.first ?? XPForecastDemo.makeStore()?.today ?? .now)
        for word in words {
            let parts = word.split(separator: "=", maxSplits: 1).map(String.init)
            switch (parts[0], parts.count > 1 ? parts[1] : "") {
            case ("session", let id): dayPage = .session(planID: id)
            case ("compare", _): dayPage = .compare
            case ("routine", let id): routinePage = .routine(id)
            case ("tick", let id): ticksOnArrival.append(id)
            case ("search", let text): search = text
            case ("reveal", _): showsReveal = true
            case ("over", let held):
                let pair = held.split(separator: ":").map(String.init)
                dragging = pair.first.map { .adding(routineIDs: [$0], pastSessionIDs: []) }
                target = pair.last.flatMap { try? days.parse($0) }
            default: break
            }
        }
    }
    #endif
}

extension PlanDrag: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json).visibility(.ownProcess)
    }
}
