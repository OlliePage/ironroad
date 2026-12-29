import Foundation
import IronroadCore
import Observation
import SwiftUI

/// Which tab of the Log is open, and what is chosen in each.
///
/// The iPhone's pages and the iPad's panes both draw this, so a window made
/// narrower opens the page that stood in the pane, and the other way round.
@MainActor @Observable
final class LogPlace {
    var tab: PhoneLogTab
    private(set) var selection = LogSelection()
    /// The lift as it was when opened. Its row can leave the list while a
    /// search is typed, and its record stays.
    private(set) var lift: LiftRecordPayload?
    private(set) var isLiftOpened = false
    var liftQuery = ""
    var collectionDetail: PhoneCollectionDetail?
    var drop: PhoneSealedRewardDetail?
    /// Drops opened while another was on show, to be shown in turn.
    var unseenDrops: [PhoneSealedRewardDetail] = []
    /// A drop opened beside its workout, which the iPhone's stack must not
    /// push on top of it.
    private var dropCoversWorkout = false

    @ObservationIgnored private var lifts: PhoneLogLiftsViewModel?
    @ObservationIgnored private var deletion: WorkoutDeletionStore?
    @ObservationIgnored private var details: [String: PhoneWorkoutDetailViewModel] = [:]
    @ObservationIgnored private var histories: [String: PadLiftHistory] = [:]
    /// The one on show beside the lifts.
    @ObservationIgnored private weak var shownHistory: PadLiftHistory?
    @ObservationIgnored private var summaries: [String: WorkoutSummaryPayload] = [:]
    @ObservationIgnored private var connection: Int?
    /// How far down each open page is, for a pane that moves to another column.
    @ObservationIgnored var scroll: [LogRoute: CGFloat] = [:]

    init(tab: PhoneLogTab = .workouts) { self.tab = tab }

    func clear() {
        selection = LogSelection()
        closeLift()
        lift = nil
        liftQuery = ""
        collectionDetail = nil
        drop = nil
        unseenDrops = []
        dropCoversWorkout = false
        scroll = [:]
        summaries = [:]
    }

    // MARK: - Choosing

    func settle(on workouts: [WorkoutSummaryPayload]) {
        var next = selection
        next.settle(on: workouts.map(\.id))
        if next != selection { selection = next }
    }

    /// Opens what a row, tile or card on iPad names. `bestSet` is the set a new
    /// best's card was made by.
    func open(_ route: LogRoute, bestSet: Int? = nil) {
        switch route {
        case .workout(let id):
            if id != selection.workoutID { scroll = [:] }
            if drop != nil { drop = nil }
            selection.open(id)
        case .skill(_, let skill):
            if selection.part == .skill(skill), selection.sourceExercise == nil {
                selection.closePart()
            } else {
                selection.show(.skill(skill))
            }
        case .exercise(_, let index, let under):
            if under != nil {
                selection.showSource(index)
            } else {
                selection.show(bestSet == nil ? .exercise(index) : .best(index), set: bestSet)
            }
        case .set(_, let exercise, let index, _): selection.toggle(set: index, of: exercise)
        case .lift: break
        }
    }

    /// From Home. A chest opened while the Log was out of sight has not been
    /// looked into yet, so it comes first, with the workout behind it.
    func arrive(at workoutID: String) {
        let unseen = drop.flatMap { $0.chest.isUnseen ? $0 : nil }
        tab = .workouts
        open(.workout(workoutID))
        if let unseen { drop = unseen }
    }

    /// Whether a row's contents are what stands beside it. `first` is the
    /// exercise shown before the player has opened anything.
    func isShowing(_ route: LogRoute, asBest: Bool, first: Int?) -> Bool {
        switch route {
        case .workout(let id): selection.workoutID == id
        case .skill(_, let skill): selection.part == .skill(skill) && selection.sourceExercise == nil
        case .exercise(_, let index, _):
            if case .best(let best) = selection.part { asBest && best == index } else {
                !asBest && selection.exercise(first: first) == index
            }
        case .set(_, _, let index, _): selection.openSet == index
        case .lift(let key): lift?.key == key
        }
    }

    func closeWorkout() { selection.closeWorkout() }
    func closePart() { selection.closePart() }
    func closeSource() { selection.showSource(nil) }

    var partRoutes: [LogRoute] {
        get { selection.partRoutes }
        set { selection.partRoutes = newValue }
    }

    func openLift(_ record: LiftRecordPayload) {
        lift = record
        isLiftOpened = true
    }

    func closeLift() { isLiftOpened = false }

    /// Shows a drop in the pane of the workout it came from.
    func open(_ drop: PhoneSealedRewardDetail?, over workoutID: String) {
        guard let drop else { return }
        if selection.workoutID != workoutID { scroll = [:] }
        selection.open(workoutID)
        dropCoversWorkout = true
        self.drop = drop
    }

    // MARK: - The iPhone's stack

    var path: [LogRoute] {
        get {
            switch tab {
            case .workouts: dropCoversWorkout && drop != nil ? [] : selection.path
            case .lifts: isLiftOpened ? lift.map { [.lift($0.key)] } ?? [] : []
            case .collections: []
            }
        }
        set {
            switch tab {
            case .workouts:
                guard newValue != path else { return }
                if !selection.isOpened, case .workout(let id)? = newValue.first { details[id] = nil }
                selection.path = newValue
            case .lifts: if newValue.isEmpty { closeLift() }
            case .collections: break
            }
        }
    }

    /// The iPhone shows a drop over the list, so that is what closing it
    /// uncovers.
    var stackedDrop: PhoneSealedRewardDetail? {
        get { drop }
        set {
            if newValue == nil, dropCoversWorkout { selection.closeWorkout() }
            dropCoversWorkout = false
            drop = newValue
        }
    }

    /// The iPhone's tabs sit on a list with nothing over it.
    func choosePhoneTab() {
        closeWorkout()
        closeLift()
        liftQuery = ""
    }

    // MARK: - What the pages read

    /// Kept here because a page laid out afresh must not ask again for what it
    /// already had, nor lose an answer on its way. Another connection starts
    /// all of it again.
    private func renew(_ version: Int) {
        guard connection != version else { return }
        connection = version
        lifts = nil
        details = [:]
        histories = [:]
    }

    func lifts(settings: ConnectionSettings) -> PhoneLogLiftsViewModel {
        renew(settings.configurationVersion)
        if let lifts { return lifts }
        #if DEBUG
        let model = samples?.lifts() ?? PhoneLogLiftsViewModel(settings: settings)
        #else
        let model = PhoneLogLiftsViewModel(settings: settings)
        #endif
        lifts = model
        return model
    }

    /// The question that Delete asks.
    func deletion(settings: ConnectionSettings) -> WorkoutDeletionStore {
        if let deletion { return deletion }
        #if DEBUG
        let store = samples?.deletion() ?? WorkoutDeletionStore(settings: settings)
        #else
        let store = WorkoutDeletionStore(settings: settings)
        #endif
        deletion = store
        return store
    }

    /// A workout may have changed the lifts already read. The rest are read when
    /// they are first looked at.
    func refreshLifts() async {
        if let lifts, lifts.hasLoadedOnce { await lifts.refresh() }
    }

    func detail(
        of id: String, settings: ConnectionSettings,
        request: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)?,
        answerRequest: (@Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload)?,
        onAnswered: @escaping @MainActor () async -> Void
    ) -> PhoneWorkoutDetailViewModel {
        renew(settings.configurationVersion)
        if let kept = details[id] { return kept }
        let model = PhoneWorkoutDetailViewModel(
            workoutID: id, settings: settings, request: request ?? PhoneActivityAPI.detail,
            answerRequest: answerRequest ?? PhoneActivityAPI.answerQuestion, onAnswered: onAnswered
        )
        details[id] = model
        return model
    }

    func history(of record: LiftRecordPayload, settings: ConnectionSettings) -> PadLiftHistory {
        renew(settings.configurationVersion)
        let id = "\(record.skill.rawValue).\(record.key)"
        if let kept = histories[id] { shownHistory = kept; return kept }
        let live: PadLiftHistory.Read = {
            try await PhoneLiftRecordScreen.readHistory(of: record, skill: record.skill, settings: settings)
        }
        #if DEBUG
        let model = PadLiftHistory(read: samples?.history(of: record) ?? live)
        #else
        let model = PadLiftHistory(read: live)
        #endif
        histories[id] = model
        shownHistory = model
        return model
    }

    /// Reads again what stands open on the tab in front, for a list that is.
    func refreshOpen() async {
        switch tab {
        case .workouts: if let id = selection.workoutID { await details[id]?.refresh() }
        case .lifts: await shownHistory?.refresh()
        case .collections: break
        }
    }

    /// A workout stays open after its row has gone, as last seen.
    func summary(of id: String, in workouts: [WorkoutSummaryPayload]) -> WorkoutSummaryPayload? {
        guard let current = workouts.first(where: { $0.id == id }) else { return summaries[id] }
        summaries[id] = current
        return current
    }

    #if DEBUG
    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open.
    func open(_ words: [String]) {
        var words = words
        if words.first == "plain" { words.removeFirst() } else { samples = PadLogSamples(state: words.first ?? "") }
        openingWords = words
        switch words.first {
        case "lifts": tab = .lifts
        case "collections": tab = .collections
        default: break
        }
    }

    /// Fixed workouts, lifts and finds in place of the player's own.
    @ObservationIgnored private(set) var samples: PadLogSamples?
    @ObservationIgnored private var openingWords: [String] = []

    /// Opens what was named, once there is a list to find it in.
    func openWords(workouts: [WorkoutSummaryPayload]) {
        guard openingWords.first == "workout", openingWords.count > 1, let row = Int(openingWords[1]),
              workouts.indices.contains(row) else { return }
        let words = Array(openingWords.dropFirst(2))
        openingWords = []
        let id = workouts[row].id
        open(.workout(id))
        func number(after word: String) -> Int? {
            words.firstIndex(of: word).flatMap { words.indices.contains($0 + 1) ? Int(words[$0 + 1]) : nil }
        }
        let skill = words.first == "skill" && words.count > 1 ? Skill(rawValue: words[1]) : nil
        if let skill { open(.skill(workout: id, skill)) }
        if let index = number(after: "exercise") { open(.exercise(workout: id, index, under: skill)) }
        if let index = number(after: "best") { open(.exercise(workout: id, index, under: nil), bestSet: number(after: "set") ?? 0) }
        else if let index = number(after: "set") { selection.toggle(set: index, of: number(after: "exercise") ?? 0) }
    }

    func openWords(lifts: [LiftRecordPayload]) {
        guard openingWords.first == "lifts", !lifts.isEmpty else { return }
        if openingWords.count > 1, let row = Int(openingWords[1]), lifts.indices.contains(row) { openLift(lifts[row]) }
        openingWords = []
    }

    func openWords(items: ItemLogPayload?, pets: PetCollection?) {
        guard openingWords.first == "collections", openingWords.count > 2 else { return }
        if openingWords[1] == "item", let entry = items?.groups.flatMap(\.entries).first(where: { $0.id == openingWords[2] }) {
            collectionDetail = .item(entry)
        } else if openingWords[1] == "pet", let card = pets?.cards.first(where: { $0.skill.rawValue == openingWords[2] }) {
            collectionDetail = .pet(card)
        } else { return }
        openingWords = []
    }

    func openWords(drop: () -> Void) {
        guard openingWords.first == "loot" else { return }
        openingWords = []
        drop()
    }
    #endif
}
