import Combine
import Foundation
import IronroadCore
import Observation

/// Lifting on the wrist: which page shows, what the crown is turning, and the
/// taps for a rest that ends. The workout itself, its XP and what is kept on
/// the disk are the same store's as on the iPhone (`LiveWorkoutStore`).
///
/// It lives as long as the app. Leaving the page changes nothing here, so the
/// player comes back to the same set with the same figures.
@MainActor @Observable
final class WatchTrain {
    @MainActor struct Services {
        var now: () -> Date = Date.init
        var sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        /// `ConnectionSettings.accountScope`.
        var scope: () -> String = { "" }
        var haptic: (WatchOutcomeHaptic) -> Void = { _ in }
        /// A result belongs to the finish from before the workout is sent until the finish is left.
        var claim: (_ workoutID: String) -> Void = { _ in }
        var release: (_ workoutID: String) -> Void = { _ in }
        var find: (_ workoutID: String) async -> ProgressionInboxItem? = { _ in nil }
        var markSeen: (ProgressionInboxItem) -> Void = { _ in }
        /// The workout as the Log has it. Nil when it cannot be read now.
        var read: (_ workoutID: String) async -> WorkoutDetailPayload? = { _ in nil }
        /// Why this Watch cannot send just now, if that is not for want of signal.
        var obstacle: () -> WatchNotSent? = { nil }
        /// Has the iPhone bring a key, where that is what is missing.
        var askForKey: () async -> Void = {}
        /// How long Apple Health is given to begin a lift, or to give back the session of one.
        var healthWait: Duration = .seconds(10)
    }

    /// The figures on the drums, before they are logged.
    struct Figures: Equatable {
        var weight: Double?
        var count: Int
        var metres: Double?
        var seconds: Double?
        /// The player turned the time, so it stands and the clock's does not.
        var hasOwnTime = false
    }

    enum Drum: Equatable { case first, second }

    /// A set's XP and where it went, for two seconds.
    struct Strike: Equatable {
        let xp: Double
        /// The most first. They add up to `xp` as it is written.
        let shares: [SetXPShares.Share]
        let until: Date
    }

    /// The record a set beat, for three seconds after its XP.
    struct Record: Equatable {
        let line: RecordLine
        let since: Date
        var until: Date { since.addingTimeInterval(RecordPopUpTimeline.length) }
    }

    enum Page: Equatable {
        case routines, overview, finish, strike(Strike), record(Record), rest(LiveWorkout.Rest), hold(HoldClock), set(LiveWorkout.RowReference)
        /// Every exercise, to swap one for or to add.
        case list(ExerciseListPresentation.Choice)
        /// A logged set just taken out, with the way back.
        case removed(LiveWorkout.RemovedSet)
    }

    enum Refresh: Equatable { case still, turning, done(String), failed(String) }

    static let strikeSeconds = 2.0
    /// How long after its time a record is still worth saying.
    private static let recordIsNews = 10.0
    /// A result that has not come by then comes as any other does.
    static let resultTries = 8

    let store: LiveWorkoutStore
    let session: any WatchWorkoutKeeping
    /// A run or a walk, which has the same session, the same place on the disk and the page while there is one.
    var run: WatchRun?
    /// This Watch as a helper of a workout on the iPhone, which has a session of its own.
    @ObservationIgnored var beside: WatchBesideSession?
    /// Finds the player's iPad while Ironroad is open.
    @ObservationIgnored var pad: WatchPadWire?
    let besideFace = WatchBesideFace()
    /// The set on the page. Nil is the overview.
    private(set) var shown: LiveWorkout.RowReference?
    private(set) var strike: Strike?
    private(set) var record: Record?
    /// The list of exercises is open for this.
    private(set) var choosing: ExerciseListPresentation.Choice?
    /// The exercise that has just joined the others, for the workout's page to turn to.
    private(set) var added: UUID?
    /// The set that was on the page before the overview, for Keep going.
    private var left: LiveWorkout.RowReference?
    /// Which drum the crown turns.
    var lit = Drum.second
    private var figures: [UUID: Figures] = [:]
    /// The rest whose road is not to be shown again, by when it began.
    private var restLeft: Date?
    private var restTapped: Date?
    /// The heart as the last set began. A rest's is green once it is back there.
    private(set) var pulseAtSet: Int?
    /// The set it was read for.
    private var pulseRow: LiveWorkout.RowReference?
    /// Both as they were before a set was looked at in this rest, for when the road is back.
    private var pulseBefore: (rest: Date, pulse: Int?, row: LiveWorkout.RowReference?)?
    private(set) var result: ProgressionInboxItem?
    private(set) var resultAt: Date?
    /// What of the workout just paid fell short of last time, and what was left out.
    private(set) var shortfalls: [FinishRecordGroup] = []
    private(set) var hasWaited = false
    private(set) var isSaving = false
    private(set) var isStarting = false
    /// START's wait for Health, which ends with a lift that is thrown away.
    @ObservationIgnored private var asking: Task<Void, Never>?
    private(set) var refresh = Refresh.still
    /// What the last reading of the list brought.
    private var marked: Set<String> = []
    private var listRead: [String]?
    private(set) var startProblem: String?
    /// "Discard this workout?" is on the page.
    var isAskingToDiscard = false
    /// The workout's page opens turned down to its last part, for a board's photograph.
    var opensAtActions = false

    /// Its page is the one on the screen.
    @ObservationIgnored var isOnScreen = false
    @ObservationIgnored var following: AnyCancellable?
    @ObservationIgnored private let services: Services
    @ObservationIgnored private let restAlert: WatchRestAlert?
    @ObservationIgnored private var account = ""
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var pricing: Task<Void, Never>?
    @ObservationIgnored private var lastTouch: Date?
    @ObservationIgnored private var seenHit: UUID?
    @ObservationIgnored private var skillsBefore: [Skill: Double] = [:]
    @ObservationIgnored private var hasLoggedAll = false
    @ObservationIgnored private var homeReadAt: Date?
    @ObservationIgnored private var hasAskedHealth = false

    init(store: LiveWorkoutStore, session: any WatchWorkoutKeeping, restAlert: WatchRestAlert? = nil, services: Services) {
        self.store = store
        self.session = session
        self.restAlert = restAlert
        self.services = services
        restAlert?.said = { [weak store] in store?.note($0, ofRest: $1) }
        account = services.scope()
        listRead = store.home?.routines.map(\.routineID)
        skillsBefore = store.reading?.xpBySkill ?? [:]
        seenHit = store.hit?.id
        session.stateChanged = { [weak self] in
            self?.restAlert?.apply()
            self?.run?.sessionChanged()
        }
    }

    private var now: Date { services.now() }
    /// A board's photograph is of one moment. Everywhere else the time is the time.
    private var frozen: Date?
    func time(_ date: Date) -> Date { frozen ?? date }
    var workout: LiveWorkout? { store.workout }

    /// Both parts on, as last read for this account, or a workout that is still somebody's.
    var isOffered: Bool {
        store.hasPage || beside?.isHelping == true || !store.unsent.isEmpty || offersLifts || offersRuns || run?.isBusy == true || run?.live.unsent.isEmpty == false
    }
    var offersLifts: Bool { store.parts[.lift] && store.parts[.watch] }
    var offersRuns: Bool { run != nil && store.parts[.watchRun] }

    /// Whether what is on this page is that account's, and will stay.
    func isOfAccount(_ scope: String) -> Bool { store.hasPage && scope == account || run?.isOfAccount(scope) == true }

    /// Something on this page would be lost to the player if another took its place.
    var isBusy: Bool { store.hasPage || run?.isBusy == true }

    var page: Page {
        if store.finish != nil, strike == nil, record == nil { return .finish }
        guard let workout = store.workout else { return .routines }
        if let strike { return .strike(strike) }
        if let record { return .record(record) }
        if let choosing { return .list(choosing) }
        if let removed = store.removed { return .removed(removed.set) }
        guard let shown, let row = workout.row(shown) else { return .overview }
        if let hold = workout.hold, hold.row == shown { return .hold(hold) }
        if let rest = workout.rest, rest.startedAt != restLeft, row.loggedAt == nil || workout.current == nil { return .rest(rest) }
        return .set(shown)
    }

    func presentation() -> LiveWorkoutPresentation? {
        workout.map { LiveWorkoutPresentation(workout: $0, reading: store.reading, road: store.road) }
    }

    // MARK: - The app comes and goes

    func becameActive() async {
        store.isAway = false
        if beside?.isHelping != true { beside?.rowReturns?.check() }
        pad?.open(true)
        store.load()
        // One left open as the app closed. Its page is not on the screen any more.
        if workout?.correcting != shown { closeReopened() }
        settle()
        priceNew()
        if let workout, workout.finishedAt == nil, session.state == .idle { await takeUpSession(workout) }
        await run?.becameActive()
        await sendKept()
        // The launcher's own cells depend on it, but it need not be asked at every raise of the wrist.
        if homeReadAt.map({ now.timeIntervalSince($0) > 900 }) ?? true { await readHome() }
        await askHealth()
    }

    /// Before the first workout, as Apple has it, and with the app in front. Left until START on the iPhone, Health's
    /// question would open on a wrist that nobody is looking at. Apple shows it only for what it has not asked.
    private func askHealth() async {
        guard !hasAskedHealth, store.isAway != true, offersLifts || offersRuns, !isBusy, !isStarting, beside?.isHelping != true else { return }
        hasAskedHealth = true
        await session.ask(for: nil)
    }

    func wentAway() {
        store.isAway = true
        beside?.rowReturns?.stop()
        pad?.open(false)
        run?.wentAway()
    }

    /// Another account, or the same one with another key.
    func connectionChanged() async {
        beside?.rowReturns?.stop()
        if store.isAway != true, beside?.isHelping != true { beside?.rowReturns?.check() }
        let before = store.workout?.id, isAnother = services.scope() != account
        account = services.scope()
        store.accountChanged()
        if isAnother {
            forgetPages()
            figures = [:]
            if before != nil { await session.discard() }
            forgetFinish()
            listRead = store.home?.routines.map(\.routineID)
            marked = []
            homeReadAt = nil
        }
        await run?.accountChanged()
        await sendKept()
    }

    private func readHome() async {
        await store.refreshHome()
        if store.homeProblem == nil { homeReadAt = now }
    }

    /// The system opened the app again because its session was still going.
    func recoverSession() async {
        store.load()
        if let workout, workout.finishedAt == nil, session.state == .idle { await takeUpSession(workout) }
        await run?.load()
    }

    private func takeUpSession(_ workout: LiveWorkout) async {
        let id = LiveWorkoutStore.sentID(workout)
        await giveHealthTime { [self] in
            if await session.recover(workoutID: id) { return }
            guard store.workout?.id == workout.id, session.state == .idle else { return }
            await session.start(workoutID: id, at: now)
        }
    }

    /// Nothing here waits longer for Health than this. The session knows whose it is, whenever the answer comes.
    private func giveHealthTime(_ work: @escaping @MainActor () async -> Void) async {
        _ = await RunSender.first(within: services.healthWait, work)
    }

    /// Sends what waits, and tries again by itself for as long as the app is awake.
    func sendKept() async {
        await sendAll()
        guard hasWaiting else { return }
        if services.obstacle() != nil { Task { await services.askForKey() } }
        retry?.cancel()
        let services = services
        retry = Task {
            for minutes in [1, 2, 4, 8] + Array(repeating: 15, count: 40) {
                do { try await services.sleep(.seconds(minutes * 60)) } catch { return }
                await sendAll()
                guard !Task.isCancelled, hasWaiting else { return }
            }
        }
    }

    var hasWaiting: Bool { store.unsent.contains(where: \.isWaiting) || run?.hasWaiting == true }

    private func sendAll() async {
        await store.sendUnsent()
        await run?.send()
    }

    // MARK: - The routines

    func openedList() async {
        if refresh != .turning { refresh = .still }
        await readHome()
        noteList()
        if offersRuns { Task { await run?.readRuns() } }
        // The first few are kept whole, so that a basement has them.
        for card in listed.prefix(5) where !Task.isCancelled && store.homeProblem == nil && store.workout == nil {
            await store.read(beginning(card.routineID))
        }
    }

    /// Asks Hevy for its routines, and then reads the list.
    func refreshFromHevy() async {
        guard refresh != .turning else { return }
        refresh = .turning
        let brought = await store.refreshRoutines()
        noteList()
        if store.homeProblem != nil {
            refresh = .failed(homeWords)
        } else if let obstacle = services.obstacle() {
            refresh = .failed(WatchActionCopy.message(for: obstacle, isRetry: false))
        } else {
            refresh = brought.map(Refresh.done) ?? .still
        }
    }

    /// Those the list did not have before. One that has just come is among them at once, so that its card comes in where it will stand.
    var newRoutines: Set<String> {
        guard let home = store.home else { return marked }
        return marked.union(RoutineListChange.new(before: listRead, now: home.routines.map(\.routineID)))
    }

    /// What is planned for today first, as on the iPhone, and what is new straight beneath it.
    var listed: [TrainRoutineCard] { store.home?.listed(new: newRoutines, now: store.now, calendar: .current) ?? [] }

    func isPlannedToday(_ routineID: String) -> Bool { plan(of: routineID) != nil }

    private func plan(of routineID: String) -> TrainPlannedToday? { store.home?.plan(of: routineID, now: store.now, calendar: .current) }

    /// Today's plan has the changes made for the day, and is ticked off when it is done.
    private func beginning(_ routineID: String) -> LiveWorkoutStore.Start { plan(of: routineID).map { .plan($0.planID) } ?? .routine(routineID) }

    /// The page before a run or a walk. The others that can be planned are not recorded here.
    func openRun(_ activity: ActivityType) {
        let today = store.home?.plannedToday(now: store.now, calendar: .current) ?? []
        run?.open(activity, plan: today.first { $0.exercise?.kind.activity == activity })
    }

    var homeWords: String {
        switch store.homeProblem {
        case .notConnected: ConnectionCopy.promptTitle
        case .server: WorkoutLogCopy.serverBusy
        case .noSignal, nil: WorkoutLogCopy.noSignal
        }
    }

    private func noteList() {
        guard store.homeProblem == nil, let home = store.home else { return }
        let ids = home.routines.map(\.routineID)
        // One that was new the last time is one of the others now.
        marked = RoutineListChange.new(before: listRead, now: ids)
        listRead = ids
    }

    func start(_ routineID: String) async {
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        startProblem = nil
        do { try await store.start(beginning(routineID)) } catch {
            startProblem = switch store.problem {
            case .fromANewerApp?: WorkoutLogCopy.updateToFinish(on: "Watch")
            case .couldNotOpen?: WorkoutLogCopy.couldNotOpen(on: "Watch")
            default: homeWords
            }
            return
        }
        guard let workout = store.workout else { return }
        forgetPages()
        figures = [:]
        skillsBefore = store.reading?.xpBySkill ?? [:]
        marked.remove(routineID)
        Task { await store.exerciseList.refresh() }
        // On the disk already. Health may ask its question now, and the lift goes on without the answer.
        guard session.state != .running else { return }
        let asking = Task {
            await giveHealthTime { [store, session] in
                guard store.workout?.id == workout.id else { return }
                await session.start(workoutID: LiveWorkoutStore.sentID(workout), at: workout.startedAt)
            }
        }
        self.asking = asking
        await asking.value
    }

    // MARK: - Moving about

    func open(_ block: LiveWorkout.Block) {
        guard let row = block.rows.first(where: { $0.loggedAt == nil }) ?? block.rows.last else { return }
        // The player asked for the set, so a rest that runs does not cover it.
        restLeft = workout?.rest?.startedAt
        show(.init(block: block.id, row: row.id))
        notePulse()
    }

    func showOverview() {
        closeReopened()
        left = shown
        shown = nil
        added = nil
    }

    private func show(_ row: LiveWorkout.RowReference?) {
        closeReopened()
        shown = row
        lit = .second
        added = nil
    }

    private func forgetPages() {
        show(nil)
        left = nil
        strike = nil
        record = nil
        choosing = nil
        pulseRow = nil
    }

    /// A set begins as its page opens, not as the one before it ends: the rest between them is what brings the heart down.
    private func notePulse() {
        guard case .set(let row) = page, row != pulseRow, workout?.row(row)?.loggedAt == nil else { return }
        if let rest = restBehind(at: now), pulseBefore?.rest != rest.startedAt { pulseBefore = (rest.startedAt, pulseAtSet, pulseRow) }
        pulseRow = row
        pulseAtSet = session.pulse(at: now) ?? pulseAtSet
    }

    /// The set before or after, straight on into the exercise beside it.
    func neighbour(_ way: Int) -> LiveWorkout.RowReference? {
        guard let workout, let shown else { return nil }
        let rows = workout.blocks.flatMap { block in block.rows.map { LiveWorkout.RowReference(block: block.id, row: $0.id) } }
        guard let index = rows.firstIndex(of: shown), rows.indices.contains(index + way) else { return nil }
        return rows[index + way]
    }

    /// Before the first set and after the last there is the workout.
    func move(_ way: Int) {
        guard let next = neighbour(way) else { return showOverview() }
        restLeft = workout?.rest?.startedAt
        show(next)
        notePulse()
    }

    // MARK: - Another exercise

    /// The one that Swap exercise is about: the one in hand, for as long as it has a set to do.
    var swappable: UUID? { workout.flatMap { workout in (workout.current?.block ?? workout.inHand).flatMap { workout.canSwap($0) ? $0 : nil } } }

    func openList(_ choice: ExerciseListPresentation.Choice) {
        store.exerciseList.load()
        choosing = choice
    }

    func closeList() { choosing = nil }

    var list: ExerciseListPresentation? {
        guard let choosing, let workout else { return nil }
        return ExerciseListPresentation(choice: choosing, workout: workout, exercises: store.exerciseList.exercises)
    }

    /// It is in the workout at once. One in place of another is next, and opens; one more waits its turn at the end of the
    /// others, unless they are all done. A rest that is going on goes on.
    func choose(_ listing: TrainExerciseListing) {
        guard let choosing, let before = workout else { return }
        switch choosing {
        case .swap(let block): store.swap(block: block, for: listing)
        case .add: store.add([listing])
        // The iPhone's, before there is a workout. The Watch has no list for it.
        case .only: return
        }
        self.choosing = nil
        noteHit()
        guard let workout, workout != before,
              let block = workout.blocks.last(where: { $0.templateID == listing.id && $0.loggedCount < $0.rows.count }),
              let row = block.rows.first(where: { $0.loggedAt == nil }) else { return }
        if workout.current?.block == block.id { show(.init(block: block.id, row: row.id)) } else { added = block.id }
        settle()
        priceNew()
    }

    /// Asks what the sets of a new one pay until the server has said, or there is nothing left to ask.
    private func priceNew() {
        pricing?.cancel()
        guard workout?.unpriced?.isEmpty == false else { return }
        let services = services
        pricing = Task {
            for seconds in [5, 15, 30] + Array(repeating: 60, count: 60) {
                let isPriced = await store.priceNew()
                guard !Task.isCancelled else { return }
                // What was logged of it before has its XP now.
                if isPriced { return settle() }
                do { try await services.sleep(.seconds(seconds)) } catch { return }
            }
        }
    }

    // MARK: - The drums

    func kind(_ row: LiveWorkout.RowReference) -> LiftEntryKind {
        guard let workout, let block = workout.block(row.block) else { return .weighted }
        return LiveWorkoutPresentation(workout: workout, reading: nil, road: nil).kind(block)
    }

    func figures(_ row: LiveWorkout.RowReference) -> Figures {
        guard let workout, let set = workout.row(row) else { return Figures(count: 1) }
        if isOpen(row), let kept = figures[row.row] { return kept }
        let page = LiveWorkoutPresentation(workout: workout, reading: nil, road: nil), last = page.last(row)
        let isLogged = set.loggedAt != nil
        let count = isLogged ? set.set.repetitions : nil
        return Figures(weight: set.set.weightKilograms, count: count ?? page.aim(row), metres: set.set.distanceMetres,
                       seconds: isLogged ? set.set.durationSeconds : kind(row) == .timed ? Double(HoldClock.target(set, last: last))
                           : set.set.durationSeconds ?? last?.durationSeconds,
                       hasOwnTime: false)
    }

    func drum(_ which: Drum, _ row: LiveWorkout.RowReference) -> CrownDrum? {
        let kind = kind(row), figures = figures(row)
        switch (kind, which) {
        case (.weighted, .first), (.weightedBodyweight, .first), (.assisted, .first):
            let mark = workout.flatMap { workout in workout.block(row.block).flatMap { block in
                workout.figures.exercises.first { $0.templateID == block.templateID }?.mark } }
            return .weights(from: figures.weight ?? 0, step: LoadEntry.step(mark: mark))
        case (.weighted, .second), (.weightedBodyweight, .second), (.assisted, .second):
            return .repetitions(from: figures.count, hasWeight: true)
        case (.bodyweight, .second): return .repetitions(from: figures.count, hasWeight: false)
        case (.timed, .second):
            return CrownDrum(value: figures.seconds ?? 30, step: Double(LiveWorkoutScorer.holdStep), range: 5...Double(HoldClock.longestSeconds))
        case (.distance, .first): return CrownDrum(value: figures.metres ?? 0, step: 50, range: 0...100_000)
        case (.distance, .second): return CrownDrum(value: figures.seconds ?? 0, step: 1, range: 0...LoggedWorkoutLimits.length)
        case (.bodyweight, .first), (.timed, .first): return nil
        }
    }

    /// How many repetitions would be a record at the weight on the drum, for the rosette beside that figure.
    func recordRepetitions(_ row: LiveWorkout.RowReference) -> Int? {
        guard let workout, let set = workout.row(row), set.loggedAt == nil, !set.set.isWarmUp, let weight = figures(row).weight,
              let marks = LiveRecords(workout).marks(for: row.block), let most = drum(.second, row)?.range.upperBound else { return nil }
        return LiftRecordRules.rosetteRepetitions(weightKilograms: weight, marks: marks, through: Int(most))
    }

    func turn(by notches: Int) {
        guard let shown, isOpen(shown), page == .set(shown), let drum = drum(lit, shown) else { return }
        let value = drum.turned(by: notches).value
        guard value != drum.value else { return }
        var own = figures(shown)
        switch (kind(shown), lit) {
        case (.distance, .first): own.metres = value
        case (.distance, .second), (.timed, .second): (own.seconds, own.hasOwnTime) = (value, true)
        case (_, .first): own.weight = value
        case (_, .second): own.count = Int(value)
        }
        figures[shown.row] = own
    }

    // MARK: - A set

    /// Its drums turn, and it has the gold button: a set still to do, or a logged one being put right.
    func isOpen(_ row: LiveWorkout.RowReference) -> Bool { workout?.row(row)?.loggedAt == nil || workout?.correcting == row }

    /// The clock of a run, a row or a ride is going on the set shown.
    var isTiming: Bool { shown != nil && workout?.distanceClock?.row == shown }

    /// A second touch of the finger that has just pressed something. The tick,
    /// Undo and Change take each other's place, so one touch must not press two.
    private func isSameTouch() -> Bool {
        if let lastTouch, abs(now.timeIntervalSince(lastTouch)) < 1 { return true }
        lastTouch = now
        return false
    }

    /// The tick. It logs the set shown; a hold and a distance begin with it.
    func tick() {
        guard let workout, let shown, isOpen(shown), page == .set(shown), !isSameTouch() else { return }
        if workout.correcting == shown { return putRight(shown) }
        let own = figures(shown), instant = now
        func toHand(_ workout: inout LiveWorkout) { if workout.current?.block != shown.block { workout.bringForward(shown.block) } }
        switch kind(shown) {
        case .timed:
            store.change { workout in
                toHand(&workout)
                if workout.current == shown { workout.startHold(targetSeconds: Int(own.seconds ?? 30), at: instant) }
            }
        case .distance:
            if isTiming || own.hasOwnTime {
                store.change { workout in
                    toHand(&workout)
                    workout.setDistance(own.metres.flatMap { $0 > 0 ? $0 : nil }, shown)
                    if own.hasOwnTime { workout.setTime(own.seconds, shown) }
                }
                store.logDistance(shown)
            } else {
                store.change { workout in
                    toHand(&workout)
                    if workout.current == shown { workout.startClock(at: instant) }
                }
            }
        case .bodyweight: log(shown, own, at: instant)
        case .weighted, .weightedBodyweight, .assisted: log(shown, own, at: instant, weight: own.weight)
        }
        noteHit()
        settle()
    }

    /// One change, so one writing to the disk: the weight and the set are kept together or not at all.
    private func log(_ row: LiveWorkout.RowReference, _ own: Figures, at instant: Date, weight: Double? = nil) {
        try? store.change { workout in
            if let weight, workout.row(row)?.set.weightKilograms != weight { workout.setWeight(weight, row) }
            try workout.log(.repetitions(own.count), in: row, at: instant)
        }
    }

    /// The set logged last of all can be taken back wherever it was, because a
    /// slip of the finger is noticed straight after it. Of an exercise still
    /// going on its last logged set can be, too.
    var canUndo: Bool {
        guard let workout, let shown, !isOpen(shown) else { return false }
        if workout.newestLogged == shown { return true }
        guard let block = workout.block(shown.block), !block.isFinished else { return false }
        return block.rows.last { $0.loggedAt != nil }?.id == shown.row
    }

    /// Every other set of a finished one can be put right instead.
    var canChange: Bool {
        guard let shown, workout?.block(shown.block)?.isFinished == true else { return false }
        return !isOpen(shown) && !canUndo
    }

    /// Opens it on the drums as it was logged. Nothing is changed before the
    /// tick, and leaving the page changes nothing.
    func change() {
        guard canChange, let shown, !isSameTouch() else { return }
        figures[shown.row] = nil
        lit = .second
        store.change { workout in
            workout.bringForward(shown.block)
            workout.correct(shown)
        }
    }

    /// The set as it should have been, by the same rule as on the iPhone
    /// (`LiveWorkout.putRight`). In one change, so all of it is kept or none.
    private func putRight(_ row: LiveWorkout.RowReference) {
        let own = figures(row)
        let entry: LiveWorkout.Entry = switch kind(row) {
        case .timed: .hold(seconds: own.seconds ?? 0)
        case .distance: .distance(metres: own.metres.flatMap { $0 > 0 ? $0 : nil }, seconds: own.seconds ?? 0)
        case .weighted, .weightedBodyweight, .assisted, .bodyweight: .repetitions(own.count)
        }
        try? store.change { workout in
            if let weight = own.weight, workout.row(row)?.set.weightKilograms != weight { workout.setWeight(weight, row) }
            try workout.putRight(entry)
            workout.closeReopened()
        }
        // What it pays now is in the total. No page of its own tells of it.
        seenHit = store.hit?.id
        skillsBefore = store.reading?.xpBySkill ?? [:]
    }

    private func closeReopened() {
        if workout?.reopened != nil { store.change { $0.closeReopened() } }
    }

    /// The set is to be done again, and the workout goes on from it.
    func undo() {
        guard canUndo, let shown, !isSameTouch() else { return }
        figures[shown.row] = nil
        store.undo(shown)
        hasLoggedAll = false
        noteHit()
        show(shown)
    }

    func choose(kind: String) {
        guard let shown else { return }
        store.change { $0.setKind(kind, shown) }
        noteHit()
    }

    func removeSet() {
        guard let shown else { return }
        let next = neighbour(1) ?? neighbour(-1)
        lastTouch = now
        store.removeSet(shown)
        noteHit()
        show(next)
        follow()
    }

    /// Undo on the page of a set taken out: the same set is there again, and on the page.
    func putBack() {
        guard let row = store.removed?.set.reference, !isSameTouch() else { return }
        store.putBackSet()
        noteHit()
        if workout?.row(row) != nil { show(row) }
        settle()
    }

    /// A touch anywhere else on it goes on to the next set now.
    func leaveRemoved() {
        guard store.removed != nil, !isSameTouch() else { return }
        store.forgetRemoved()
        settle()
    }

    func stopHold() {
        store.stopHold()
        noteHit()
        settle()
    }

    func holdLonger() {
        store.holdLonger()
        follow()
    }

    /// What a change brought: the XP to show, and the set that comes next.
    private func noteHit() {
        let after = store.reading?.xpBySkill ?? [:], before = skillsBefore
        skillsBefore = after
        guard let hit = store.hit, hit.id != seenHit else { return }
        seenHit = hit.id
        if abs(hit.gain) >= 0.5 {
            // What a set cost the others is shown as what one brings, with the muscles that lost it.
            let way: Double = hit.gain < 0 ? -1 : 1, skills = Set(after.keys).union(before.keys)
            let gains = Dictionary(uniqueKeysWithValues: skills.map { ($0, way * ((after[$0] ?? 0) - (before[$0] ?? 0))) })
            strike = Strike(xp: hit.gain, shares: SetXPShares.shown(total: abs(hit.gain), gains: gains), until: now.addingTimeInterval(Self.strikeSeconds))
        }
        guard hit.row != nil, let workout else { return }
        if let next = workout.current { show(next) } else { hasLoggedAll = true }
    }

    // MARK: - The rest, and everything else that ends by itself

    /// A touch on the road opens the next set now, and the wrist is not tapped for that rest.
    func leaveRest() {
        guard let rest = workout?.rest else { return }
        restLeft = rest.startedAt
        restTapped = rest.startedAt
        store.change { $0.endRest() }
        notePulse()
        follow()
    }

    /// The sets, while the rest runs on behind them: its time is on their page, and the wrist is still tapped as it ends.
    func lookAtSet() {
        guard case .rest(let rest) = page else { return }
        restLeft = rest.startedAt
        notePulse()
        follow()
    }

    /// The rest that runs on while a set is on the page in place of its road. Nil once it is over, and while a distance is timed.
    func restBehind(at now: Date) -> LiveWorkout.Rest? {
        guard case .set = page, let workout, workout.distanceClock == nil, let rest = workout.rest, RestRoad.phase(rest, now: now) != .over else { return nil }
        return rest
    }

    /// The road again. A set that was being put right is left as it was.
    func backToRest() {
        guard let rest = restBehind(at: now) else { return }
        closeReopened()
        if let workout, let next = workout.current, shown.flatMap({ workout.row($0) })?.loggedAt != nil { show(next) }
        if let before = pulseBefore, before.rest == rest.startedAt { (pulseAtSet, pulseRow) = (before.pulse, before.row) }
        restLeft = nil
        follow()
    }

    /// Everything that is over by now. It may be asked at any moment, and late:
    /// the Watch may have slept through it.
    func settle() {
        store.settleHold()
        noteHit()
        if let until = strike?.until, now >= until { strike = nil }
        if let until = record?.until, now >= until { record = nil }
        if let until = store.removed?.until, now >= until { store.forgetRemoved() }
        if strike == nil, record == nil { sayRecord() }
        if let rest = workout?.rest, now >= rest.endsAt {
            if restTapped != rest.startedAt {
                restTapped = rest.startedAt
                if RestTap.isDue(at: now, endsAt: rest.endsAt) {
                    // A set that was open before now begins now.
                    pulseRow = nil
                    services.haptic(.restOver)
                    store.note(.restIsOver(by: .tap, endsAt: rest.endsAt, now: now), ofRest: rest.endsAt)
                }
            }
            if RestRoad.phase(rest, now: now) == .over { restLeft = rest.startedAt }
        }
        if hasLoggedAll, strike == nil, record == nil, workout?.current == nil {
            hasLoggedAll = false
            Task { await beginFinish() }
        }
        notePulse()
        follow()
    }

    /// The set's own page has gone, so what it beat has the screen, once. The store has decided what that is, as it does on the iPhone.
    /// One the Watch slept through is not said late.
    private func sayRecord() {
        while let next = store.announcements.first {
            store.announcementEnded(next.id)
            guard now < next.endsAt.addingTimeInterval(Self.recordIsNews) else { continue }
            record = Record(line: next.line, since: now)
            return services.haptic(.record)
        }
    }

    private func follow() {
        clock?.cancel()
        let rest = workout?.rest.flatMap { $0.startedAt == restLeft && $0.startedAt == restTapped ? nil : $0 }
        let moments = [strike?.until, record?.until, store.removed?.until, rest?.endsAt, rest?.endsAt.addingTimeInterval(RestRoad.secondsReady), workout?.hold?.endsAt]
        guard let next = moments.compactMap({ $0 }).filter({ $0 > now }).min() else { return }
        let wait = next.timeIntervalSince(now), sleep = services.sleep
        clock = Task { [weak self] in
            // A hair late, never early: at the moment itself it is over.
            do { try await sleep(.milliseconds(Int(wait * 1_000) + 20)) } catch { return }
            self?.settle()
        }
    }

    // MARK: - The finish

    func beginFinish() async {
        strike = nil
        record = nil
        choosing = nil
        store.endAnnouncements()
        await store.beginFinish()
    }

    /// Back to the set the player was on, whether they came from it or by the workout's own page.
    func keepGoing() {
        store.keepGoing()
        if shown == nil, let row = left ?? workout?.current, workout?.row(row) != nil { shown = row }
        settle()
    }

    /// With nothing logged there is nothing to lose, so nothing is asked.
    func askToDiscard() {
        if workout?.hasLoggedSets == true { isAskingToDiscard = true } else { Task { await discard() } }
    }

    func discard() async {
        isAskingToDiscard = false
        if store.isSaved { return await answer(saveBoth: false) }
        store.discard()
        guard store.workout == nil else { return }
        asking?.cancel()
        run?.sendRecord()
        forgetPages()
        follow()
        await session.discard()
    }

    private var savedID: String? { store.finish.map { LoggedWorkouts.workoutID(for: LiveWorkoutStore.sentID($0.workout)) } }

    func save() async {
        guard !isSaving, !store.isSaved, let id = savedID else { return }
        isSaving = true
        // Before anything is sent: the server can pay it, and tell this Watch, before it answers.
        services.claim(id)
        _ = await store.save()
        isSaving = false
        run?.sendRecord()
        guard store.isSaved else { return services.release(id) }
        forgetPages()
        await afterAnswer(id)
    }

    func answer(saveBoth: Bool) async {
        guard let finish = store.finish, let id = savedID, !isSaving else { return }
        isSaving = true
        let left = await store.answer(LiveWorkoutStore.sentID(finish.workout), saveBoth: saveBoth)
        isSaving = false
        run?.sendRecord()
        guard saveBoth, left != nil else {
            // The one in the Log stays, and Health has that one already.
            await session.discard()
            return leave()
        }
        await afterAnswer(id)
    }

    private func afterAnswer(_ id: String) async {
        if case .alreadyInLog? = store.saved { return }
        if case .setAside? = store.saved {
            services.release(id)
            return await endSession()
        }
        if store.unsent.contains(where: \.isWaiting) { Task { await sendKept() } }
        async let health: Void = endSession()
        await awaitResult(id)
        await health
    }

    private func endSession() async {
        guard let finish = store.finish, let ended = finish.workout.finishedAt else { return }
        _ = await session.finish(at: finish.workout.endedAt(finishedAt: ended))
    }

    private func awaitResult(_ id: String) async {
        let wait = Task { [services, wait = store.resultWait] in
            do { try await services.sleep(wait) } catch { return }
            if savedID == id { hasWaited = true }
        }
        defer { if result != nil { wait.cancel() } }
        for _ in 0..<Self.resultTries where savedID == id && result == nil {
            if let found = await services.find(id), savedID == id, found.workoutOutcome != nil {
                result = found
                resultAt = now
                services.markSeen(found)
                if let outcome = found.workoutOutcome { services.haptic(WatchOutcomeFeedback.haptic(for: .outcome(outcome))) }
                let shortfalls = FinishRecordGroup.shortfalls(await services.read(id))
                if savedID == id { self.shortfalls = shortfalls }
                return
            }
            do { try await services.sleep(.seconds(5)) } catch { return }
        }
    }

    /// Done, or any other way out of a finish that is saved.
    func leave() {
        let id = savedID
        store.leaveFinish()
        if let id { services.release(id) }
        forgetFinish()
        homeReadAt = nil
    }

    private func forgetFinish() {
        result = nil
        resultAt = nil
        shortfalls = []
        hasWaited = false
        hasLoggedAll = false
    }

    /// Under a kept workout: why it is still here.
    func waitingWords(_ unsent: UnsentWorkout) -> String {
        if let reason = unsent.setAsideReason { return FinishPresentation.reason(reason) }
        return unsent.question != nil ? WorkoutLogCopy.alreadyInLog : whyNotSent
    }

    func waitingWords(_ run: RunBody) -> String {
        run.setAsideReason.map { $0 == RunSender.conflict ? WorkoutLogCopy.refusedAsConflict : WorkoutLogCopy.refusedAsInvalid } ?? whyNotSent
    }

    private var whyNotSent: String { services.obstacle().map { WatchActionCopy.message(for: $0, isRetry: false) } ?? WorkoutLogCopy.sendsWithSignal }

    #if DEBUG
    /// For a board's photograph.
    func pose(shown: LiveWorkout.RowReference?, strike: Strike? = nil, record: Record? = nil, result: ProgressionInboxItem? = nil, resultAt: Date? = nil,
              newRoutines: Set<String> = [], refresh: Refresh = .still, pulseAtSet: Int? = nil) {
        (self.shown, self.strike, self.record, self.result, self.resultAt) = (shown, strike, record, result, resultAt)
        (marked, self.refresh, self.pulseAtSet) = (newRoutines, refresh, pulseAtSet)
        frozen = now
        clock?.cancel()
    }
    #endif
}
