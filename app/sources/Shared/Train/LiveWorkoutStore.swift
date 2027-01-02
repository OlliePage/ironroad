import Foundation
import IronroadCore
import Observation
#if os(iOS)
import UIKit
#endif

enum TrainBuild {
    /// Whether this build has a TRAIN tab at all, whatever the server has
    /// switched on. True since the first look (`sh-train-first-look`).
    static let isReady = true
    /// Whether a workout can be logged. Without it START starts none, and
    /// nothing is kept, sent or paid. True since workouts can be saved
    /// (`sh-train-log-iphone`).
    static let canLog = true
}

/// The workout in progress and what the TRAIN page shows. It has no screen:
/// the page, the bar, the Lock Screen and the Watch all read this one store.
/// Every change is on disk before it is on screen, so the app can be closed at
/// any moment and the workout is there again.
@MainActor @Observable
final class LiveWorkoutStore {
    @MainActor struct Services {
        /// Nil while no server is connected.
        var client: () -> SkillsAPIClient?
        /// `ConnectionSettings.accountScope`: whose workout this is.
        var scope: () -> String
        var energy: () -> RecoveryEnergyXPTier?
        var now: () -> Date = Date.init
        var isReady = TrainBuild.isReady
        var canLog = TrainBuild.canLog
        var defaults = UserDefaults.standard
        var files = LiveWorkoutFiles()
        var restAlert: (any RestAlerting)?
        /// What the strip on the rest road may say.
        var restFacts = RestFacts.builtIn
        /// Whether alerts are allowed, asking the player if they never answered.
        var askForAlerts: () async -> Bool = { true }
        /// The same without asking, for when there is nobody to ask.
        var areAlertsAllowed: () async -> Bool = { true }
        /// Nil where lifts are not kept in Apple Health, as in a test of the screens.
        var health: (any LiftHealthKeeping)?
        /// How long the finish waits for figures newer than START's.
        var figuresWait: Duration = .seconds(5)
        /// How long the finish waits for the workout's result before it says that it is on its way.
        var resultWait: Duration = .seconds(20)
        /// How long a set taken out can be put back: as long as any other Undo stays.
        var undoWait: Duration = .seconds(6)
        /// Where it is written down when things happened, and never what was lifted.
        var trial: TrialRecordFile?
    }

    enum HomeProblem: Equatable {
        case noSignal, notConnected, server
    }

    /// START of a lift while a run is going, which is brought forward instead.
    struct RunIsGoing: Error {}

    /// What is wrong with the workout on this device's disk.
    enum DraftProblem: Error, Equatable {
        /// A newer app's, or a sort this app does not know. It is left alone,
        /// and START waits for the app that can finish it.
        case fromANewerApp
        /// It could not be made sense of and has been put aside, whole.
        case damagedAndKept
        /// It is there and will not open. START tries again.
        case couldNotOpen
        /// The last change is on screen and not on disk. The next one takes it along.
        case couldNotWrite
    }

    /// XP just earned, on its way to the total (`SetHitMotion`). The page holds
    /// `total` and `road` until it lands.
    struct Hit: Equatable, Identifiable {
        let id: UUID
        /// The set just logged, or nil when going on to another exercise brought
        /// a first-time lift's sum.
        let row: LiveWorkout.RowReference?
        let gain: Double
        /// As they stood before it.
        let total: Double
        let road: LiveWorkoutScorer.Road?
        let at: Date
    }

    /// A record just beaten, for the pill at the top (`RecordPopUp`).
    struct RecordAnnouncement: Equatable, Identifiable {
        let id = UUID()
        let row: LiveWorkout.RowReference
        let line: RecordLine
        let startsAt: Date

        var endsAt: Date { startsAt.addingTimeInterval(RecordPopUpTimeline.length) }
    }

    struct Removed: Equatable {
        let set: LiveWorkout.RemovedSet
        let until: Date
    }

    /// What the finish shows. It stands still from Finish until the player goes
    /// on, or leaves it.
    struct Finish: Equatable {
        let workout: LiveWorkout
        let figures: TrainFiguresPayload
        let reading: LiveWorkoutScorer.Reading?
    }

    private(set) var workout: LiveWorkout?
    /// What the workout pays so far. Nil when this app cannot work it out, and
    /// then every logged set is "XP waiting".
    private(set) var reading: LiveWorkoutScorer.Reading?
    private(set) var road: LiveWorkoutScorer.Road?
    /// Price the match when the log changes, never on the rest clock's ticks.
    private(set) var rookScore: RookScore?
    /// What the set in hand would add, by repetitions or by fives of seconds
    /// (`LiveWorkoutScorer.strip`). Empty for a run, a row or a ride.
    private(set) var strip: [SetXP] = []
    private(set) var hit: Hit?
    /// A logged set the player has just taken out, for as long as it can be put back.
    private(set) var removed: Removed?
    @ObservationIgnored private var fading: Task<Void, Never>?
    /// The one that shows is first. Another waits for it.
    private(set) var announcements: [RecordAnnouncement] = []
    /// The rest road stays shut until the last record has been read.
    private(set) var roadWaitsUntil: Date?
    /// Whether the app is off the screen, as the scene says. Nil until it has.
    var isAway: Bool? {
        didSet {
            guard isAway != oldValue else { return }
            if isAway == false { settleHold() } else { routines.sendNow() }
            followRest()
            onWrite?()
        }
    }
    /// Called after anything the Lock Screen's panel shows or depends on may
    /// have changed, once it is on disk.
    @ObservationIgnored var onWrite: (() -> Void)?
    /// The rest during which the player is told that no alert will come.
    private var restWithNotice: Date?
    var saysAlertsAreOff: Bool { restWithNotice != nil && restWithNotice == workout?.rest?.startedAt }
    @ObservationIgnored private var alertsAreAllowed = false
    @ObservationIgnored private var askedDuring: Date?
    @ObservationIgnored private var isAsking = false
    /// Finished and not sent yet, the oldest first.
    var unsent: [UnsentWorkout] { outbox.workouts }
    /// Finished ones on this device that this app cannot open.
    var unreadable: [UnreadableWorkout] { outbox.unreadable }
    private let outbox: WorkoutOutbox
    @ObservationIgnored private let toHealth: LiftsToHealth?
    /// The figures for the instant the workout ended. They are not kept with it:
    /// one gone on with is priced as before.
    private var finishFigures: TrainFiguresPayload?
    /// The workout just saved, for its page alone. The workout itself is in the outbox.
    private var ending: (finish: Finish, revision: Int)?
    private(set) var problem: DraftProblem?
    private(set) var home: TrainHomePayload?
    private(set) var homeProblem: HomeProblem?
    /// The routine on its own page, and those changed here.
    let routines: RoutineStore
    /// The parts of Train the server has switched on, as last read for this account.
    private(set) var parts: TrainParts { didSet { if parts != oldValue { onWrite?() } } }
    /// Routines nobody has read from Hevy yet are read once without being asked for.
    @ObservationIgnored private var hasAskedForRoutines = false
    @ObservationIgnored private var scope: String
    /// How many times this workout has been written.
    @ObservationIgnored private(set) var revision = 0
    @ObservationIgnored let services: Services
    /// Every exercise there is, to change one for or to add.
    let exerciseList: TrainExerciseListStore

    init(_ services: Services) {
        self.services = services
        toHealth = services.health.map { LiftsToHealth(health: $0, files: services.files) }
        outbox = WorkoutOutbox(services, toHealth: toHealth)
        routines = RoutineStore(services)
        exerciseList = TrainExerciseListStore(services)
        scope = services.scope()
        parts = Self.keptParts(scope, in: services.defaults)
        routines.changed = { [weak self] in self?.routinesChanged(isSaved: $0) }
        load()
    }

    /// Whether there is a TRAIN tab. What was last read decides, so a phone
    /// with no signal keeps its tab, and nobody's tab comes and goes.
    var showsTrain: Bool {
        services.isReady && (workout != nil || !unsent.isEmpty || !unreadable.isEmpty || TrainPart.allCases.contains { parts[$0] })
    }

    /// Everything that keeps, sends or prices a set, or asks for a permission
    /// on the way, asks this first.
    var canLog: Bool { services.canLog }

    /// The time a change is made at.
    var now: Date { services.now() }

    // MARK: - On this device

    /// Reads what this player has on the device. A workout in hand stays as it
    /// is, so this can be asked again at any time: a file that would not open
    /// before the first unlock opens now, and a change that would not be written
    /// is written.
    func load() {
        guard services.isReady, canLog else { return }
        defer { onWrite?() }
        exerciseList.load()
        if home == nil { home = services.files.keptHome(scope: scope).map(routines.applied) }
        outbox.load(scope: scope)
        if let workout {
            if problem == .couldNotWrite { write(workout) }
            settleHold()
            return
        }
        do {
            switch try services.files.readDraft(scope: scope) {
            case .draft(let draft)? where unsent.contains { $0.id == Self.sentID(draft.body) }:
                // The app closed after it was saved and before this was removed.
                try services.files.removeDraft(scope: scope)
            case .draft(let draft)?:
                revision = draft.revision
                workout = draft.body
                problem = nil
                note([(at: now, event: .session(.takenUpAgain))], of: draft.body)
                showFigures(draft.body)
                if draft.body.finishedAt != nil { Task { await readFinishFigures() } }
                // One left running as the app closed may have ended since.
                settleHold()
            case .run?:
                // A run is going (`LiveRun`). `mayStart` sees to it that no lift begins over it.
                problem = nil
            case .leftAlone?:
                problem = .fromANewerApp
            case .damaged?:
                try services.files.moveAsideDraft(scope: scope)
                problem = .damagedAndKept
            case nil:
                // The words about a damaged one stay until another workout begins.
                if problem != .damagedAndKept { problem = nil }
            }
        } catch {
            problem = .couldNotOpen
        }
    }

    private func write(_ workout: LiveWorkout) {
        do {
            try services.files.write(LiveWorkoutDraft(deviceID: deviceID, revision: revision + 1, updatedAt: now, body: workout), scope: scope)
            revision += 1
            problem = nil
        } catch {
            problem = .couldNotWrite
        }
    }

    /// Names this install, not a person.
    private var deviceID: String {
        let key = "ironroad.train.device"
        if let kept = services.defaults.string(forKey: key) { return kept }
        let made = UUID().uuidString.lowercased()
        services.defaults.set(made, forKey: key)
        return made
    }

    // MARK: - The workout

    /// The one way a workout is changed: worked out, written, then shown. What
    /// is no news was done before, and has had its XP and its record shown.
    func change(isNews: Bool = true, _ body: (inout LiveWorkout) throws -> Void) rethrows {
        guard canLog, let before = workout else { return }
        guard !blocksWagerEdits else { return }
        var after = before
        try body(&after)
        guard after != before else { return }
        if after.rest?.after != before.rest?.after || after.rest?.startedAt != before.rest?.startedAt {
            after.chooseRestLine(facts: services.restFacts, timeZone: .current) { WorkoutLogCopy.history($0, now: before.startedAt) }
        }
        let scorer = LiveWorkoutScorer(after.figures), reading = read(after, scorer)
        if let reading { after.shownXP = shownXP(before, after, scorer, reading) }
        if isNews { announce(before, &after) }
        write(after)
        // A press that could not be kept is taken back (`perform`).
        if !isPressed || problem != .couldNotWrite {
            note(TrialEvent.made(from: isPressed ? .lockScreen : Self.here, before, after, at: now), of: after)
        }
        if isNews { hit = Self.hit(before, after, road: road, at: now) }
        workout = after
        // Nowhere to put it back.
        if let removed, after.block(removed.set.block) == nil { forgetRemoved() }
        showFigures(after, scorer, reading)
        followRest()
        onWrite?()
    }

    /// Logs the set in hand. A figure no set can have logs nothing.
    func log(_ entry: LiveWorkout.Entry) { try? change { try $0.log(entry, at: now) } }

    func undoLast(in block: UUID) { change { $0.undoLast(in: block) } }

    func undo(_ row: LiveWorkout.RowReference) { change { $0.undo(row) } }

    /// Takes a set out at once. One that was done can be put back for a while.
    func removeSet(_ row: LiveWorkout.RowReference) {
        var taken: LiveWorkout.RemovedSet?
        change { taken = $0.removeSet(row) }
        guard let taken else { return }
        let removed = Removed(set: taken, until: now.addingTimeInterval(services.undoWait / .seconds(1)))
        self.removed = removed
        fading?.cancel()
        fading = Task { [weak self, wait = services.undoWait] in
            do { try await Task.sleep(for: wait) } catch { return }
            if self?.removed == removed { self?.forgetRemoved() }
        }
    }

    /// The set as it was. It is not logged again: nothing begins, and nothing is said of it.
    func putBackSet() {
        guard let removed else { return }
        forgetRemoved()
        change(isNews: false) { $0.putBack(removed.set) }
    }

    func forgetRemoved() {
        fading?.cancel()
        if removed != nil { removed = nil }
    }

    /// What a set of a finished exercise should have said. It changes where it
    /// stands (`LiveWorkout.putRight`): only `log` ever logs one.
    func putRight(_ entry: LiveWorkout.Entry? = nil) { try? change { try $0.putRight(entry) } }

    /// DONE on a run, a row or a ride: the time typed, else the clock's. One
    /// being put right has its figures already.
    func logDistance(_ row: LiveWorkout.RowReference) {
        if workout?.correcting == row { putRight() } else { try? change { try $0.logDistance(row, at: now) } }
    }

    // MARK: - From the Lock Screen

    /// A press on the panel, with no screen and perhaps in an app that was just
    /// started for it. Nobody would see a warning, so a change that will not go
    /// on the disk is taken back: the panel stays as it was and can be pressed again.
    @discardableResult
    func perform(_ action: TrainPanelAction, pressedAt: Date? = nil, lastLog: TrainPanelRule.LastLog? = nil) -> TrainPanelRule.Decision {
        load()
        guard !blocksWagerEdits else { return .notKept }
        let decision = TrainPanelRule.decide(action, workout: workout, pressedAt: pressedAt ?? now, lastLog: lastLog)
        guard decision == .go, let before = workout else {
            if let workout { note([(at: now, event: .press(decision))], of: workout) }
            return decision
        }
        isPressed = true
        defer { isPressed = false }
        let problemBefore = problem
        switch action {
        case .logSet(_, let drawn):
            // The set's own count is the last one chosen. The panel may not have shown it yet.
            let chosen = before.current.flatMap { before.row($0)?.set.repetitions == nil ? nil : drawnCount(before, $0) }
            log(.repetitions(chosen ?? drawn))
        case .changeRepetitions(_, let step):
            guard let row = before.current else { return decision }
            let count = drawnCount(before, row) + step
            change { $0.setRepetitions(min(max(1, count), LiveWorkoutScorer.stripLength(before, row: row)), row) }
        case .addRest(let seconds): change { $0.moveRest(by: TimeInterval(seconds), now: now) }
        }
        if problem == .couldNotWrite, workout != before {
            workout = before
            problem = problemBefore
            hit = nil
            showFigures(before)
            followRest()
            note([(at: now, event: .press(.notKept))], of: before)
            return .notKept
        }
        return decision
    }

    /// As the panel draws it.
    private func drawnCount(_ workout: LiveWorkout, _ row: LiveWorkout.RowReference) -> Int {
        LiveWorkoutPresentation(workout: workout, reading: nil, road: nil).aim(row)
    }

    /// The alert of a rest that a press has begun or moved. An app started for
    /// the press has no scene to say that it is away, and does not know yet
    /// whether alerts are allowed.
    func followPress() async {
        guard isAway != false, isAway == nil || !alertsAreAllowed else { return }
        alertsAreAllowed = await services.areAlertsAllowed()
        // The player may have come to the app meanwhile, and that has its own way.
        if isAway == nil { isAway = true } else { followRest() }
    }

    // MARK: - A hold

    /// START on a hold: five seconds to get into place, and then it counts.
    func startHold() {
        guard let workout, let row = workout.current, let set = workout.row(row) else { return }
        let last = LiveWorkoutPresentation(workout: workout, reading: nil, road: nil).last(row)
        change { $0.startHold(targetSeconds: HoldClock.target(set, last: last), at: now) }
    }

    func holdLonger() { change { $0.holdLonger(now: now) } }

    func stopHold() { change { $0.stopHold(now: now) } }

    /// Logs a hold whose time is up. Asked while the ring shows, when the app
    /// comes forward and when it opens again, because nobody taps DONE in a plank.
    func settleHold() { change { $0.settleHold(now: now) } }

    /// What the hold going on now would pay if it ended after so many seconds.
    /// Nil where the scorer gives no figure, as for a hold never done before.
    func holdXP(seconds: Int) -> Double? {
        guard seconds > 0, let workout, let hold = workout.hold, let scorer = LiveWorkoutScorer(workout.figures),
              case .xp(let xp)? = try? scorer.hold(workout, row: hold.row, seconds: seconds, at: now) else { return nil }
        return xp
    }

    /// The level that hold works towards, with its XP so far already counted.
    func holdLevel(seconds: Int) -> LiveWorkoutPresentation.HoldLevel? {
        guard let workout, let hold = workout.hold, let block = workout.block(hold.row.block) else { return nil }
        var reading = self.reading
        if holdXP(seconds: seconds) != nil, let scorer = LiveWorkoutScorer(workout.figures) {
            var held = workout
            held.stopHold(now: hold.startedAt.addingTimeInterval(Double(seconds)))
            reading = (try? scorer.read(held, at: now)) ?? reading
        }
        return LiveWorkoutPresentation(workout: workout, reading: reading, road: nil).level(block)
    }

    // MARK: - Ending it without the finish

    /// The player has ended it and wants none of it. The question comes first,
    /// on the screen.
    func discard() {
        guard !blocksWagerEdits else { return }
        if let ending, savedQuestion != nil {
            outbox.remove(Self.sentID(ending.finish.workout))
            self.ending = nil
            return
        }
        guard canLog, workout != nil else { return }
        do { try services.files.removeDraft(scope: scope) } catch {
            // It would be back at the next opening, so it is not gone.
            problem = .couldNotWrite
            return
        }
        if let workout { note([(at: now, event: .session(.discarded))], of: workout) }
        forgetWorkout()
    }

    private func forgetWorkout() {
        workout = nil
        revision = 0
        problem = nil
        reading = nil
        road = nil
        rookScore = nil
        rookQuote = nil
        rookDeciding = false
        strip = []
        hit = nil
        forgetRemoved()
        endAnnouncements()
        finishFigures = nil
        followRest()
        onWrite?()
    }

    // MARK: - The finish

    /// Nil until Finish is pressed. After Save it is what was saved.
    var finish: Finish? {
        if let ending { return ending.finish }
        guard let workout, workout.finishedAt != nil else { return nil }
        return Finish(workout: workout, figures: finishFigures ?? workout.figures, reading: reading)
    }

    /// Whether there is a workout to show, one just saved included.
    var hasPage: Bool { workout != nil || ending != nil }

    /// What became of the workout on the finish. Nil before Save, and until the first answer.
    var saved: WorkoutOutbox.Saved? { ending.flatMap { outbox.answers[Self.sentID($0.finish.workout)] } }
    var isSaved: Bool { ending != nil }
    var resultWait: Duration { services.resultWait }

    private var savedQuestion: AlreadyInLogPayload? {
        if case .alreadyInLog(let there)? = saved { there } else { nil }
    }

    static func sentID(_ workout: LiveWorkout) -> String { workout.id.uuidString.lowercased() }

    /// Finish. When the workout ended is kept with it, so one left on this page
    /// for an hour is no longer for it.
    func beginFinish() async {
        guard !blocksWagerEdits else { return }
        guard canLog, var workout else { return }
        if workout.finishedAt == nil {
            workout.finishedAt = now
            write(workout)
            note([(at: now, event: .session(.finished))], of: workout)
            self.workout = workout
            hit = nil
            forgetRemoved()
            endAnnouncements()
            showFigures(workout)
            followRest()
            onWrite?()
        }
        await readFinishFigures()
    }

    /// What the server would pay it by at the instant that is sent. With no
    /// answer in time, or none at all, the figures from START stand.
    private func readFinishFigures() async {
        guard let ended = workout, let finishedAt = ended.finishedAt, ended.hasLoggedSets, let client = services.client() else { return }
        var seen: Set<String> = []
        let ids = ended.blocks.map(\.templateID).filter { seen.insert($0).inserted }
        let asked = scope, energy = services.energy(), wait = services.figuresWait
        let began = ended.startedAt(finishedAt: finishedAt), instant = ended.endedAt(finishedAt: finishedAt)
        let figures = await withTaskGroup(of: TrainFiguresPayload?.self) { group in
            group.addTask { try? await client.trainFigures(ids: ids, startedAt: began, at: instant, energy: energy) }
            group.addTask {
                try? await Task.sleep(for: wait)
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
        guard let figures, asked == scope, workout == ended else { return }
        finishFigures = figures
        showFigures(ended)
    }

    /// Back to the workout as it was, with its clock still counting from START.
    /// After Save this is only for one whose question was put away unanswered.
    func keepGoing() {
        var workout: LiveWorkout, saved: String?
        if let ending, savedQuestion != nil {
            workout = ending.finish.workout
            revision = ending.revision
            saved = Self.sentID(workout)
        } else if let going = self.workout, going.finishedAt != nil {
            workout = going
        } else { return }
        workout.finishedAt = nil
        write(workout)
        if let saved {
            // With no draft on the disk the saved one is all there is.
            guard problem == nil else { return }
            outbox.remove(saved)
            ending = nil
        }
        note([(at: now, event: .session(.keptGoing))], of: workout)
        finishFigures = nil
        self.workout = workout
        showFigures(workout)
        followRest()
        onWrite?()
    }

    /// Saves the finished workout and sends it. It is on the disk as what is to
    /// be sent before it is gone as a workout in hand, so the app can close at
    /// any moment and it is one workout. Nil when there is nothing to save, or
    /// when it could not be written, and then it is still in hand.
    func save() async -> WorkoutOutbox.Saved? {
        guard !blocksWagerEdits else { return nil }
        guard canLog, let finish, let workout, let finishedAt = workout.finishedAt,
              let submission = workout.submission(finishedAt: finishedAt, keepBoth: false) else { return nil }
        do {
            var pending = UnsentWorkout(
                id: submission.id, body: try APIJSONCoding.encode(submission), title: submission.title, startedAt: submission.startedAt,
                endedAt: submission.endedAt, setCount: workout.setsDone, previewXP: finish.reading?.total)
            let summary = WorkoutFinishSummary(workout, finishedAt: finishedAt, figures: finish.figures)
            if summary.hasRookMatch { pending.matchSummary = summary }
            try outbox.add(pending)
        } catch {
            problem = .couldNotWrite
            return nil
        }
        // One left behind is taken away when the disk is next read (`load`).
        try? services.files.removeDraft(scope: scope)
        ending = (finish, revision)
        forgetWorkout()
        await outbox.send()
        return outbox.answers[submission.id]
    }

    /// The player is done with the finish, whatever became of what was saved.
    func leaveFinish() { ending = nil }

    // MARK: - Not sent yet

    func sendUnsent() async {
        guard services.isReady, canLog else { return }
        await outbox.send()
        await routines.send()
    }

    /// Which to keep, where the Log has one like it.
    func answer(_ id: String, saveBoth: Bool) async -> WorkoutOutbox.Saved? { await outbox.answer(id, saveBoth: saveBoth) }

    /// One the server will not take, or has asked about. Only the player does this.
    func removeUnsent(_ id: String) { outbox.remove(id) }

    func removeUnreadable(_ unreadable: UnreadableWorkout) { outbox.remove(unreadable) }

    // MARK: - The rest's alert

    /// In front the rest's own clock is on screen, so only a player who is away
    /// has an alert. This is the one place it is set, moved and taken away.
    private func followRest() {
        guard canLog, let isAway else { return }
        // A hold left running logs itself, so its alert is for the rest after it.
        var then = self.workout
        let hold = then?.hold
        if let hold { then?.settleHold(now: hold.endsAt) }
        guard let workout = then, workout.finishedAt == nil, let rest = workout.rest, rest.endsAt > now else {
            services.restAlert?.cancel()
            return
        }
        guard isAway else {
            services.restAlert?.cancel()
            // Not over the ring: the player's hands are on the floor.
            if hold == nil { askForAlerts(rest) }
            return
        }
        guard alertsAreAllowed, let next = LiveWorkoutPresentation(workout: workout, reading: nil, road: nil).nextUp else { return }
        services.restAlert?.set(endsAt: rest.endsAt, title: WorkoutLogCopy.restIsOver,
                                body: [next.name, next.place].compactMap { $0 }.joined(separator: "\n"))
    }

    /// The first rest asks. After a no each rest looks again, because it may
    /// have been allowed in Settings since; the system asks the player only once.
    private func askForAlerts(_ rest: LiveWorkout.Rest) {
        guard !alertsAreAllowed, !isAsking, askedDuring != rest.startedAt else { return }
        askedDuring = rest.startedAt
        isAsking = true
        Task {
            alertsAreAllowed = await services.askForAlerts()
            isAsking = false
            let key = "ironroad.train.alertsOffShown"
            if alertsAreAllowed {
                // The player may have gone away while the question was open.
                followRest()
            } else if !services.defaults.bool(forKey: key) {
                services.defaults.set(true, forKey: key)
                restWithNotice = workout?.rest?.startedAt
            }
        }
    }

    // MARK: - The trial record

    #if os(watchOS)
    private static let here = TrialEvent.From.watch
    #else
    private static let here = TrialEvent.From.app
    #endif
    /// A press on the Lock Screen is being done.
    @ObservationIgnored private var isPressed = false
    @ObservationIgnored private var lastSaid: (event: TrialEvent, endsAt: Date)?

    private func note(_ events: [(at: Date, event: TrialEvent)], of workout: LiveWorkout) {
        services.trial?.add(events, kind: BesideState.Kind.lift.rawValue, of: workout.startedAt)
    }

    /// What was said of the rest that ends at `endsAt`. Its notice is set again
    /// at every change, and is written down once.
    func note(_ event: TrialEvent, ofRest endsAt: Date) {
        guard let workout, lastSaid?.event != event || lastSaid?.endsAt != endsAt else { return }
        lastSaid = (event, endsAt)
        note([(at: now, event: event)], of: workout)
    }

    // MARK: - Records

    /// Only logging a set says anything, and one taken back takes its line with
    /// it. Away from the screen nothing is kept to be said late.
    private func announce(_ before: LiveWorkout, _ after: inout LiveWorkout) {
        let row = isAway == true ? nil : Self.justLogged(before, after)
        announcements.removeAll { after.row($0.row)?.loggedAt == nil }
        if let row, let line = after.announceRecord(row) {
            let soonest = now.addingTimeInterval(RecordPopUpTimeline.afterTap)
            announcements.append(.init(row: row, line: line, startsAt: max(soonest, announcements.last?.endsAt ?? soonest)))
        }
        if let last = announcements.last {
            roadWaitsUntil = last.endsAt.addingTimeInterval(RecordPopUpTimeline.beforeRoad)
        } else if after.rest?.after != before.rest?.after {
            roadWaitsUntil = nil
        }
    }

    func announcementEnded(_ id: UUID) { announcements.removeAll { $0.id == id } }

    /// The page is out of sight.
    func endAnnouncements() {
        if !announcements.isEmpty { announcements = [] }
        if roadWaitsUntil != nil { roadWaitsUntil = nil }
    }

    private static func justLogged(_ before: LiveWorkout, _ after: LiveWorkout) -> LiveWorkout.RowReference? {
        after.blocks.lazy.flatMap { block in block.rows.map { (LiveWorkout.RowReference(block: block.id, row: $0.id), $0.loggedAt) } }
            .first { $0.1 != nil && before.row($0.0)?.loggedAt == nil }?.0
    }

    /// Nil when nothing was logged and nothing came in.
    private static func hit(_ before: LiveWorkout, _ after: LiveWorkout, road: LiveWorkoutScorer.Road?, at instant: Date) -> Hit? {
        let row = justLogged(before, after)
        let gain = after.shownXP - before.shownXP
        guard row != nil || gain > 0 else { return nil }
        return Hit(id: UUID(), row: row, gain: gain, total: before.shownXP, road: road, at: instant)
    }

    /// What the workout pays, up or down. Only a lift never done before that is opened again is another
    /// matter: its sum is not lost, it waits, and stands as far as it would be paid if the workout ended here.
    private func shownXP(_ before: LiveWorkout, _ after: LiveWorkout, _ scorer: LiveWorkoutScorer?, _ reading: LiveWorkoutScorer.Reading) -> Double {
        guard before.shownXP > reading.total, !Self.takesBack(before, after), reading.rows.values.contains(.waiting),
              let ended = try? scorer?.read(after, at: now, isFinishing: true) else { return reading.total }
        return max(reading.total, min(before.shownXP, ended.total))
    }

    /// Whether the player has taken something back: a logged set is gone, or
    /// says something else.
    private static func takesBack(_ before: LiveWorkout, _ after: LiveWorkout) -> Bool {
        let rows = Dictionary(uniqueKeysWithValues: after.blocks.flatMap(\.rows).map { ($0.id, $0) })
        return before.blocks.flatMap(\.rows).contains { row in
            row.loggedAt != nil && (rows[row.id]?.loggedAt == nil || rows[row.id]?.set != row.set)
        }
    }

    /// What the scorer cannot say is nil or waiting, and never stops a set from
    /// being logged.
    private func showFigures(_ workout: LiveWorkout, _ scorer: LiveWorkoutScorer?, _ reading: LiveWorkoutScorer.Reading?) {
        self.reading = reading
        road = try? scorer?.road(workout, at: now)
        #if os(iOS)
        rookScore = workout.rookScore(includingRows: UIDevice.current.userInterfaceIdiom == .pad)
        #else
        rookScore = workout.rookScore(includingRows: false)
        #endif
        guard let current = workout.correcting ?? workout.current,
              workout.figures.exercises.first(where: { $0.templateID == workout.block(current.block)?.templateID })?.entryKind != .distance
        else {
            strip = []
            return
        }
        let steps = LiveWorkoutScorer.stripLength(workout, row: current)
        strip = (try? scorer?.strip(workout, row: current, through: steps, at: now)) ?? Array(repeating: .waiting, count: steps)
        #if DEBUG
        if let asDrawn, let id = workout.block(current.block)?.templateID {
            for (index, xp) in strip.enumerated() {
                if case .xp = xp, let drawn = asDrawn(id, workout.row(current)?.set.weightKilograms, index + 1) { strip[index] = .xp(drawn) }
            }
        }
        #endif
    }

    private func read(_ workout: LiveWorkout, _ scorer: LiveWorkoutScorer?) -> LiveWorkoutScorer.Reading? {
        let ended = workout.finishedAt.map(workout.endedAt)
        guard let reading = try? scorer?.read(workout, at: ended ?? now, isFinishing: ended != nil) else { return nil }
        #if DEBUG
        if let asDrawn {
            var rows = reading.rows, total = reading.total
            for block in workout.blocks {
                for row in block.rows {
                    guard case .xp(let xp)? = rows[row.id], let count = row.set.repetitions,
                          let drawn = asDrawn(block.templateID, row.set.weightKilograms, count) else { continue }
                    rows[row.id] = .xp(drawn)
                    total += drawn - xp
                }
            }
            return .init(total: total, xpBySkill: skillsAsDrawn ?? reading.xpBySkill, rows: rows, sums: reading.sums, distanceXP: reading.distanceXP)
        }
        #endif
        return reading
    }

    #if DEBUG
    /// Only for a board's photograph. The boards' figures were rounded skill by
    /// skill, so some are an XP or two from the scorer's: this gives the board's
    /// for an exercise, a weight and a count.
    @ObservationIgnored var asDrawn: ((String, Double?, Int) -> Double?)?
    /// The same by skill, on the finish.
    @ObservationIgnored var skillsAsDrawn: [Skill: Double]?
    #endif

    private func showFigures(_ workout: LiveWorkout) {
        let scorer = LiveWorkoutScorer(finishFigures ?? workout.figures)
        showFigures(workout, scorer, read(workout, scorer))
    }

    // MARK: - The page

    func refreshHome() async {
        guard services.isReady else { return }
        guard let client = services.client() else {
            homeProblem = .notConnected
            return
        }
        let asked = scope
        do {
            let read = try await client.trainHome(energy: services.energy(), timeZone: TimeZone.current.identifier)
            guard asked == scope else { return }
            routines.listWasRead()
            home = routines.applied(to: read)
            homeProblem = nil
            if canLog { services.files.keep(home: read, scope: asked) }
            parts = read.parts
            services.defaults.set(try? JSONEncoder().encode(read.parts), forKey: Self.partsKey(asked))
            if read.problem == "library_unavailable", !hasAskedForRoutines { await refreshRoutines(isFirst: true) }
        } catch {
            guard asked == scope, !Task.isCancelled else { return }
            note(error)
        }
    }

    /// What the last refresh brought, for six seconds.
    private(set) var updateWords: String?
    /// The player asked for one, and its answer is not in yet.
    private(set) var isRefreshingRoutines = false
    /// Hevy's IDs of the routines that came with it, marked until the next one
    /// or until the app is closed.
    private(set) var newRoutineIDs: Set<String> = []
    @ObservationIgnored private var fadingUpdate: Task<Void, Never>?
    /// Planning lists the same routines.
    @ObservationIgnored var onUpdate: (XPForecastRoutineLibraryPayload) -> Void = { _ in }
    /// It reads what they pay again once a change made here is on the server.
    @ObservationIgnored var onRoutinesSaved: () -> Void = {}

    /// Planning refreshes the same library, and TRAIN's rows say the same of it.
    func updated(_ library: XPForecastRoutineLibraryPayload) {
        guard let update = library.update else { return }
        newRoutineIDs = Set(update.added)
    }

    /// The player pulled the page down: the routines are read from Hevy again,
    /// and then the page. What came in is said, but not of the first reading.
    @discardableResult
    func refreshRoutines(isFirst: Bool = false) async -> String? {
        guard services.isReady else { return nil }
        hasAskedForRoutines = true
        let asked = scope
        isRefreshingRoutines = true
        defer { if asked == scope { isRefreshingRoutines = false } }
        var words: String?
        if let client = services.client() {
            // Whether or not Hevy answers, the page is read again and says what is wrong.
            let library = try? await client.xpForecastRoutines(plannedAt: nil, weekStart: nil, weekEnd: nil,
                                                               timeZone: TimeZone.current.identifier, energy: services.energy(),
                                                               refresh: true)
            if let library, asked == scope, !isFirst {
                updated(library)
                onUpdate(library)
                words = WorkoutLogCopy.update(library)
            }
        }
        await refreshHome()
        guard asked == scope else { return nil }
        say(update: words)
        return words
    }

    private func say(update words: String?) {
        fadingUpdate?.cancel()
        updateWords = words
        guard words != nil else { return }
        fadingUpdate = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.updateWords = nil
        }
    }

    private func note(_ error: any Error) {
        switch error {
        case SkillsAPIError.transport: homeProblem = .noSignal
        case SkillsAPIError.notConfigured, SkillsAPIError.unauthorised: homeProblem = .notConnected
        default: homeProblem = .server
        }
    }

    /// What START can begin.
    enum Start: Hashable {
        case routine(String)
        /// Today's, with the changes made for the day.
        case plan(String)
        /// A workout done before, as it was done.
        case pastSession(String)
    }

    /// Reads a routine for its own page. The last one stays until this one is in.
    func read(routineID: String) async { await read(.routine(routineID)) }

    /// Reads what START would begin, so that it does with no signal.
    @discardableResult
    func read(_ start: Start) async -> TrainStartPayload? { try? await payload(start) }

    private func ask(_ client: SkillsAPIClient, for start: Start, patience: TimeInterval?) async throws -> TrainStartPayload {
        let energy = services.energy()
        return switch start {
        case .routine(let id): try await client.trainStart(routineID: id, energy: energy, patience: patience)
        case .plan(let id): try await client.trainStart(planID: id, energy: energy, patience: patience)
        case .pastSession(let id): try await client.trainStart(pastSessionID: id, energy: energy)
        }
    }

    private func payload(_ start: Start) async throws -> TrainStartPayload {
        let asked = scope
        // As it was when it was last read here. Its weights and figures may be
        // older, and that is better than no workout.
        let kept: TrainStartPayload? = switch start {
        case .routine(let id) where canLog: services.files.keptStart(routineID: id, scope: asked)
        case .plan(let id) where canLog: services.files.keptStart(planID: id, scope: asked)
        default: nil
        }
        do {
            guard let client = services.client() else { throw SkillsAPIError.notConfigured }
            // A gym's weak signal can take a quarter of a minute to say no.
            let payload = routines.applied(to: try await ask(client, for: start, patience: kept == nil ? nil : 5))
            // Another player's now, or a routine nobody waits for any more.
            guard asked == scope, !Task.isCancelled else { throw CancellationError() }
            switch start {
            case .routine(let id):
                if canLog { services.files.keep(start: payload, scope: asked) }
                // Its own page may be waiting for it, with no signal until now.
                routines.show(payload, for: id)
            case .plan: if canLog { services.files.keep(start: payload, scope: asked) }
            // One of many, and nobody plans to do it with no signal.
            case .pastSession: break
            }
            return payload
        } catch {
            guard asked == scope, !Task.isCancelled else { throw error }
            // It has been deleted in Hevy, or lifting is switched off for this
            // player, so the page is out of date and is read again.
            if error is XPForecastRoutineIsGone || error as? SkillsAPIError == .unauthorised || error as? SkillsAPIError == .server(status: 404) {
                await refreshHome()
                throw error
            }
            note(error)
            guard let kept else { throw error }
            return routines.applied(to: kept)
        }
    }

    /// Starts `routineID`. A workout already going is never replaced, on screen
    /// or on disk. Once this returns there is a workout to open; otherwise it throws.
    func start(routineID: String) async throws { try await start(.routine(routineID)) }

    /// The same for a plan or a past workout.
    func start(_ start: Start) async throws {
        guard canLog else { throw CancellationError() }
        guard try mayStart() else { return }
        let payload = try await payload(start)
        guard try mayStart() else { return }
        begin(LiveWorkout(payload, id: UUID(), at: now))
    }

    /// The same with the routine as it is on its page, which needs no signal.
    func start(_ payload: TrainStartPayload) throws {
        guard canLog else { throw CancellationError() }
        if try mayStart() { begin(LiveWorkout(payload, id: UUID(), at: now)) }
    }

    // A quote reserves nothing. Recovery uses the decision saved before sending consent.
    private(set) var rookQuote: RookWager?
    private(set) var rookDeciding = false
    var rookUncertain: Bool { workout?.pendingRookDecision != nil || workout?.pendingGearDecision != nil }
    private var blocksWagerEdits: Bool { rookDeciding || rookUncertain }

    var rookWagersEnabled: Bool {
        #if os(iOS)
        services.client()?.canUseRookService == true
        #else
        false
        #endif
    }

    // The server checks the workout start against acceptance, even when
    // a profile takes time to arrive. Leave its clock-skew allowance for transit.
    private var rookWindowEnd: Date { workout?.startedAt.addingTimeInterval(300) ?? .distantPast }

    func rookQuoteDeadline(_ quote: RookWager) -> Date {
        min(quote.expiresAt, rookWindowEnd)
    }

    func requestRookQuote(for id: UUID) async {
        guard let current = workout, current.id == id, !rookDeciding,
              scope == services.scope(), !scope.isEmpty, let client = services.client() else { return }
        guard !rookUncertain else { return }
        guard rookWagersEnabled, now < rookWindowEnd, current.rookWagerInvitation != nil,
              let routine = current.routineID, current.planID == nil, rookQuote == nil else { return }
        let account = scope
        let request = RookOfferRequest(workoutID: Self.sentID(current), routineID: routine)
        guard let quote = try? await client.rookOffer(request),
              scope == account, services.scope() == account, let latest = workout, latest.id == id,
              latest.rookWagerInvitation != nil, !blocksWagerEdits,
              quote.state == .offered, rookQuoteDeadline(quote) > now, latest.canBindRookWager(quote),
              quote.validTerms != nil
        else { return }
        rookQuote = quote
    }

    func answerRookQuote(accept: Bool) async {
        guard rookWagersEnabled, scope == services.scope(), !scope.isEmpty, !blocksWagerEdits,
              let quote = rookQuote, quote.state == .offered, let client = services.client(),
              var current = workout, current.rookWagerInvitation != nil else { return }
        guard quote.validTerms != nil, rookQuoteDeadline(quote) > now, current.canBindRookWager(quote) else { rookQuote = nil; return }
        let decision = RookDecisionRequest(id: quote.id, accept: accept)
        if !accept {
            rookQuote = nil
            // Declining the stake leaves the free match available.
            _ = try? await client.rookDecision(decision)
            return
        }
        // Store consent before transmitting. If the reply gets lost or the app
        // closes, no set can be saved against an unknown stake.
        current.pendingRookDecision = quote.id
        current.rookAgreement = quote
        write(current)
        guard problem == nil else { return }
        workout = current
        await resolveRookDecision(client, current, send: decision)
    }

    /// Explicit opt-out after an ambiguous response. Keep the work already
    /// logged, but never submit or retry acceptance under the original ID.
    func continueWithoutWager() {
        guard !rookDeciding, canLog, scope == services.scope(), !scope.isEmpty,
              let original = workout, let solo = original.soloAfterLostDecision() else { return }
        guard case .draft(let saved)? = try? services.files.readDraft(scope: scope),
              saved.revision == revision, saved.body.id == original.id,
              saved.body.pendingRookDecision == original.pendingRookDecision,
              saved.body.pendingGearDecision == original.pendingGearDecision,
              saved.body.rookWagerID == nil else {
            problem = .couldNotOpen
            return
        }
        write(solo)
        guard problem == nil else { return }
        workout = solo
        rookQuote = nil
        showFigures(solo)
        onWrite?()
    }

    func retryRookDecision() async {
        guard !rookDeciding, let current = workout, scope == services.scope(),
              !scope.isEmpty, let client = services.client() else { return }
        if let terms = current.pendingGearDecision {
            guard current.pendingRookDecision == nil, current.rookWagerID == nil else { return }
            _ = await resolveGearDecision(client, terms, first: false)
        } else if current.pendingRookDecision != nil, !current.rookGearLocked, client.canUseRookService {
            await resolveRookDecision(client, current, send: nil)
        }
    }

    func lockGear(_ terms: RivalWagerRequest) async -> Bool {
        guard canLog, !blocksWagerEdits, !scope.isEmpty, let client = rivalClient,
              var draft = workout, draft.planID == nil, terms.workoutID == draft.id, draft.rivalMatch != nil,
              draft.rookInvitation(at: draft.current) != nil, now < rookWindowEnd else { return false }
        draft.pendingGearDecision = terms
        write(draft)
        guard problem == nil else { return false }
        workout = draft
        onWrite?()
        return await resolveGearDecision(client, terms, first: true)
    }

    /// The server recognises the same workout and pair of items, even after a
    /// rename. An empty profile can't rule out a POST still reaching the server.
    private func resolveGearDecision(_ client: SkillsAPIClient, _ terms: RivalWagerRequest, first: Bool) async -> Bool {
        guard let id = terms.workoutID, workout?.id == id, workout?.pendingGearDecision == terms,
              scope == services.scope() else { return false }
        let account = scope
        rookDeciding = true
        defer { if account == scope && workout?.id == id { rookDeciding = false } }
        let profile: RivalProfile?
        do {
            profile = try await client.wagerRival(terms)
        } catch {
            guard scope == account, services.scope() == account else { return false }
            if first, let refusal = error as? SkillsAPIError,
               [.invalidRequest, .conflict, .unauthorised, .writeNotConfigured, .notConfigured].contains(refusal) {
                // Only a definitive refusal of the first request rules out a lock.
                profile = nil
            } else {
                guard let latest = try? await client.rivalProfile() else { return false }
                profile = latest
            }
        }
        guard scope == account, services.scope() == account, var draft = workout,
              draft.id == id, draft.pendingGearDecision == terms else { return false }
        if let profile {
            func matches(_ stake: RivalStake?) -> Bool {
                stake?.workoutID == id && stake?.season == terms.season &&
                    stake?.yourItem == terms.yourItem && stake?.rivalItem == terms.rivalItem
            }
            if matches(profile.wager?.locked), let match = profile.match {
                draft.join(match, gearLocked: true, season: profile.season)
                guard draft.rookGearLocked else { return false }
            } else {
                // An unsent workout expires as a draw and both pieces return.
                guard matches(profile.wager?.last), profile.wager?.last?.status == "draw" else { return false }
            }
        }
        draft.pendingGearDecision = nil
        write(draft)
        guard problem == nil else { return false }
        workout = draft
        if let profile {
            rivalProfile = profile
            #if os(iOS)
            NotificationCenter.default.post(name: .rivalGearChanged, object: nil)
            #endif
        }
        showFigures(draft)
        onWrite?()
        return profile != nil
    }

    private func resolveRookDecision(_ client: SkillsAPIClient, _ original: LiveWorkout, send: RookDecisionRequest?) async {
        guard let id = original.pendingRookDecision else { return }
        let account = scope, key = Self.sentID(original)
        rookDeciding = true
        defer { if account == scope && workout?.id == original.id { rookDeciding = false } }
        do {
            var answer: RookWager
            if let send { answer = try await client.rookDecision(send) }
            else {
                answer = try await client.rookWager(workoutID: key)
                if answer.state == .offered, answer.id == id, answer.workoutID == key,
                   answer.expiresAt > now, scope == account, services.scope() == account,
                   workout?.pendingRookDecision == id {
                    // If the original POST never arrived, close an out-of-window
                    // offer. An already accepted wager still binds at any age.
                    let consent = original.rookAgreement?.id == id && answer.validTerms != nil
                        && original.canBindRookWager(answer) && rookQuoteDeadline(answer) > now
                    answer = try await client.rookDecision(.init(id: id, accept: consent))
                }
            }
            guard scope == account, services.scope() == account,
                  var draft = workout, draft.id == original.id, draft.pendingRookDecision == id,
                  answer.workoutID == key, answer.id == id, draft.routineID == answer.routineID else { return }
            switch answer.state {
            case .accepted:
                guard draft.bindRookWager(answer) else { return }
            case .expired, .declined, .void:
                draft.rookAgreement = nil
            default: return
            }
            draft.pendingRookDecision = nil
            write(draft)
            guard problem == nil else { return }
            workout = draft
            rookQuote = answer.state == .accepted ? answer : nil
            showFigures(draft)
            onWrite?()
        } catch {
            // An interrupted acceptance stays on disk until this exact decision
            // is known. A timeout must never imply that the wager was declined.
        }
    }

    func rookInvitationLine(for id: UUID) -> RookLine? {
        guard let workout, workout.id == id, services.scope() == scope, !blocksWagerEdits else { return nil }
        let previewWager = rookQuote.map {
            $0.state == .offered && rookQuoteDeadline($0) > now && $0.validTerms != nil
                && workout.rookWagerInvitation != nil && workout.canBindRookWager($0)
        } ?? false
        guard previewWager || workout.rookInvitation(at: workout.current) != nil else { return nil }
        return services.files.withVoice(scope: scope) {
            $0.offer(for: workout, previewWager: previewWager, profile: rivalProfile)
        } ?? nil
    }

    func begin(_ initial: LiveWorkout) {
        var started = initial
        rivalProfile = nil
        rookQuote = nil
        let useProfile = started.routineID != nil && rivalClient != nil
            && (started.planID == nil || started.rivalLiftPlan != nil)
        if !useProfile && started.planID == nil { started.offerRookMatch() }
        write(started)
        note([(at: started.startedAt, event: .session(.started))], of: started)
        showFigures(started)
        workout = started
        if useProfile { Task { await meetRival(in: initial) } }
        onWrite?()
        // Over the workout, which has begun whatever the answer is.
        if let toHealth { Task { await toHealth.askOnce() } }
    }

    private(set) var rivalProfile: RivalProfile?
    var rivalClient: SkillsAPIClient? { services.scope() == scope ? services.client() : nil }

    /// The forecast can follow an accepted match only for the current player.
    func trainingWithRival(in account: String) -> LiveWorkout? {
        guard account == scope, services.scope() == scope, workout?.trainingWithRival == true else { return nil }
        return workout
    }

    private func meetRival(in draft: LiveWorkout) async {
        let asked = scope
        guard let client = rivalClient, let routine = draft.routineID,
              let profile = try? await client.rivalProfile(),
              services.scope() == asked, scope == asked, workout?.id == draft.id else { return }
        // Until the player chooses, keep the occasional local encounter.
        // A paused, deferred or unavailable profile must never roll a second opponent.
        if profile.settings.state == .unintroduced {
            if draft.planID == nil { change(isNews: false) { $0.offerRookMatch() } }
            return
        }
        guard profile.settings.state == .active, profile.meetingsThisWeek < profile.effectiveLimit,
              let joined = try? await client.meetRival(.init(workoutID: draft.id, revision: profile.settings.revision,
                                                            weekStart: profile.weekStart, routineID: routine,
                                                            scheduled: draft.planID != nil || profile.season?.plan != nil ? true : nil,
                                                            liftPlan: draft.rivalLiftPlan)),
              services.scope() == asked, scope == asked, joined.settings == profile.settings,
              joined.match?.plannedVisit?.plan == draft.rivalLiftPlan,
              joined.match?.plannedVisit.map({ $0.revision == profile.settings.revision && $0.workoutID == draft.id }) ?? true,
              joined.weekStart == profile.weekStart, joined.meetingsThisWeek > 0,
              joined.meetingsThisWeek <= joined.effectiveLimit else { return }
        acceptRival(joined, for: draft.id)
    }

    func acceptRival(_ profile: RivalProfile, for id: UUID) {
        guard services.scope() == scope, workout?.id == id, profile.settings.state == .active else { return }
        rivalProfile = profile
        if let match = profile.match {
            let locked = profile.wager?.locked?.workoutID == id
            change(isNews: false) { $0.join(match, gearLocked: locked, season: profile.season) }
        }
    }

    // MARK: - A routine's own page

    /// As it was last read here at once, and then as the server has it.
    func openRoutine(_ id: String) {
        routines.open(id)
        if canLog, let kept = services.files.keptStart(routineID: id, scope: scope) { routines.show(routines.applied(to: kept), for: id) }
        Task { await read(routineID: id) }
    }

    /// There is a list of exercises to make one from.
    var canMakeRoutines: Bool { home?.parts[.lift] == true && !exerciseList.exercises.isEmpty }

    /// A new routine, with nothing in it. False when nothing says what a set
    /// would pay this player: the first time, with no signal.
    func newRoutine() async -> Bool {
        let asked = scope
        var player = services.files.keptPlayer(scope: asked)
        if player == nil {
            player = try? await services.client()?.trainFigures(ids: [], startedAt: now, at: now, energy: services.energy()).player
        }
        guard asked == scope else { return false }
        guard let player else {
            await refreshHome()
            return false
        }
        routines.startNew(player)
        return true
    }

    private func routinesChanged(isSaved: Bool) {
        home = home.map(routines.applied)
        guard isSaved else { return }
        onRoutinesSaved()
        Task { await refreshHome() }
    }

    /// Whether another workout may begin. Throws when there is one on the disk
    /// that this app cannot open.
    func mayStart() throws -> Bool {
        load()
        if let problem, problem == .fromANewerApp || problem == .couldNotOpen { throw problem }
        if case .run? = try services.files.readDraft(scope: scope) { throw RunIsGoing() }
        return workout == nil
    }

    #if DEBUG
    /// What a board shows, for its photograph.
    func adopt(home: TrainHomePayload, routine: TrainStartPayload?, workout: LiveWorkout?, problem: HomeProblem?,
               rivalProfile: RivalProfile? = nil) {
        self.rivalProfile = rivalProfile
        self.home = home
        if let routine {
            routines.open(routine.routineID)
            routines.show(routine, for: routine.routineID)
        }
        self.workout = workout
        homeProblem = problem
        parts = home.parts
        guard canLog, var workout else { return }
        workout.shownXP = read(workout, LiveWorkoutScorer(workout.figures))?.total ?? 0
        self.workout = workout
        showFigures(workout)
    }
    #endif

    /// Another player, or another server, may be connected. A new key for the
    /// same player changes nothing here. What was on screen is on disk under its
    /// own player, and is there when they come back.
    func accountChanged() {
        let next = services.scope()
        if next != scope { rivalProfile = nil }
        guard next != scope else { return }
        if problem == .couldNotWrite, let workout { write(workout) }
        scope = next
        hasAskedForRoutines = false
        say(update: nil)
        newRoutineIDs = []
        isRefreshingRoutines = false
        forgetWorkout()
        ending = nil
        outbox.load(scope: next)
        home = nil
        homeProblem = nil
        routines.accountChanged(to: next)
        parts = Self.keptParts(next, in: services.defaults)
        load()
    }

    private static func partsKey(_ scope: String) -> String { "ironroad.train.parts.\(scope)" }

    private static func keptParts(_ scope: String, in defaults: UserDefaults) -> TrainParts {
        defaults.data(forKey: partsKey(scope)).flatMap { try? JSONDecoder().decode(TrainParts.self, from: $0) } ?? .init([])
    }
}
