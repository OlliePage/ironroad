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
        /// Why this Watch cannot send just now, if that is not for want of signal.
        var obstacle: () -> WatchNotSent? = { nil }
        /// Has the iPhone bring a key, where that is what is missing.
        var askForKey: () async -> Void = {}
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
        /// The three largest at most, the most first.
        let shares: [Share]
        let until: Date
        struct Share: Equatable { let skill: Skill, xp: Double }
    }

    enum Page: Equatable {
        case routines, overview, finish, strike(Strike), rest(LiveWorkout.Rest), hold(HoldClock), set(LiveWorkout.RowReference)
    }

    enum Refresh: Equatable { case still, turning, done(String), failed(String) }

    static let strikeSeconds = 2.0
    /// A result that has not come by then comes as any other does.
    static let resultTries = 8

    let store: LiveWorkoutStore
    let session: any WatchWorkoutKeeping
    /// A run or a walk, which has the same session, the same place on the disk and the page while there is one.
    var run: WatchRun?
    /// The set on the page. Nil is the overview.
    private(set) var shown: LiveWorkout.RowReference?
    private(set) var strike: Strike?
    /// Which drum the crown turns.
    var lit = Drum.second
    private var figures: [UUID: Figures] = [:]
    /// The rest whose road is not to be shown again, by when it began.
    private var restLeft: Date?
    private var restTapped: Date?
    /// The heart as the last set began. A rest's is green once it is back there.
    private(set) var pulseAtSet: Int?
    private(set) var result: ProgressionInboxItem?
    private(set) var resultAt: Date?
    private(set) var hasWaited = false
    private(set) var isSaving = false
    private(set) var isStarting = false
    private(set) var refresh = Refresh.still
    /// Since the list was last on this screen.
    private(set) var newRoutines: Set<String> = []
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
    @ObservationIgnored private var lastTick: Date?
    @ObservationIgnored private var seenHit: UUID?
    @ObservationIgnored private var skillsBefore: [Skill: Double] = [:]
    @ObservationIgnored private var listRead: [String]?
    @ObservationIgnored private var hasLoggedAll = false
    @ObservationIgnored private var homeReadAt: Date?

    init(store: LiveWorkoutStore, session: any WatchWorkoutKeeping, restAlert: WatchRestAlert? = nil, services: Services) {
        self.store = store
        self.session = session
        self.restAlert = restAlert
        self.services = services
        account = services.scope()
        listRead = store.home?.routines.map(\.routineID)
        skillsBefore = store.reading?.xpBySkill ?? [:]
        seenHit = store.hit?.id
        session.stateChanged = { [weak self] in self?.restAlert?.apply() }
    }

    private var now: Date { services.now() }
    /// A board's photograph is of one moment. Everywhere else the time is the time.
    private var frozen: Date?
    func time(_ date: Date) -> Date { frozen ?? date }
    var workout: LiveWorkout? { store.workout }

    /// Both parts on, as last read for this account, or a workout that is still somebody's.
    var isOffered: Bool {
        store.hasPage || !store.unsent.isEmpty || offersLifts || offersRuns || run?.isBusy == true || run?.live.unsent.isEmpty == false
    }
    var offersLifts: Bool { store.parts[.lift] && store.parts[.watch] }
    var offersRuns: Bool { run != nil && store.parts[.watchRun] }

    /// Whether what is on this page is that account's, and will stay.
    func isOfAccount(_ scope: String) -> Bool { store.hasPage && scope == account || run?.isOfAccount(scope) == true }

    /// Something on this page would be lost to the player if another took its place.
    var isBusy: Bool { store.hasPage || run?.isBusy == true }

    var page: Page {
        if store.finish != nil, strike == nil { return .finish }
        guard let workout = store.workout else { return .routines }
        if let strike { return .strike(strike) }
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
        store.load()
        settle()
        if let workout, workout.finishedAt == nil, session.state == .idle { await takeUpSession(workout) }
        await run?.becameActive()
        await sendKept()
        // The launcher's own cells depend on it, but it need not be asked at every raise of the wrist.
        if homeReadAt.map({ now.timeIntervalSince($0) > 900 }) ?? true { await readHome() }
    }

    func wentAway() {
        store.isAway = true
        run?.wentAway()
    }

    /// Another account, or the same one with another key.
    func connectionChanged() async {
        let before = store.workout?.id, isAnother = services.scope() != account
        account = services.scope()
        store.accountChanged()
        if isAnother {
            shown = nil
            strike = nil
            figures = [:]
            if before != nil { await session.discard() }
            forgetFinish()
            listRead = store.home?.routines.map(\.routineID)
            newRoutines = []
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
        if await session.recover(workoutID: id) { return }
        guard store.workout?.id == workout.id, session.state == .idle else { return }
        await session.start(workoutID: id, at: now)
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

    private var hasWaiting: Bool { store.unsent.contains(where: \.isWaiting) || run?.hasWaiting == true }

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
            await store.read(routineID: card.routineID)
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

    /// The suggested one first, as on the iPhone, and what is new straight beneath it.
    var listed: [TrainRoutineCard] {
        guard let home = store.home else { return [] }
        let first = home.suggested ?? home.routines.first
        let others = home.routines.filter { $0.routineID != first?.routineID }
        return (first.map { [$0] } ?? []) + others.filter { newRoutines.contains($0.routineID) } + others.filter { !newRoutines.contains($0.routineID) }
    }

    var homeWords: String {
        switch store.homeProblem {
        case .notConnected: ConnectionCopy.promptTitle
        case .server: WorkoutLogCopy.serverBusy
        case .noSignal, nil: WorkoutLogCopy.noSignal
        }
    }

    private func noteList() {
        guard store.homeProblem == nil, store.home != nil else { return }
        let ids = listed.map(\.routineID)
        newRoutines.formUnion(RoutineListChange.new(before: listRead, now: ids))
        listRead = ids
    }

    func start(_ routineID: String) async {
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        startProblem = nil
        do { try await store.start(routineID: routineID) } catch {
            startProblem = switch store.problem {
            case .fromANewerApp?: WorkoutLogCopy.updateToFinish(on: "Watch")
            case .couldNotOpen?: WorkoutLogCopy.couldNotOpen(on: "Watch")
            default: homeWords
            }
            return
        }
        guard let workout = store.workout else { return }
        shown = nil
        strike = nil
        figures = [:]
        skillsBefore = store.reading?.xpBySkill ?? [:]
        newRoutines.remove(routineID)
        // On the disk already. Health may ask its question now, and nothing waits for the answer.
        if session.state != .running { await session.start(workoutID: LiveWorkoutStore.sentID(workout), at: workout.startedAt) }
    }

    // MARK: - Moving about

    func open(_ block: LiveWorkout.Block) {
        guard let row = block.rows.first(where: { $0.loggedAt == nil }) ?? block.rows.last else { return }
        // The player asked for the set, so a rest that runs does not cover it.
        restLeft = workout?.rest?.startedAt
        show(.init(block: block.id, row: row.id))
    }

    func showOverview() { shown = nil }

    private func show(_ row: LiveWorkout.RowReference?) {
        shown = row
        lit = .second
        guard let row, workout?.row(row)?.loggedAt == nil else { return }
        pulseAtSet = session.pulse(at: now) ?? pulseAtSet
    }

    /// The set before or after, straight on into the exercise beside it.
    func neighbour(_ way: Int) -> LiveWorkout.RowReference? {
        guard let workout, let shown else { return nil }
        let rows = workout.blocks.flatMap { block in block.rows.map { LiveWorkout.RowReference(block: block.id, row: $0.id) } }
        guard let index = rows.firstIndex(of: shown), rows.indices.contains(index + way) else { return nil }
        return rows[index + way]
    }

    func move(_ way: Int) {
        guard let next = neighbour(way) else { return }
        restLeft = workout?.rest?.startedAt
        show(next)
    }

    // MARK: - The drums

    func kind(_ row: LiveWorkout.RowReference) -> LiftEntryKind {
        guard let workout, let block = workout.block(row.block) else { return .weighted }
        return LiveWorkoutPresentation(workout: workout, reading: nil, road: nil).kind(block)
    }

    func figures(_ row: LiveWorkout.RowReference) -> Figures {
        guard let workout, let set = workout.row(row) else { return Figures(count: 1) }
        if set.loggedAt == nil, let kept = figures[row.row] { return kept }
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

    func turn(by notches: Int) {
        guard let shown, workout?.row(shown)?.loggedAt == nil, page == .set(shown), let drum = drum(lit, shown) else { return }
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

    /// The clock of a run, a row or a ride is going on the set shown.
    var isTiming: Bool { shown != nil && workout?.distanceClock?.row == shown }

    /// The tick. It logs the set shown; a hold and a distance begin with it.
    func tick() {
        guard let workout, let shown, workout.row(shown)?.loggedAt == nil, page == .set(shown) else { return }
        // A second touch of the finger that logged the last one.
        if let lastTick, abs(now.timeIntervalSince(lastTick)) < 1 { return }
        lastTick = now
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

    /// Only the exercise's last logged set can be taken back.
    var canUndo: Bool {
        guard let shown, let block = workout?.block(shown.block) else { return false }
        return block.rows.last { $0.loggedAt != nil }?.id == shown.row
    }

    func undo() {
        guard canUndo, let shown else { return }
        figures[shown.row] = nil
        store.undoLast(in: shown.block)
        lastTick = nil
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
        store.change { $0.removeSet(shown) }
        noteHit()
        show(next)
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
        if hit.gain >= 0.5 {
            let shares = after.map { Strike.Share(skill: $0.key, xp: $0.value - (before[$0.key] ?? 0)) }
                .filter { $0.xp >= 0.5 }.sorted { ($0.xp, $1.skill.rawValue) > ($1.xp, $0.skill.rawValue) }
            strike = Strike(xp: hit.gain, shares: Array(shares.prefix(3)), until: now.addingTimeInterval(Self.strikeSeconds))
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
        follow()
    }

    /// Everything that is over by now. It may be asked at any moment, and late:
    /// the Watch may have slept through it.
    func settle() {
        store.settleHold()
        noteHit()
        if let until = strike?.until, now >= until { strike = nil }
        if let rest = workout?.rest, now >= rest.endsAt {
            if restTapped != rest.startedAt {
                restTapped = rest.startedAt
                if RestTap.isDue(at: now, endsAt: rest.endsAt) { services.haptic(.restOver) }
            }
            if RestRoad.phase(rest, now: now) == .over { restLeft = rest.startedAt }
        }
        if hasLoggedAll, strike == nil, workout?.current == nil {
            hasLoggedAll = false
            Task { await beginFinish() }
        }
        follow()
    }

    private func follow() {
        clock?.cancel()
        let rest = workout?.rest.flatMap { $0.startedAt == restLeft && $0.startedAt == restTapped ? nil : $0 }
        let moments = [strike?.until, rest?.endsAt, rest?.endsAt.addingTimeInterval(RestRoad.secondsReady), workout?.hold?.endsAt]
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
        await store.beginFinish()
    }

    func keepGoing() {
        store.keepGoing()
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
        shown = nil
        strike = nil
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
        guard store.isSaved else { return services.release(id) }
        shown = nil
        await afterAnswer(id)
    }

    func answer(saveBoth: Bool) async {
        guard let finish = store.finish, let id = savedID, !isSaving else { return }
        isSaving = true
        let left = await store.answer(LiveWorkoutStore.sentID(finish.workout), saveBoth: saveBoth)
        isSaving = false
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
    func pose(shown: LiveWorkout.RowReference?, strike: Strike? = nil, result: ProgressionInboxItem? = nil, resultAt: Date? = nil,
              newRoutines: Set<String> = [], refresh: Refresh = .still, pulseAtSet: Int? = nil) {
        (self.shown, self.strike, self.result, self.resultAt) = (shown, strike, result, resultAt)
        (self.newRoutines, self.refresh, self.pulseAtSet) = (newRoutines, refresh, pulseAtSet)
        frozen = now
        clock?.cancel()
    }
    #endif
}
