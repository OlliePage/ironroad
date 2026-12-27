import CoreTransferable
import IronroadCore
import Observation
import SwiftUI

/// Whether the week is being planned, which is a page over Home on iPad, and
/// everything that is open, typed or under way on it. The iPhone's page draws
/// from the same place, so a window can go from one to the other mid-thought.
@MainActor @Observable
final class PlanPlace {
    /// What has opened over the chosen day.
    enum DayPage: Hashable {
        case session(planID: String)
        /// An exercise's sets, over its session. An iPhone's plain link to them
        /// is not kept here.
        case sets(planID: String, exerciseID: String)
        case compare

        /// The pages it stands on, and then itself.
        var path: [DayPage] {
            if case .sets(let planID, _) = self { return [.session(planID: planID), self] }
            return [self]
        }
    }

    /// A routine, or a past session, open in full from the list.
    enum RoutinePage: Hashable {
        case routine(String)
        case pastSession(String)
    }

    /// The day the iPhone's list of routines is up for.
    struct PickerDay: Identifiable, Equatable {
        let start: Date
        var id: Date { start }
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
    var search = ""
    var pickerDay: PickerDay?
    /// That list is on screen. `pickerDay` waits for it while another tab is in front.
    @ObservationIgnored var isListUp = false
    /// The player closed that list, so what was typed in it is done with.
    @ObservationIgnored private var isPickerDone = false
    /// What the iPhone's list could not add, told once it has gone.
    var notAdded: String?
    var showsReveal = false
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
        folded = XPForecastFolderFolding(defaults: .standard, storageKey: nil)
        openAtFirst = nil
    }

    /// Everything but what is being saved starts afresh.
    func begin() {
        dayPage = nil
        routinePage = nil
        search = ""
        pickerDay = nil
        isPickerDone = false
        notAdded = nil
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
        if isPickerDone {
            search = ""
            routinePage = nil
            isPickerDone = false
        }
        folded = XPForecastFolderFolding(defaults: .standard,
                                         storageKey: scope.map { "ironroad.xpForecast.padFoldedFolders.\($0)" })
        defer { hasArrived = true }
        return !hasArrived
    }

    /// The iPhone's page is drawn. True when it was only just opened; false
    /// when it takes over from the iPad's. Then a half-made choice comes with
    /// it, in the list of routines the iPhone keeps on a page of its own.
    func arriveOnPhone(on day: Date?, hasPicked: Bool) -> Bool {
        guard isOnPad else {
            begin()
            hasArrived = true
            return true
        }
        isOnPad = false
        if let day, hasPicked || routinePage != nil || !search.isEmpty { pickerDay = PickerDay(start: day) }
        return false
    }

    /// The iPhone's list of routines, opened for one day.
    func pick(for day: Date) {
        search = ""
        routinePage = nil
        isPickerDone = false
        pickerDay = PickerDay(start: day)
    }

    /// With what to say if something was not added: once the list has gone, as
    /// an alert does not show behind it, or at once when it is not up. An iPad's
    /// window may have put its own page there, or another tab be in front.
    func closePicker(notAdded: String?, in store: XPForecastPhoneStore) {
        guard pickerDay != nil, isListUp else {
            if let notAdded { store.actionMessage = notAdded }
            return
        }
        self.notAdded = notAdded
        isPickerDone = true
        pickerDay = nil
    }

    /// "Add to Wednesday" on a routine open in full: it is ticked in the list.
    func take(_ page: RoutinePage, in store: XPForecastPhoneStore) {
        if !store.isPicked(page) { store.togglePick(page) }
        routinePage = nil
    }

    /// The first Save plays the week out as it was saved, over everything. It
    /// waits for what is on its way there, and for the word that it was refused.
    func canSave(in store: XPForecastPhoneStore) -> Bool {
        store.hasSeenReveal || (!store.isSaving && landings.isEmpty)
    }

    func showReveal() {
        revealStep = 0
        showsReveal = true
    }

    /// A session the week no longer holds would leave its page blank.
    func forgetMissingSession(in week: XPForecastPayload?) {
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
            // The window may have been made narrow since, with the list over the page.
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
