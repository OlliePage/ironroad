import Foundation
import IronroadCore
import Observation

/// A run or a walk on the wrist: what is set before START, which page shows,
/// what the crown turns, and the taps as you and the ghost go past each other. The run itself,
/// its race, what is kept on the disk and the sending are the iPhone's own
/// (`LiveRun`).
@MainActor @Observable
final class WatchRun {
    @MainActor struct Services {
        var now: () -> Date = Date.init
        var sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        var client: () -> SkillsAPIClient? = { nil }
        var defaults = UserDefaults.standard
        /// Where past runs are kept for a START with no signal.
        var racesFolder: URL?
        var haptic: (WatchOutcomeHaptic) -> Void = { _ in }
        var find: (_ workoutID: String) async -> ProgressionInboxItem? = { _ in nil }
        var markSeen: (ProgressionInboxItem) -> Void = { _ in }
        /// "Same activity?" goes the way any other answer from this Watch goes.
        var answer: (_ recordID: String, ActivityAnswer) -> Void = { _, _ in }
        /// Why this Watch cannot send just now, if that is not for want of signal.
        var obstacle: () -> WatchNotSent? = { nil }
        /// What was written down about the workouts here goes to the iPhone, if it is new.
        var sendRecord: () -> Void = {}
        /// A lift is in hand, which writes to the same record.
        var isLifting: () -> Bool = { false }
        /// Without Health nothing measures a run here.
        var healthIsOff: () -> Bool = { false }
        /// The medals that run along, by the switches last set on the iPhone.
        var medals: (ActivityType) -> Set<Medal> = { _ in [] }
    }

    enum Page: Equatable { case setUp, going, paused, finish }
    /// What the crown turns before START: how far or how long, or the pace of a ghost.
    enum Drum: Equatable { case target, pace }

    static let resultTries = 8, resultWait = Duration.seconds(20)
    /// A step of the finish's drum, and as far as it goes.
    static let typedStep = 100.0, furthestTyped = 100_000.0

    let live: LiveRun
    let session: any WatchWorkoutKeeping
    /// What is being set before START. Nil when that page is shut.
    private(set) var aim: RunAim?
    /// Today's plan that it was opened from.
    @ObservationIgnored private var planID: String?
    /// The list under "Run with" is open.
    var isChoosing = false
    private(set) var lit = Drum.target
    private(set) var isStarting = false
    private(set) var startProblem: String?
    /// The page with the figures, under the road.
    var showsNumbers = false
    /// A touch on the road brings up PAUSE for a moment.
    var showsPause = false
    var isAskingToDiscard = false
    private(set) var isSaving = false
    /// Nil until the player has touched the one or the other.
    private var choosesTime: Bool?
    private(set) var result: ProgressionInboxItem?
    private(set) var resultAt: Date?
    private(set) var hasWaited = false
    /// The XP has landed, and what it forged is shown next.
    var hasPoured = false
    /// Done was pressed before any XP came, with a medal still to be shown.
    private var isLeaving = false
    private(set) var question: ActivityQuestionPayload?
    /// RACE IT AGAIN was pressed. Its page opens as the finish is left.
    private var again: Rematch?
    /// When the crown last moved the ghost, which slides to its new place.
    private(set) var turnedAt: Date?

    @ObservationIgnored private let services: Services
    /// The notice for the end of the time set, which only a Watch that is asleep by then needs.
    @ObservationIgnored private let timeAlert: WatchRestAlert?
    @ObservationIgnored private var tap = OvertakeTap()
    @ObservationIgnored private var races: [ActivityType: RunsToRace] = [:]
    @ObservationIgnored private var isSettling = false
    @ObservationIgnored private var player: String
    private var frozen: Date?

    init(_ services: Services, session: any WatchWorkoutKeeping, live: LiveRun.Services) {
        self.services = services
        self.session = session
        final class Bell { var ring: @MainActor () -> Void = {} }
        let bell = Bell()
        var live = live
        live.ticked = { bell.ring() }
        live.timeIsUp = { services.haptic(.restOver) }
        timeAlert = live.timeAlert as? WatchRestAlert
        self.live = LiveRun(live)
        player = live.scope()
        bell.ring = { [weak self] in self?.ticked() }
        session.pauseAsked = { [weak self] in self?.bothButtons() }
    }

    /// Apple's session has begun, or is lost, and with it whether this Watch stays awake.
    func sessionChanged() { timeAlert?.apply() }

    private var now: Date { services.now() }
    /// A board's photograph is of one moment. Everywhere else the time is the time.
    func time(_ date: Date) -> Date { frozen ?? date }
    var isPosed: Bool { frozen != nil }

    var page: Page? {
        if live.ending != nil || live.isFinishing { return .finish }
        if let body = live.body { return body.clock.isPaused ? .paused : .going }
        return aim == nil ? nil : .setUp
    }

    /// Something on this page would be lost to the player if another took its place.
    var isBusy: Bool { live.hasPage }
    func isOfAccount(_ scope: String) -> Bool { live.hasPage && live.player == scope }

    /// What its pages are drawn from.
    func reading(at now: Date) -> RunReading? {
        guard let body = live.ending ?? live.body else { return nil }
        // Saved, the run in hand is gone and its preview with it.
        let answer = body.finishPressedAt == nil ? live.preview : RunPreview.read(body, at: now)
        var worth: RunWorth?
        if case .figures(let figures) = answer {
            worth = RunWorth(total: figures.total, bySkill: figures.bySkill, next: figures.nextLevel.map { .init(level: $0.level, metres: $0.metresAway) })
        }
        return RunReading(body: body, now: now, signal: live.signal, heart: live.heart, heartZone: live.heartZone, worth: worth,
                          before: ExercisePageCopy.own(body.kind, in: runsToRace(body.activity).runs).first { $0.startedAt < body.clock.startedAt },
                          isTooFast: answer == .checkDistance)
    }

    // MARK: - Who there is to race

    func runsToRace(_ activity: ActivityType) -> RunsToRace {
        if let kept = races[activity] { return kept }
        var asks = RunsToRace.Services(client: services.client, scope: { [live] in live.player }, defaults: services.defaults, now: services.now)
        asks.stillToSend = { [live] in live.stillToSend }
        if let folder = services.racesFolder { asks.directory = folder }
        let made = RunsToRace(activity: activity, target: .none, services: asks)
        races[activity] = made
        return made
    }

    /// Whoever is chosen, a run that is to be raced again among them.
    func chosenOffer(_ activity: ActivityType) -> GhostOffer? {
        let races = runsToRace(activity)
        return races.offers.first { $0.row == races.chosen }
    }

    /// Any past run is picked on the iPhone, where there is room for the list.
    func offers(_ activity: ActivityType) -> [GhostOffer] { runsToRace(activity).offers.filter { $0.row != .history } }

    /// Read while there is signal, for a run that starts where there is none.
    func readRuns() async {
        for activity in [ActivityType.running, .walking] { await runsToRace(activity).refresh() }
    }

    // MARK: - Before START

    private func place(_ what: String, _ activity: ActivityType) -> String { "ironroad.watch.run.\(what).\(activity.rawValue)" }

    /// As it was last time, or as it is planned for today.
    func open(_ activity: ActivityType, plan: TrainPlannedToday? = nil) {
        planID = plan?.planID
        let planned = plan?.exercise
        var aim = RunAim.kept(in: services.defaults)
        let races = runsToRace(activity), again = races.rematch
        aim.kind = planned?.kind ?? again?.kind ?? .init(activity: activity, isIndoor: services.defaults.bool(forKey: place("indoors", activity)))
        if let target = planned?.target ?? again?.target { aim.target = target }
        self.aim = aim
        (isChoosing, startProblem) = (false, nil)
        (races.target, races.isIndoor) = (aim.target, aim.kind.isIndoor)
        // Whoever is to be raced again is chosen already.
        if again == nil, let kept = services.defaults.string(forKey: place("with", activity)), let offer = offers(activity).first(where: { "\($0.row)" == kept }) {
            races.choose(offer.row)
        }
        lightFirst()
    }

    func close() { (aim, isChoosing) = (nil, false) }

    func setIndoors(_ isIndoor: Bool) {
        guard let kind = aim?.kind else { return }
        aim?.kind = .init(activity: kind.activity, isIndoor: isIndoor)
        aimed()
    }

    /// From a distance to a time, to no target, and round again.
    func changeTarget() {
        guard let choice = aim?.choice else { return }
        let next: RunAim.Choice = switch choice {
        case .distance: .time
        case .time: .none
        case .none: .distance
        }
        aim?.choice = next
        aimed()
        lightFirst()
    }

    /// The target, or with none the pace that was set.
    private func lightFirst() {
        guard let aim else { return }
        lit = aim.drum == nil && runsToRace(aim.kind.activity).chosen == .setPace ? .pace : .target
    }

    func light(_ drum: Drum) {
        if drum == .pace, aim.map({ runsToRace($0.kind.activity).chosen != .setPace }) ?? true || lit == .pace { isChoosing = true } else { lit = drum }
    }

    func choose(_ row: GhostOffer.Row) {
        guard let aim else { return }
        runsToRace(aim.kind.activity).choose(row)
        services.defaults.set("\(row)", forKey: place("with", aim.kind.activity))
        isChoosing = false
        // Its pace is the next thing to turn.
        lit = row == .setPace ? .pace : .target
    }

    /// The crown on the page before START. A notch upwards goes further, longer or faster.
    func turnAim(by notches: Int) {
        guard let kind = aim?.kind, !isChoosing else { return }
        switch lit {
        case .target:
            aim?.step(notches)
            aimed()
        case .pace:
            let races = runsToRace(kind.activity)
            for _ in 0..<abs(notches) { races.pace = PaceUnit.perKilometre.stepped(races.pace, isFaster: notches > 0) }
        }
    }

    private func aimed() {
        guard let aim else { return }
        aim.keep(in: services.defaults)
        services.defaults.set(aim.kind.isIndoor, forKey: place("indoors", aim.kind.activity))
        let races = runsToRace(aim.kind.activity)
        (races.target, races.isIndoor) = (aim.target, aim.kind.isIndoor)
    }

    var healthIsOff: Bool { services.healthIsOff() }

    func start() async {
        guard let aim, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        startProblem = nil
        (showsNumbers, showsPause, turnedAt) = (false, false, nil)
        forgetFinish()
        let races = runsToRace(aim.kind.activity), medals = races.medalGhosts(services.medals(aim.kind.activity))
        guard await live.start(aim.kind, target: aim.target, against: races.ghost, medals: medals, planID: planID) else {
            startProblem = live.problem == .couldNotOpen ? WorkoutLogCopy.couldNotOpen(on: "Watch") : nil
            return
        }
        races.forgetRematch()
        close()
    }

    // MARK: - On the way

    /// Once a second, and at every reading.
    private func ticked() {
        if let turn = tap.due(live.body, at: now) { services.haptic(turn == .youPassed ? .overtake : .overtaken) }
    }

    /// Both side buttons together, which is Apple's own sign for a pause.
    private func bothButtons() {
        switch page {
        case .going: live.pause()
        case .paused: resume()
        default: break
        }
    }

    func resume() {
        turnedAt = nil
        live.resume()
    }

    /// The pace on the drum, in seconds for a kilometre: the ghost's, or yours
    /// with nobody there. Nil where nobody can be raced.
    var ghostPace: Double? {
        guard let body = live.body, let race = body.race, race.isMeasured else { return nil }
        if let ghost = race.race.ghost { return ghost.secondsPerKilometre }
        let average = body.metres.flatMap { $0 >= 50 ? body.clock.activeSeconds(at: now) / $0 * 1_000 : nil }
        return body.pace.pace ?? average ?? 1_000 / race.kit.usualSpeed
    }

    /// The crown while paused: up is faster. It stops at every five seconds and
    /// at the pace of the ghost you were running with, who then has his own place again.
    func turnGhost(by notches: Int) {
        guard page == .paused, notches != 0 else { return }
        for _ in 0..<abs(notches) {
            guard let pace = ghostPace, let race = live.body?.race else { return }
            let used = race.race.used, own = used?.secondsPerKilometre.rounded()
            let next = race.kit.pace.stepped(pace, isFaster: notches > 0, stoppingAt: own)
            guard next != pace.rounded() else { return }
            if let used, next == own { live.race(used) } else { live.race(.pace(next, kit: race.kit)) }
        }
        turnedAt = now
    }

    /// The road is still while you are, but for the ghost on its way to a new place.
    func isSliding(at now: Date) -> Bool { turnedAt.map { now.timeIntervalSince($0) < RaceState.slideSeconds + 0.15 } ?? false }

    // MARK: - The finish

    func finish() async {
        await live.finish()
        await readBefore()
    }

    /// The drum opens at the distance that was set.
    private func suggest() {
        if live.asksHowFar, live.body?.hasDistance == false, let planned = live.body?.plannedMetres { live.type(metres: planned) }
    }

    private func readBefore() async {
        suggest()
        guard let activity = live.body?.activity else { return }
        if runsToRace(activity).runs.isEmpty { await runsToRace(activity).refresh() }
    }

    /// Whether the finish's drum turns how long it was. Where it can also turn how far, a touch on the other changes it, and it
    /// opens at the one that pays: the time of a ride indoors, and the distance of everything else.
    var turnsTime: Bool { live.asksHowLong && (!live.asksHowFar || (choosesTime ?? (live.body?.isPaidByPower == true))) }
    func choose(time: Bool) { choosesTime = time }

    /// How long it was, in minutes, where it was left going.
    var minutesDrum: CrownDrum {
        CrownDrum(value: live.body.map { ($0.clock.activeSeconds(at: $0.end(at: now)) / 60).rounded() } ?? 1, step: 1,
                  range: 1...max(1, ((live.body?.longestActiveSeconds ?? 60) / 60).rounded(.down)))
    }

    /// How far it was, where nothing measured it to the end: tenths of a kilometre.
    var typedDrum: CrownDrum { CrownDrum(value: live.body?.distance ?? 0, step: Self.typedStep, range: 0...Self.furthestTyped) }

    func turnTyped(by notches: Int) {
        guard !isAskingToDiscard else { return }
        if turnsTime { return live.type(seconds: minutesDrum.turned(by: notches).value * 60) }
        guard live.asksHowFar else { return }
        live.type(metres: typedDrum.turned(by: notches).value)
    }

    func keepGoing() {
        (isAskingToDiscard, choosesTime) = (false, nil)
        live.keepGoing()
    }

    func discard() async {
        (isAskingToDiscard, choosesTime) = (false, nil)
        await live.discard()
        sendRecord()
    }

    /// By the rule that lights the button: with no distance it waits for one, as on the iPhone.
    func save() async {
        guard !isSaving, live.isFinishing, let reading = self.reading(at: now), RunFinish(reading).canSave else { return }
        isSaving = true
        forgetFinish()
        // It goes up with the run, and is kept here until the list of runs says it.
        runsToRace(reading.body.activity).keep(raceOf: reading.body, at: reading.now)
        await live.save()
        isSaving = false
        sendRecord()
        await settle()
    }

    /// Finds what the server made of the run just saved. It may be asked at any time.
    private func settle() async {
        guard !isSettling, result == nil, question == nil else { return }
        isSettling = true
        defer { isSettling = false }
        switch live.saved {
        case .accepted(let id): await awaitResult(id)
        case .asked(let receipt):
            let asked = await services.client()?.question(about: receipt)
            guard live.saved == .asked(receipt) else { return }
            question = asked
            hasWaited = true
        default: break
        }
    }

    private func awaitResult(_ id: String) async {
        func isStill() -> Bool { live.saved == .accepted(activityID: id) }
        let wait = Task { [services] in
            do { try await services.sleep(Self.resultWait) } catch { return }
            if isStill() { hasWaited = true }
        }
        defer { if result != nil { wait.cancel() } }
        for _ in 0..<Self.resultTries where isStill() && result == nil {
            if let found = await services.find(id), isStill(), let outcome = found.workoutOutcome {
                (result, resultAt) = (found, now)
                services.markSeen(found)
                return services.haptic(WatchOutcomeFeedback.haptic(for: .outcome(outcome)))
            }
            do { try await services.sleep(.seconds(5)) } catch { return }
        }
    }

    func answer(_ answer: ActivityAnswer) {
        guard let question else { return }
        // Its XP comes as any other does, and the entry asks again if this is not heard.
        services.answer(question.recordID, answer)
        leave()
    }

    // What a saved run shows, one after another: the winner of its race, its XP, its medal, its Kinetics. Each says whether anything comes after it.

    /// How the race of the run just saved ended. Nil before Save.
    var raceFinish: RaceFinish? { live.ending.map { runsToRace($0.activity).finish(of: $0, at: now) } }

    /// The winner's page, for as long as it is due.
    var racePage: RaceFinish.Page? { live.owesRace ? raceFinish?.pageOfItsOwn : nil }

    func partyIsAt(_ cue: GhostParty.Cue, of end: RaceEnd) {
        services.haptic(cue == .pass ? .overtake : end.moment == .ghostWins ? .ghostWins : .record)
    }

    func raceIsSeen() {
        live.raceSeen()
        // The XP may have come meanwhile, and is counted out from now.
        if result != nil { resultAt = now }
    }

    /// The next one is against the same ghost and as far.
    func raceAgain(_ against: RaceResult) {
        if let body = live.ending {
            let next = Rematch(body, against: against)
            runsToRace(body.activity).raceAgain(next)
            again = next
        }
        raceIsSeen()
    }

    var kinetics: KineticCard? { KineticCard(result?.workoutOutcome?.kinetics, isForged: true) }

    /// The medal this run has won, for as long as its page is due.
    var wonMedal: MedalWin? { live.owesClimb && (hasPoured || isLeaving) ? live.win : nil }

    /// The XP has been counted out.
    func poured() -> Bool {
        hasPoured = live.owesClimb || kinetics != nil
        return hasPoured
    }

    /// Done, with the XP still on its way. A medal is not left unseen.
    func pressedDone() -> Bool {
        isLeaving = live.owesClimb
        return isLeaving
    }

    /// The medal's page is up, and is felt as any record is.
    func medalIsUp() { services.haptic(.record) }

    /// It has been up, and does not come again.
    func medalIsDone() -> Bool {
        live.climbStarted()
        if hasPoured { return kinetics != nil }
        // The XP may have come meanwhile, and is counted out from now.
        resultAt = result == nil ? nil : now
        return result != nil
    }

    /// Done, or any other way out of a finish that is saved.
    func leave() {
        live.leaveFinish()
        forgetFinish()
        guard let next = again else { return }
        again = nil
        open(next.kind.activity)
    }

    private func forgetFinish() {
        (result, resultAt, hasWaited, question, hasPoured, isLeaving) = (nil, nil, false, nil, false, false)
        choosesTime = nil
    }

    // MARK: - The app comes and goes

    func becameActive() async {
        live.went(away: false)
        await load()
    }

    func load() async {
        await live.load()
        if live.isFinishing { await readBefore() }
        sendRecord()
    }

    /// Not during a workout: its record grows with each set, and each time the wrist comes up.
    func sendRecord() { if live.body == nil, !services.isLifting() { services.sendRecord() } }

    func wentAway() { live.went(away: true) }

    func accountChanged() async {
        let isAnother = live.player != player, wasGoing = live.body != nil
        player = live.player
        if isAnother {
            races = [:]
            close()
            forgetFinish()
        }
        await live.accountChanged()
        // The run stays on the disk for its owner. Its session cannot go on under another's name.
        if isAnother, wasGoing, live.body == nil { await session.discard() }
    }

    func send() async {
        await live.sendUnsent()
        // What became of a run that waited is in it now.
        sendRecord()
        // One that waited on its finish may just have gone.
        Task { await settle() }
    }

    var waitingWords: String { services.obstacle().map { WatchActionCopy.message(for: $0, isRetry: false) } ?? WorkoutLogCopy.sendsWithSignal }

    /// Saved, and with the server's answer still to come.
    var hasWaiting: Bool { live.unsent.contains { $0.setAsideReason == nil } }

    #if DEBUG
    /// For a board's photograph.
    func pose(at date: Date, result: ProgressionInboxItem? = nil, resultAt: Date? = nil) {
        frozen = date
        if let result { (self.result, self.resultAt) = (result, resultAt) }
    }
    #endif
}
