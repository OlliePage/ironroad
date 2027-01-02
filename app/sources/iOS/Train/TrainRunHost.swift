import IronroadCore
import Observation
import SwiftUI

/// Where a run has got to.
enum RunStage: Equatable {
    case going, paused
    /// Finish has been pressed.
    case finish(RunSaved)

    var isFinish: Bool { if case .finish = self { true } else { false } }
}

/// What records a run, as its pages know it.
@MainActor
protocol RunSource: AnyObject, Observable {
    /// Nil with no run going.
    var stage: RunStage? { get }
    /// What this device was not allowed, one line each, for the page before START.
    func refusals(for kind: WorkoutRecordingKind) -> [String]
    /// Asked for only while there is a run.
    func reading(at now: Date) -> RunReading?
    /// What was paid, where it does not come by the inbox.
    var result: PhoneClaimedResult? { get }
    /// The medal a saved run has won, and whether its climb is still to be played.
    var win: MedalWin? { get }
    var owesClimb: Bool { get }
    func climbStarted()
    var actions: RunActions { get }
    /// The last change is not on the disk, or the disk could not be read.
    var problem: String? { get }
    /// Whether this device can be carried along, to say how far.
    var measures: Bool { get }
    /// Whether it may count the steps of whoever carries it.
    var countsSteps: Bool { get }
    /// What was done of this before, and whoever of it can be raced.
    func runsToRace(_ activity: ActivityType) -> RunsToRace?
    /// What joins a gym machine. Nil where nothing can.
    var machine: MachineSession? { get }
    var race: RaceActions { get }
    /// Whether a heart moves the player on a gym machine that says nothing. False until their highest is known, and where nothing hears a heart.
    var movesByHeart: Bool { get }
    /// Whose heart can be raced there. Nil where none moves the player.
    func heartsToRace(_ kind: WorkoutRecordingKind) -> HeartsToRace?
    /// How a race by heart rate ended, from Finish on.
    var heartEnd: RaceEnd? { get }
    /// Metres on the machine that may be somebody else's, which only the player can say (`LiveRun.unclaimed`).
    var unclaimed: Double? { get }
    func say(isOurs: Bool)
    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], planID: String?) async
    /// The same, and a race by heart rate where nothing says how far.
    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], racing heart: HeartRival, planID: String?) async
    /// The guided list, from its first.
    func startStretches() async
    func answer(_ answer: ActivityAnswer)
    /// Reads the run before this one.
    func readBefore() async
    /// Follows a saved run to its result.
    func settle() async
    var settles: String { get }
    /// Where this run's route is kept on this device, whether there is one yet or not.
    var routeFile: URL? { get }
}

extension RunSource {
    var win: MedalWin? { nil }
    var movesByHeart: Bool { false }
    func heartsToRace(_ kind: WorkoutRecordingKind) -> HeartsToRace? { nil }
    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], racing heart: HeartRival, planID: String?) async {
        await start(aim, against: ghost, medals: medals, planID: planID)
    }
    var heartEnd: RaceEnd? { nil }
    var owesClimb: Bool { false }
    func climbStarted() {}
    var problem: String? { nil }
    var settles: String { "" }
    var routeFile: URL? { nil }
    var measures: Bool { true }
    var countsSteps: Bool { false }
    /// Whether this device by itself can say how far, once it is started.
    func canMeasure(_ kind: WorkoutRecordingKind) -> Bool { kind.isMeasured && measures || kind.countsSteps && countsSteps }
    var race: RaceActions { RaceActions() }
    func runsToRace(_ activity: ActivityType) -> RunsToRace? { nil }
    var machine: MachineSession? { nil }
    func startStretches() async {}
    var unclaimed: Double? { nil }
    func say(isOurs: Bool) {}
    func readBefore() async {}
    func settle() async {}
}

/// What a run shows: its road, its map or its figures alone.
enum RunView: String {
    case road, map, figures

    private static let key = "ironroad.train.run-view"

    /// The one used last. Before there was a map, only whether it was the road was kept.
    static func kept(in defaults: UserDefaults) -> RunView {
        if let view = defaults.string(forKey: key).flatMap(RunView.init(rawValue:)) { return view }
        return defaults.object(forKey: "ironroad.train.run-shows-road") as? Bool == false ? .figures : .road
    }

    func keep(in defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
}

/// What is open of a run: the page before START, and the run itself.
@MainActor @Observable
final class RunDesk {
    /// Nil where nothing can record one. There is then no way in.
    var source: (any RunSource)?
    var aim = RunAim() {
        // One machine takes one app, so it is not kept for anything else.
        didSet { if aim.kind.machine != oldValue.kind.machine { source?.machine?.letGo() } }
    }
    /// Stretch is what is chosen, and not `aim`.
    private(set) var isStretching = false
    private(set) var isSettingUp = false
    /// The page's question or panel is open from the first (contract).
    @ObservationIgnored var isChoosing = false
    /// So is History, in this order.
    @ObservationIgnored var history: RunHistoryList.Order?
    /// So is the list of machines.
    @ObservationIgnored var findsMachine = false
    /// It opens on the one used last.
    var view = RunView.kept(in: .standard) { didSet { view.keep(in: defaults) } }
    /// Where there is no map its choice stays in mind, and the road is shown.
    var showsRoad: Bool {
        get { view != .figures }
        set { view = newValue ? .road : .figures }
    }
    @ObservationIgnored let map = RunMap()
    /// Those to race, by what is done. They are read again at every set-up.
    @ObservationIgnored private var toRace: [ActivityType: RunsToRace] = [:]
    @ObservationIgnored private var heartRides: [WorkoutRecordingKind: HeartsToRace] = [:]
    /// Whose heart RACE IT AGAIN was pressed for, until it is raced or another exercise is set up.
    @ObservationIgnored private var heartAgain: HeartRider?
    /// START was pressed with a machine near and none joined, and the page asks which it is to be (`MachineStartQuestion`).
    private(set) var asksMachine = false
    @ObservationIgnored private var isStarting = false
    /// What was set before has been read. Until then `aim` is nobody's choice, and may not be kept.
    @ObservationIgnored private var hasRead = false
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Today's plan that `aim` was set from. It is that one's for as long as it is the same exercise.
    @ObservationIgnored private var plan: TrainPlannedToday?
    /// RACE IT AGAIN was pressed on the finish. Its page opens as the finish is left.
    private(set) var again: Rematch?
    /// Whether the server lets this player join a machine.
    var offersMachines = false

    var isOpen: Bool { isSettingUp || source?.stage != nil }

    /// The page of one exercise, over everything.
    func setUp(_ kind: WorkoutRecordingKind, plan: TrainPlannedToday? = nil) {
        guard source != nil else { return }
        (toRace, heartRides) = ([:], [:])
        choose(kind, plan: plan)
        isSettingUp = true
    }

    /// The run done at `date` is the one to race, where it can be.
    func race(from date: Date) {
        guard hasGhosts, let runs, let run = runs.runs.first(where: { abs($0.startedAt.timeIntervalSince(date)) < 1 }) else { return }
        runs.pick(run)
    }

    /// The page of one exercise with the run done at `date` chosen to race. A machine may still have to be joined, and then
    /// that one is raced from START on, so it is chosen whether it can be raced yet or not.
    func setUpRace(_ kind: WorkoutRecordingKind, from date: Date) {
        setUp(kind)
        guard let runs, let run = runs.runs.first(where: { abs($0.startedAt.timeIntervalSince(date)) < 1 }) else { return }
        // The newest has a row of its own, and would stand there twice as one from History.
        if runs.offers.contains(where: { $0.row == .lastTime && $0.item?.id == run.id }) { runs.choose(.lastTime) } else { runs.pick(run) }
    }

    /// Whether one of these can be raced here, once its machine is joined where it needs one.
    func canRace(_ kind: WorkoutRecordingKind) -> Bool {
        kind.hasRoad && (source?.canMeasure(kind) == true || offersMachines && kind.machine != nil)
    }

    /// The next one is against the same ghost and as far.
    func raceAgain(_ body: RunBody, against result: RaceResult) {
        let next = Rematch(body, against: result)
        // Who is raced by heart is no run that the list of them has.
        heartAgain = result.heart == nil ? nil : body.heartRider
        if heartAgain == nil { runs(for: body.kind)?.raceAgain(next) }
        again = next
    }

    /// The finish has been left.
    func openAgain() {
        guard let next = again else { return }
        again = nil
        setUp(next.kind)
        if heartAgain != nil { aim.target = next.target }
    }

    /// The same exercise beside the list. Each opens at what was set for it last,
    /// or at what is planned for today. A race to be run again is as far as it was.
    func choose(_ kind: WorkoutRecordingKind, plan: TrainPlannedToday? = nil) {
        openLast()
        (isStretching, asksMachine) = (false, false)
        aim.kind = kind
        self.plan = plan
        let again = runs(for: kind)?.rematch.flatMap { $0.kind == kind ? $0.target : nil }
        if let target = plan?.exercise?.target ?? again { aim.target = target }
    }

    /// Stretch, over everything.
    func setUpStretches() {
        guard source != nil else { return }
        chooseStretches()
        isSettingUp = true
    }

    /// The same beside the list.
    func chooseStretches() {
        openLast()
        (isStretching, asksMachine) = (true, false)
        source?.machine?.letGo()
    }

    /// The exercise that was done last, until another is chosen.
    func openLast() {
        guard !hasRead else { return }
        (aim, hasRead) = (.kept(in: defaults), true)
    }

    /// Only what is drawn on its way can be raced, and only by what measures it: what goes along, or a machine that is joined.
    var hasGhosts: Bool {
        guard runs != nil, aim.kind.hasRoad else { return false }
        if let kind = aim.kind.machine, machine?.isHeld(for: kind) == true { return true }
        return source?.canMeasure(aim.kind) == true
    }
    var runs: RunsToRace? { runs(for: aim.kind) }
    /// Raced by heart rate, where nothing will say how far.
    var hearts: HeartsToRace? { hasGhosts ? nil : hearts(for: aim.kind) }

    private func hearts(for kind: WorkoutRecordingKind) -> HeartsToRace? {
        guard kind.racesHeart else { return nil }
        if let kept = heartRides[kind] { return kept }
        let made = source?.heartsToRace(kind)
        if let heartAgain { made?.raceAgain(heartAgain) }
        heartRides[kind] = made
        return made
    }

    /// Whose heart is raced. Where a distance is expected it is last time's, for an iPhone left on the shelf and a machine that
    /// shares nothing after all, and only where an earlier one of your own was to be raced: a pace has no heart.
    private func heartRival(beside ghost: Ghost?) -> HeartRival? {
        guard hasGhosts, heartAgain == nil else { return hearts(for: aim.kind)?.rival }
        return switch ghost?.kind {
        case .lastTime, .usual, .best, .past: hearts(for: aim.kind)?.rival
        case .setPace, .justAhead, nil: nil
        }
    }

    /// Offered before anything done on a machine, where the server has it switched on.
    var machine: MachineSession? { offersMachines && aim.kind.machine != nil ? source?.machine : nil }

    func runs(for kind: WorkoutRecordingKind) -> RunsToRace? {
        if let kept = toRace[kind.activity] { return kept }
        let made = source?.runsToRace(kind.activity)
        // Taken up after the app was closed, no page before START has said where it is.
        made?.isIndoor = kind.isIndoor
        toRace[kind.activity] = made
        return made
    }

    var hasRoute: Bool { source?.routeFile.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    func updateMap(at now: Date, size: CGSize, scale: CGFloat) async {
        guard let source, let body = source.reading(at: now)?.body else { return }
        let raced = body.race?.race.ghost?.runID
        let past = raced == nil ? nil : runs(for: body.kind)?.runs.first { $0.id == raced }
        await map.update(body, at: now, routeFile: source.routeFile, ghostRun: past, size: size, scale: scale)
    }

    /// Every other second for as long as whoever asks has the map on the screen, with the screen at rest in between.
    func followMap(still: Date?, size: CGSize, scale: CGFloat) async {
        guard size.width > 0, size.height > 0 else { return }
        while !Task.isCancelled {
            let began = ContinuousClock.now
            await updateMap(at: still ?? .now, size: size, scale: scale)
            // A long new route takes longer, and is then drawn less often.
            let next = began + max(Duration.seconds(2), (ContinuousClock.now - began) * 4), now = still ?? Date.now
            guard !Task.isCancelled else { return }
            if let body = source?.reading(at: now)?.body { await map.show(body, at: now, width: size.width, isStill: still != nil) }
            do { try await Task.sleep(until: next, clock: .continuous) } catch { return }
        }
    }

    func close() {
        (isSettingUp, asksMachine, heartAgain) = (false, false, nil)
        source?.machine?.letGo()
    }

    /// START. With a machine near it asks first. With none, or one joined already, it starts.
    func press() {
        guard !isStretching, let machine, let kind = aim.kind.machine, machine.isOneNear else { return start() }
        // It goes on looking for as long as it asks.
        machine.open(for: kind)
        asksMachine = true
    }

    /// Back to the page. One that is being joined goes on being joined.
    func putQuestionAway() {
        asksMachine = false
        machine?.close()
    }

    func start() {
        guard let source, !isStarting else { return }
        (isStarting, asksMachine) = (true, false)
        if !isStretching { aim.keep(in: defaults) }
        Task { await begin(source, watchOffer: nil) }
    }

    func startFromWatch(_ id: UUID) async {
        guard let source = source as? LiveRunSource, !isStarting, !isStretching,
              aim.kind.activity == .rowing, machine?.isJoined == true else { return }
        (isStarting, asksMachine) = (true, false)
        aim.keep(in: defaults)
        await begin(source, watchOffer: id)
    }

    private func begin(_ source: any RunSource, watchOffer: UUID?) async {
        if isStretching {
            await source.startStretches()
        } else {
            let ghost = hasGhosts ? runs?.ghost : nil
            let medals = hasGhosts ? runs?.medalGhosts ?? [] : []
            let planID = plan?.exercise?.kind == aim.kind ? plan?.planID : nil
            if let watchOffer, let live = source as? LiveRunSource {
                await live.startFromWatch(watchOffer, aim: aim, against: ghost, medals: medals, planID: planID)
            } else if let rival = heartRival(beside: ghost) {
                await source.start(aim, against: ghost, medals: medals, racing: rival, planID: planID)
            } else {
                await source.start(aim, against: ghost, medals: medals, planID: planID)
            }
        }
        isStarting = false
        // Where it could not start, the page stays and says why.
        if source.stage != nil {
            runs?.forgetRematch()
            heartAgain = nil
            source.machine?.stopLooking()
            isSettingUp = false
        }
    }

    #if DEBUG
    /// `isAlone` is off for a page beside TRAIN's list.
    func show(_ aim: RunAim, isChoosing: Bool, isAlone: Bool = true) {
        (self.aim, hasRead) = (aim, true)
        self.isChoosing = isChoosing
        isSettingUp = isAlone
    }
    #endif
}

/// A run has the whole window from its set-up to its end, over the tabs and the
/// rail: nothing in the app is opened by mistake with the device in a hand.
struct TrainRunHost: ViewModifier {
    let desk: RunDesk
    let isPad: Bool
    @ObservedObject var inbox: PhoneOutcomeInbox
    let services: WorkoutPourServices
    let client: () -> SkillsAPIClient?
    /// Everything a paid workout changes, read again.
    let refresh: () async -> Void
    let finishClosed: (WorkoutOutcomePayload) -> Void
    let openTrain: () -> Void

    @Environment(LiveRun.self) private var live: LiveRun?
    @Environment(LiveWorkoutStore.self) private var train: LiveWorkoutStore?
    @Environment(\.scenePhase) private var scenePhase

    /// A run in front of the player must not go dark. Held, it may.
    private var staysLit: Bool { desk.source?.stage == .going && scenePhase == .active }

    func body(content: Content) -> some View {
        content
            .overlay {
                if let source = desk.source, desk.isOpen {
                    Group {
                        if let stage = source.stage {
                            page(source, stage)
                        } else if desk.isStretching {
                            StretchPage(refusals: source.refusals(for: .stretching), isPad: isPad, start: desk.start, back: desk.close)
                        } else {
                            ExercisePage(desk: desk, source: source, isPad: isPad)
                        }
                    }
                    .background(IronroadStyle.background.ignoresSafeArea())
                    // It has no way past but an answer. RESUME on the Lock Screen and the Watch still goes on.
                    .overlay {
                        FinishSheet(isOpen: source.unclaimed != nil, width: isPad ? 520 : nil, putAway: {}) {
                            MachineQuestion(metres: source.unclaimed ?? 0, answer: { source.say(isOurs: $0) })
                        }
                    }
                    .overlay(alignment: .top) {
                        if let words = source.problem { TrainNotice(words: words, isPad: isPad) }
                    }
                    // Nothing behind it is touched.
                    .contentShape(Rectangle())
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: desk.isOpen)
            // Its finish leads back to TRAIN, whichever page the run was opened over. One
            // taken up again after the app was closed stands over Home.
            .onChange(of: desk.source?.stage?.isFinish == true) { _, isFinish in
                if !isFinish, desk.source?.stage == nil { openTrain() }
            }
            .task {
                if desk.source == nil, let live, live.canRecord {
                    desk.source = LiveRunSource(live, client: client, inbox: inbox, refresh: refresh, lifts: train)
                }
            }
            // Switched on for each player by the server.
            .onChange(of: train?.home?.parts[.machines] == true, initial: true) { desk.offersMachines = $1 }
            .task(id: desk.source?.stage != nil) { if desk.source?.stage != nil { await desk.source?.readBefore() } }
            .task(id: desk.source?.settles) { await desk.source?.settle() }
            .onChange(of: staysLit) { _, isLit in UIApplication.shared.isIdleTimerDisabled = isLit }
    }

    @ViewBuilder
    private func page(_ source: any RunSource, _ stage: RunStage) -> some View {
        let read: (Date) -> RunReading? = { source.reading(at: $0) }
        if let last = read(.now) {
            // The run can end between two ticks of the clock.
            let read: (Date) -> RunReading = { read($0) ?? last }
            switch stage {
            case .finish(let saved): finish(source, read(.now), saved)
            case .going, .paused:
                if last.heartRace != nil {
                    HeartRaceScreen(read: read, actions: source.actions)
                } else if last.body.stretches != nil {
                    StretchScreen(read: read, isPad: isPad, actions: source.actions)
                } else if last.body.race != nil {
                    TrainRunRacePages(read: read, isPad: isPad, runs: desk.runs(for: last.body.kind),
                                      showsRoad: Binding(get: { desk.showsRoad }, set: { desk.showsRoad = $0 }), actions: source.actions, race: source.race)
                        // The map is of a distance. With none there is no way to it.
                        .environment(last.body.metres == nil ? nil : desk)
                } else if isPad {
                    PadTrainRun(isPaused: stage == .paused, read: read, actions: source.actions)
                } else if stage == .paused {
                    TrainRunPaused(read: read, isPad: false, actions: source.actions)
                } else {
                    TrainRunNumbers(read: read, isPad: false, actions: source.actions)
                }
            }
        }
    }

    private func finish(_ source: any RunSource, _ reading: RunReading, _ saved: RunSaved) -> some View {
        let result = source.result ?? inbox.claimedResult
        var actions = source.actions
        let leave = actions.leave
        actions.leave = {
            let shown = result?.outcome
            // Left before its forge was struck: it is not shown another time.
            if let shown { inbox.finishPour(shown.id, identity: inbox.presentationIdentity) }
            leave()
            if let shown { finishClosed(shown) }
            desk.openAgain()
        }
        let runs = desk.runs(for: reading.body.kind), heart = source.heartEnd.map { RaceFinish($0, of: reading.body, at: reading.now) }
        let race = heart ?? RaceFinish(unjudged: reading.body, at: reading.now) ?? runs?.finish(of: reading.body, at: reading.now)
        return TrainRunFinish(reading: reading, saved: saved, result: result, win: source.win, owesClimb: source.owesClimb,
                              climbStarted: source.climbStarted, race: race,
                              raceAgain: { desk.raceAgain(reading.body, against: $0) }, isPad: isPad, services: services, actions: actions,
                              answer: source.answer, seen: { outcome in
            inbox.finishPour(outcome.id, identity: inbox.presentationIdentity)
        }, asksToDiscard: desk.isChoosing)
        .environment(desk)
        // Who won goes up with the run, and is kept here until the list of runs says it.
        .task(id: saved == .no) { if saved != .no { runs?.keep(raceOf: reading.body, at: reading.now) } }
        .task(id: result?.outcome.id) {
            guard let result else { return }
            await inbox.didRenderCanonical(.init(outcome: result.outcome, identity: inbox.presentationIdentity))
        }
    }
}

/// Something is wrong with what is kept on this device, in the player's words.
private struct TrainNotice: View {
    let words: String
    let isPad: Bool

    var body: some View {
        IronroadStyle.wordsText(words, size: 20)
            .font(IronroadStyle.gameFont(size: 20))
            .foregroundStyle(IronroadStyle.cream)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: isPad ? 620 : .infinity)
            .background {
                let shape = RoundedRectangle(cornerRadius: 8)
                shape.fill(TrainPalette.quiet).overlay { shape.strokeBorder(TrainPalette.quietEdge) }
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("train.run.problem")
    }
}
