import Foundation
import IronroadCore
import Observation

/// A run, a walk, a row or a ride being recorded, and what has just become of it. It has no
/// screen: the page, the Lock Screen and the Watch all read this one. It is on
/// the disk at START, every ten seconds and at every press, before Apple or the
/// server is asked for anything, so the app can be closed at any moment.
@MainActor @Observable
final class LiveRun {
    @MainActor struct Services {
        /// Nil while no server is connected.
        var client: () -> SkillsAPIClient?
        /// `ConnectionSettings.accountScope`: whose run this is.
        var scope: () -> String
        var now: () -> Date = Date.init
        var newRunID: () -> UUID = UUID.init
        /// Whether this device and this build can record at all.
        var canRecord = true
        var defaults = UserDefaults.standard
        var files = LiveWorkoutFiles()
        /// Where every heart-rate reading of a workout is kept to race it later. Nil on a device that keeps none.
        var hearts: HeartTraceFiles?
        /// The heart of an older ride that only Apple Health has. It is asked for again after a closed app, and kept nowhere.
        var olderHeart: (_ healthID: UUID) async -> HeartTrace? = { _ in nil }
        /// Those of them that can be raced, for the page before START.
        var olderRides: () async -> [HealthRide] = { [] }
        var recorder: any WorkoutRecorder
        /// What measures this sort of run here. Nil when nothing does, and the distance is typed at the end.
        var distance: (_ kind: WorkoutRecordingKind, _ routeFile: URL) -> (any RaceDistanceSource)? = { _, _ in nil }
        /// Asks for the machine that a run was joined to before the app was closed. `distance` then gives it.
        var rejoin: (SavedMachine, MachineKind) -> Void = { _, _ in }
        var heart: () -> (any HeartRateSource)? = { nil }
        /// Nil until a highest heart rate is known, and then there are no zones.
        var heartReference: () -> CardioXP.HeartRateReference? = { nil }
        /// Asks for what the first run needs, before its clock starts.
        var prepare: (_ kind: WorkoutRecordingKind) async -> Void = { _ in }
        /// Says that the time set is up where the app is away or closed by then.
        var timeAlert: (any RestAlerting)?
        /// Asks to be allowed to, before a run that has a time and before no other.
        var askForAlerts: () async -> Void = {}
        /// The time is up and the app is here, so it says so itself.
        var timeIsUp: () -> Void = {}
        /// You or the ghost has gone past the other. The Watch has taps of its own.
        var passed: (GhostTurn) -> Void = { _ in }
        /// The result with this ID belongs to the finish on screen, and no
        /// longer does.
        var claim: (_ activityID: String) -> Void = { _ in }
        var release: (_ activityID: String) -> Void = { _ in }
        var recorded = RecordedRuns.shared
        var trial: TrialRecordFile?
        /// Once a second and at every reading, with the run brought up to date.
        var ticked: () -> Void = {}
        /// How long Apple Health is given, at START and at the end.
        var healthWait: Duration = .seconds(10)
        /// False in a test, which moves the time on itself (`tick`).
        var followsTime = true
    }

    /// What has become of a run that was saved.
    enum Saved: Equatable, Sendable {
        /// On its way to Health and the server.
        case sending
        /// "XP waiting". It goes by itself.
        case waitingForSignal
        /// The server has it. The result with this ID pays it.
        case accepted(activityID: String)
        /// "Same activity?" It is not paid until the player says.
        case asked(HealthActivityReceiptPayload)
        /// The server will never take it: one of `RunSender`'s reasons.
        case setAside(String)
    }

    enum Problem: Equatable {
        /// The last change is on screen and not on the disk. The next one takes it along.
        case couldNotWrite
        case couldNotOpen
    }

    /// The run in hand, from START to Save. Nil when there is none.
    private(set) var body: RunBody?
    /// The run just saved, for its page alone, until `leaveFinish`.
    private(set) var ending: RunBody?
    private(set) var saved: Saved?
    /// The medal the run just saved has won, and whether its climb is still to
    /// be played: once, however often its finish is drawn.
    private(set) var win: MedalWin?
    private(set) var owesClimb = false
    /// How its race ended is still to be shown, in the same way. That needs no answer from anybody.
    private(set) var owesRace = false
    /// Nil when nothing measures this run: then there is a clock and no distance.
    private(set) var signal: DistanceReading.Signal?
    /// What was measuring it before the player said how far it was, for Keep going.
    private var measuredBy: ActivityDistanceSource?
    /// The last one from the Watch, a strap or earphones.
    private var worn: HeartRateReading?
    /// The last one. Show it only while it `isFresh`. A machine's own is for when nothing else gives one.
    var heart: HeartRateReading? {
        if let worn, worn.isFresh(at: now) { return worn }
        return distance?.beats ?? worn
    }
    /// What the player's heart makes of it, beside the run and no part of it (`HeartRace`). It may have nobody to race.
    private var heartRace: HeartRace?
    /// The same where it is what moves the player: nothing says how far this one goes.
    var racingHeart: HeartRace? { distance == nil || signal == .notShared || signal == .refused ? heartRace : nil }
    /// How that ended, from Finish until the finish is left. Nil where it was no race.
    var heartResult: RaceResult? {
        if ending != nil { return endedHeart }
        guard let body, isFinishing else { return nil }
        return racingHeart?.result(body.clock, until: body.end(at: now), plannedSeconds: body.plannedSeconds)
    }
    private var endedHeart: RaceResult?
    /// The rides on this device whose heart can be raced. Nil where none is kept.
    var heartRides: HeartTraceFiles? { services.hearts }
    func olderRides() async -> [HealthRide] { await services.olderRides() }
    /// Strokes a minute, from a machine that says.
    var cadence: Double? { distance?.cadence }
    /// What it pays so far, or the true figure once Finish is pressed.
    private(set) var preview = RunPreview.Answer.noDistance
    /// Runs that are saved and not with the server yet, the oldest first.
    private(set) var unsent: [RunBody] = []
    private(set) var problem: Problem?

    /// Whether Health is recording it. The run goes on without.
    var health: WorkoutRecorderState { services.recorder.state }
    var isFinishing: Bool { body?.finishPressedAt != nil }
    var hasPage: Bool { body != nil || ending != nil }
    var now: Date { services.now() }
    var canRecord: Bool { services.canRecord }
    /// Whose runs these are.
    var player: String { services.scope() }
    /// When the runs began that the server's list cannot have yet: those still
    /// to be sent, and the one at its finish. One that the server refused is in
    /// nobody's Log and in nobody's score. Nil while the disk cannot be read.
    var stillToSend: [Date]? {
        guard let kept = try? services.files.unsentRuns(scope: scope) else { return nil }
        let waiting = kept.map(\.body).filter { Self.isWaiting($0) && $0.setAsideReason == nil }
        return (waiting + [ending, body].compactMap { $0 }).map(\.clock.startedAt)
    }
    /// The route of the run in hand or just saved, while this device keeps one.
    var routeFile: URL? { (ending ?? body).map { services.files.routeFile($0.runID, scope: scope) } }
    /// What was written down about the runs recorded here, to send for a fault.
    var trialRecord: URL? { services.trial?.toShare }

    /// Called as it goes on, once a second and at every turn, for the panel on
    /// the Lock Screen. That shows it too, and no screen need be up.
    @ObservationIgnored var moved: ((RunPanelPacing.Moment) -> Void)?
    /// Whether the disk has been read. Until then nobody can say that there is no run.
    @ObservationIgnored private(set) var hasLooked = false

    @ObservationIgnored private let services: Services
    @ObservationIgnored private var sender: RunSender!
    @ObservationIgnored private var scope: String
    @ObservationIgnored private(set) var revision = 0
    @ObservationIgnored private var isStarting = false
    /// START's wait for Health, which ends with the run.
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var distance: (any RaceDistanceSource)?
    @ObservationIgnored private var listening: [Task<Void, Never>] = []
    /// Active time when it was last written.
    @ObservationIgnored private var writtenAt = 0.0
    @ObservationIgnored private var lastDistanceAt: Date?
    @ObservationIgnored private var lastWristCommand: Date?
    @ObservationIgnored private var invitation: Task<Void, Never>?
    #if os(iOS)
    private(set) var offeredRow: BesideState?
    @ObservationIgnored private var startOfferedRow: ((UUID) async -> Void)?
    #endif
    @ObservationIgnored private var claimed: String?
    /// The last time it was asked, so that each new doubt is dated once.
    @ObservationIgnored private var wasInDoubt = false

    init(_ services: Services) {
        self.services = services
        scope = services.scope()
        sender = RunSender(.init(
            client: services.client, scope: services.scope, now: services.now, files: services.files, recorder: services.recorder,
            healthWait: services.healthWait, willSend: { [weak self] in self?.willSend($0, $1) }, received: { [weak self] in self?.received($0, $1) },
            changed: { [weak self] in self?.readUnsent() }, trial: services.trial))
    }

    // MARK: - On this device

    /// Takes up what is on the disk. A run in hand stays as it is, so this can
    /// be asked again at any time.
    func load() async {
        defer {
            hasLooked = true
            moved?(.turned)
        }
        guard services.canRecord, !isStarting else { return }
        readUnsent()
        guard body == nil else {
            if problem == .couldNotWrite { write() }
            return
        }
        do {
            guard case .run(let draft)? = try services.files.readDraft(scope: scope) else { return }
            guard !(try services.files.unsentRuns(scope: scope)).contains(where: { $0.body.runID == draft.body.runID }) else {
                // The app closed after it was saved and before this was removed.
                return try services.files.removeDraft(scope: scope)
            }
            revision = draft.revision
            body = draft.body
            body?.requiresRivalMeeting = true
            problem = nil
            note(.session(.takenUpAgain), at: now)
            await takeUpAgain()
        } catch {
            problem = .couldNotOpen
        }
    }

    /// The clock goes on by the dates. The seconds with the app closed join the
    /// last heart zone, and the distance the straight line to the next reading.
    private func takeUpAgain() async {
        guard let taken = body else { return }
        guard taken.finishPressedAt == nil else {
            showPreview()
            await takeUpHeart(taken)
            // Its session waits for Save, if Apple kept it.
            return await recover()
        }
        // Heard before Health is, because a run is measured without Health.
        listenAgain(taken)
        tick()
        setTimeAlert()
        // What was walked about in a pause is no part of it.
        distance?.tookUp(from: taken.clock.isPaused ? now : taken.measuredUntil)
        await distance?.start(from: taken.metres ?? 0, at: now)
        if taken.clock.isPaused, distance?.isInDoubt != true { distance?.pause(at: now) }
        await takeUpHeart(taken)
        await recover()
        if body?.figures == nil { await readFigures() }
    }

    /// What moves the player by heart, made again from the readings. So is the one they race. A race that cannot be is over, nobody
    /// won it, and their own heart goes on moving them.
    private func takeUpHeart(_ taken: RunBody) async {
        guard taken.metres == nil, let hearts = services.hearts else { return }
        let asked = scope, rider = taken.heartRider
        let trace = switch rider?.place {
        case .kept(let runID): hearts.trace(ofRun: runID, scope: asked)
        case .health(let id): await services.olderHeart(id)
        case nil: HeartTrace?.none
        }
        guard asked == scope, let now = body, now.runID == taken.runID, now.metres == nil, now.heartRider == rider, heartRace == nil else { return }
        let rival = rider.flatMap { rider in trace.map { HeartRival(rider: rider, trace: $0) } }
        guard var race = self.race(with: rival, now.kind, now.plannedSeconds) else { return leaveHeartRace() }
        if race.rider != rider {
            body?.heartRider = nil
            write()
        }
        race.take(hearts.readings(of: now.runID, scope: asked))
        race.move(now.clock, at: now.end(at: self.now))
        heartRace = race
    }

    /// With nobody, or somebody who cannot be raced, it is the player alone.
    private func race(with rival: HeartRival?, _ kind: WorkoutRecordingKind, _ plannedSeconds: Double?) -> HeartRace? {
        guard kind.racesHeart, services.hearts != nil, let reference = services.heartReference() else { return nil }
        let constants = ScoringVersion.current.cardio
        return rival.flatMap { HeartRace(against: $0, reference: reference, constants: constants, activity: kind.activity, plannedSeconds: plannedSeconds) }
            ?? HeartRace(alone: kind.activity, reference: reference, constants: constants)
    }

    /// A heart that is first heard after a minute is too late for a race, and moves the player all the same.
    private func moveByHeart() {
        guard let body, body.metres == nil, body.heartRider == nil, var race = self.race(with: nil, body.kind, nil) else { return }
        race.take(services.hearts?.readings(of: body.runID, scope: scope) ?? [])
        heartRace = race
    }

    /// The iPhone has counted no step in five minutes, which is as long as a race by heart takes to count. From here it is by
    /// heart to the end: a few steps to the door with the iPhone in hand are no measure of it.
    private func stayByHeart(at now: Date) {
        guard signal == .refused, let body, body.metres == nil, heartRace?.isHeard == true,
              body.clock.raceSeconds(at: now) >= HeartTrace.leastSeconds else { return }
        distance?.stop()
        (distance, signal) = (nil, nil)
        goWithout()
    }

    /// It is an ordinary workout from here on: how far it goes is known after all, or no heart was heard.
    private func leaveHeartRace() {
        guard heartRace != nil || body?.heartRider != nil else { return }
        heartRace = nil
        body?.heartRider = nil
        write()
    }

    /// Whoever has gone past the other, where it is the race.
    @discardableResult
    private func moveHeart(at now: Date) -> GhostTurn? {
        guard let clock = body?.clock, var race = heartRace else { return nil }
        guard !race.isOff(at: clock.raceSeconds(at: now)) else {
            leaveHeartRace()
            return nil
        }
        let before = race.state
        race.move(clock, at: now)
        heartRace = race
        return racingHeart == nil ? nil : race.state.turn(since: before)
    }

    private func recover() async {
        let recorder = services.recorder
        await giveHealthTime { _ = await recorder.recover() }
    }

    /// Nothing here waits longer for Health than this. What it does later it does for the workout it was asked about, and by
    /// then that one may be over and another going.
    private func giveHealthTime(_ work: @escaping @MainActor () async -> Void) async {
        _ = await RunSender.first(within: services.healthWait, work)
    }

    /// Written down about the run in hand.
    private func note(_ event: TrialEvent, at: Date) {
        guard let body else { return }
        services.trial?.add(event, at: at, of: body.clock.startedAt)
    }

    private func readUnsent() { unsent = ((try? services.files.unsentRuns(scope: scope)) ?? []).map(\.body).filter(Self.isWaiting) }

    /// Its track and its diary may still be on their way, and that is nobody's concern.
    private static func isWaiting(_ body: RunBody) -> Bool {
        switch body.save {
        case .accepted, .trackSent, .done: false
        default: true
        }
    }

    private func write() {
        if let distance { body?.machine = distance.keep() }
        guard let body else { return }
        do {
            try services.files.write(RunDraft(deviceID: deviceID, revision: revision + 1, updatedAt: now, body: body), scope: scope)
            revision += 1
            writtenAt = body.clock.activeSeconds(at: now)
            problem = nil
        } catch {
            problem = .couldNotWrite
        }
    }

    /// The same install's name as a lift's (`LiveWorkoutStore`).
    private var deviceID: String {
        let key = "ironroad.train.device"
        if let kept = services.defaults.string(forKey: key) { return kept }
        let made = UUID().uuidString.lowercased()
        services.defaults.set(made, forKey: key)
        return made
    }

    // MARK: - Running

    /// START. False when a workout is going already, which is brought forward instead. `heart` is whose heart to race
    /// where nothing says how far. With nobody's the player's own still moves them there.
    func start(_ kind: WorkoutRecordingKind, target: WorkoutTarget, against ghost: Ghost? = nil, medals: [MedalGhost] = [], heart: HeartRival? = nil,
               planID: String? = nil, stretches: StretchSession? = nil, watchOffer: UUID? = nil) async -> Bool {
        guard services.canRecord, body == nil, !isStarting else { return false }
        isStarting = true
        defer { isStarting = false }
        guard placeIsFree() else { return false }
        let asked = scope
        await services.prepare(kind)
        if target.seconds != nil || stretches != nil { await services.askForAlerts() }
        // Reading the question can take a while.
        guard asked == scope, placeIsFree() else { return false }
        let runID = watchOffer ?? services.newRunID()
        #if os(iOS)
        if let watchOffer {
            // Permission prompts can outlast an invitation or a Bluetooth connection.
            guard kind.activity == .rowing, scope == services.scope(),
                  let offeredRow, offeredRow.workoutID == watchOffer.uuidString.lowercased(),
                  offeredRow.row?.plannedMetres == target.metres else { return false }
        }
        #endif
        let at = now, source = self.source(kind, runID)
        #if os(iOS)
        if watchOffer != nil {
            guard let machine = source as? MachineSession, machine.isJoined, machine.isHeld(for: kind.machine) else { return false }
        }
        // Publish the transition once, after the recorder has the new body.
        offeredRow = nil
        startOfferedRow = nil
        #endif
        leaveFinish()
        // What the player had done on a machine before START was done before START.
        let began = at.addingTimeInterval(-(source?.beforeStart?.seconds ?? 0))
        var started = RunBody(runID: runID, activity: kind.activity, isIndoor: kind.isIndoor, plannedMetres: target.metres,
                              plannedSeconds: target.seconds, startedAt: began, distanceSource: .typed, planID: planID)
        started.stretches = stretches
        listen(to: source)
        if let distance { started.distanceSource = distance.kind }
        // With no distance the road still moves, and there is nobody on it.
        if kind.hasRoad {
            started.race = RaceState(activity: kind.activity, plannedMetres: target.metres, ghost: distance == nil ? nil : ghost,
                                     medals: distance == nil ? [] : medals)
        }
        started.requiresRivalMeeting = true
        // From START, for an iPhone that counts no steps or a machine that shares nothing after all. There is then no jump.
        heartRace = race(with: heart, kind, started.plannedSeconds)
        started.heartRider = heartRace?.rider
        body = started
        #if os(iOS)
        if started.race != nil, kind.activity != .swimming { Task { await readCompanion(for: runID) } }
        #endif
        write()
        services.hearts?.begin(scope: scope)
        setTimeAlert()
        services.trial?.begin(kind: kind.activity.rawValue + (kind.isIndoor ? " indoor" : ""), startedAt: began)
        note(.session(.started), at: at)
        showPreview()
        moved?(.turned)
        Task { await readFigures() }
        await distance?.start(from: 0, at: at)
        guard body?.runID == runID else { return true }
        let recorder = services.recorder
        let asking = Task {
            await giveHealthTime { [weak self] in
                guard self?.body?.runID == runID else { return }
                // Finished or thrown away from here on, the recorder is told so, and lets go of its session itself.
                await recorder.start(kind: kind, workoutID: runID.uuidString.lowercased(), at: began)
                self?.healthHasBegun(runID, began)
            }
        }
        self.asking = asking
        await asking.value
        return true
    }

    /// Health records this run from now on, or will not.
    private func healthHasBegun(_ runID: UUID, _ began: Date) {
        guard let body, body.runID == runID else { return }
        if case .lost(let loss) = services.recorder.state {
            services.trial?.add(.session(loss == .refused ? .lostRefused : loss == .anotherApp ? .lostToAnotherApp : .lostFailed), at: now, of: began)
        }
        // Paused while Apple was still starting.
        if body.clock.isPaused { services.recorder.pause(at: now) }
    }

    private func placeIsFree() -> Bool {
        do { return try services.files.readDraft(scope: scope) == nil } catch {
            problem = .couldNotOpen
            return false
        }
    }

    private func source(_ kind: WorkoutRecordingKind, _ runID: UUID) -> (any RaceDistanceSource)? {
        services.distance(kind, services.files.routeFile(runID, scope: scope))
    }

    /// After the app was closed.
    private func listenAgain(_ body: RunBody) {
        if let machine = body.machine, let kind = body.kind.machine { services.rejoin(machine, kind) }
        // One that went on by its heart counts no steps any more.
        let isByHeart = body.kind.countsSteps && body.distanceSource == .typed && body.machine == nil
        listen(to: isByHeart ? nil : source(body.kind, body.runID))
        // A machine that was joined is on its way back, and the race waits for it.
        if body.machine != nil, distance != nil { signal = .lost }
    }

    private func listen(to source: (any RaceDistanceSource)?) {
        stopListening()
        distance = source
        signal = distance.map { _ in .looking }
        if let distance {
            let readings = distance.readings()
            listening.append(Task { [weak self] in for await reading in readings { self?.hear(reading) } })
            distance.onEffort { [weak self] in self?.hear($0, at: $1) }
        }
        if let heart = services.heart() {
            let readings = heart.readings()
            listening.append(Task { [weak self] in for await reading in readings { self?.hear(reading) } })
        }
        guard services.followsTime else { return }
        listening.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
            }
        })
    }

    private func stopListening() {
        distance?.stop()
        distance = nil
        listening.forEach { $0.cancel() }
        listening = []
        signal = nil
        worn = nil
        lastDistanceAt = nil
        wasInDoubt = false
    }

    private func hear(_ reading: DistanceReading) {
        // One that was on its way when the workout went on without it comes too late.
        guard body != nil, distance != nil, !isFinishing else { return }
        if signal != reading.signal {
            signal = reading.signal
            note(.signal(.init(rawValue: reading.signal.rawValue) ?? .lost), at: reading.at)
            // Nothing more may come before the app is closed.
            if reading.signal == .lost { write() }
        }
        switch reading.signal {
        case .looking, .refused: return
        case .notShared: return goWithout()
        // What a machine counts while it is out of reach comes when it is back,
        // and belongs to all of that time.
        case .lost where distance?.kind == .machine: return
        case .good, .lost: break
        }
        if reading.signal == .good {
            if let last = lastDistanceAt, reading.at.timeIntervalSince(last) > 15 {
                note(.gap(.distance, seconds: Int(reading.at.timeIntervalSince(last))), at: reading.at)
            }
            lastDistanceAt = reading.at
        }
        if body?.clock.isPaused == true {
            // Whoever rows on is not pausing. A stroke that was under way is no reason.
            guard distance?.kind == .machine, reading.metres >= (body?.metres ?? 0) + Self.goesOnAfter else { return }
            // Nobody has pressed anything, so it is no word from the player (`MachineTurn`).
            goOn(.resumed)
        }
        body?.reach(reading.metres, at: reading.at)
        // One measure for each race.
        leaveHeartRace()
        tick()
        // A marker, a typed distance or a failed connection must never use
        // a place in this week's meetings. Submit at most once per live run.
        if invitation == nil, signal == .good, distance?.isInDoubt == false,
           let run = body, run.canInviteRaceRival {
            let player = scope, id = run.runID
            invitation = Task { await inviteRival(id, player: player) }
        }
    }

    /// What a bike says of the effort: its watts, by which a ride indoors is paid, and the turns
    /// of its pedals. How far it went comes as any other distance does (`RaceDistanceSource`).
    func hear(_ reading: MachineReading, at: Date) {
        guard var next = body, next.activity == .cycling, !isFinishing else { return }
        // What may be the next person's is no more theirs than a pause is.
        let isPaused = next.clock.isPaused || distance?.isInDoubt == true
        if next.isPaidByPower {
            var power = next.power ?? PowerAverage()
            power.take(reading, at: at, paused: isPaused)
            next.power = power
        }
        if let cadence = reading.cadence {
            var turns = next.turns ?? TurnCount()
            if isPaused { turns.pause(at: at) } else { turns.take(cadence, at: at) }
            next.turns = turns
        }
        if !isPaused, (reading.cadence ?? 0) > 0 || (reading.watts ?? 0) > 0 { next.saw(.atWork(at)) }
        body = next
    }

    /// Metres on a machine that end a pause.
    private static let goesOnAfter = 10.0

    /// Nothing measures it after all, so there is nobody to race, and the player
    /// says how far at the end. The road still goes by at a pace that was set.
    private func goWithout() {
        guard let old = body, old.metres == nil, old.distanceSource != .typed else { return }
        let pace = old.race?.race.ghost.flatMap { $0.kind == .setPace ? $0 : nil }
        body?.distanceSource = .typed
        body?.race = RaceState(activity: old.activity, plannedMetres: old.plannedMetres, ghost: pace)
        write()
        moved?(.turned)
    }

    private func hear(_ reading: HeartRateReading) {
        // The time up to now belongs to the zone before it.
        tick()
        if let last = worn?.at, reading.at.timeIntervalSince(last) > 15 {
            note(.gap(.heart, seconds: Int(reading.at.timeIntervalSince(last))), at: reading.at)
        }
        worn = reading
        // What a machine says of a heart never comes here, and is not kept.
        if let body, body.kind.keepsHeart, !isFinishing {
            services.hearts?.add(.init(reading, startedAt: body.clock.startedAt), to: body.runID, scope: scope)
            if heartRace == nil { moveByHeart() } else { heartRace?.hear(reading, startedAt: body.clock.startedAt) }
        }
    }

    /// Once a second. Every sum here is made from dates, so a second missed, or
    /// an hour, is made up by the next one.
    func tick() {
        guard var next = body, !isFinishing else { return }
        let turned = next.followStretches(to: now), over = next.stretchesEndedAt
        // Its last hold ends a stretch, however late that is noticed.
        let now = over.map { min($0, now) } ?? now
        next.clock.reach(now)
        next.zones.add(next.clock.activeSeconds(at: now) - next.zones.seconds.reduce(0, +), zone: zone(next, at: now))
        if !next.clock.isPaused, isAtWork(next, at: now) { next.saw(.atWork(now)) }
        body = next
        showPreview()
        let worth: RunPreviewFigures? = if case .figures(let figures) = preview { figures } else { nil }
        var passed: [LevelPassed] = []
        if signal == .lost, distance?.kind == .machine {
            // Nobody knows how far you are, so nobody gets away from you.
            body?.race?.cutOff()
        } else {
            passed = body?.reachRace(at: now, isLooking: signal?.measures ?? false, worth: worth) ?? []
        }
        sayTheTimeIsUp(after: next.clock.activeSeconds(at: now))
        if turned { theHoldTurned() }
        if next.clock.activeSeconds(at: now) - writtenAt >= 10 { write() }
        stayByHeart(at: now)
        let turn = moveHeart(at: now) ?? body?.race?.turn(since: next.race)
        if let turn { services.passed(turn) }
        moved?(turn == .youPassed ? .tookTheLead : turn == .itPassed ? .lostTheLead : passed.isEmpty ? .tick : .turned)
        if let over {
            stand(.finished, at: over)
            showPreview()
            Task { await readFigures() }
        }
        askWhose()
        services.ticked()
    }

    /// A stretch has gone on to its next hold by itself.
    private func theHoldTurned() {
        guard let body, let stretches = body.stretches else { return }
        write()
        setTimeAlert()
        let end = body.clock.countsFrom.addingTimeInterval(stretches.turnedAt)
        // Long past, with the app closed until now, the notice has said it.
        if RestTap.isDue(at: services.now(), endsAt: end) { services.timeIsUp() }
    }

    /// On to the next hold, with the seconds of this one kept.
    func skipHold() { changeHold { $0.skip(at: $1) } }

    /// 15 seconds more, as for a plank.
    func holdLonger() { changeHold { $0.holdLonger(at: $1) } }

    private func changeHold(_ change: (inout StretchSession, Double) -> Void) {
        tick()
        guard let body, var stretches = body.stretches, !isFinishing, !body.clock.isPaused else { return }
        let old = stretches
        change(&stretches, body.clock.activeSeconds(at: now))
        guard stretches != old else { return }
        self.body?.stretches = stretches
        write()
        setTimeAlert()
        // The last one skipped is the end of it.
        tick()
    }

    // MARK: - Whoever is on the machine

    /// Five minutes without the player, and somebody is on the machine: it may be the next
    /// person (`MachineTurn`). The workout stands still from there, and what comes meanwhile
    /// waits beside it for their word.
    private func askWhose() {
        guard let distance else { return }
        let isNew = distance.isInDoubt && !wasInDoubt
        wasInDoubt = distance.isInDoubt
        guard let metres = distance.unclaimed, var asked = body.map({ $0.unclaimed ?? Unclaimed(metres: 0, since: []) }) else { return }
        asked.metres = metres
        if isNew { asked.since.append(now) }
        guard body?.unclaimed != asked else { return }
        body?.unclaimed = asked
        guard isNew else { return }
        if body?.clock.isPaused == false { standStill(.paused, at: now) } else { write() }
    }

    /// Metres that wait for the player's word, or 0 where a machine that tells none has gone on. Nil with nothing to ask.
    var unclaimed: Double? { body?.unclaimed?.metres }

    /// The answer. Theirs, and it is as though it had never stood still; not theirs, and none of
    /// it counts, nor what comes after it until they press RESUME. Saved without an answer, it does not count.
    func say(isOurs: Bool) {
        guard let asked = body?.unclaimed, let was = body?.clock.isPaused else { return }
        let at = now
        distance?.settle(isOurs: isOurs, at: at)
        // Taken up again on the finish it has no link, and what is kept with it must know.
        if distance == nil { body?.machine?.odometer.settle(isOurs: isOurs, at: at) }
        let total = asked.metres > 0 ? (body?.metres ?? 0) + asked.metres : body?.metres
        body?.settle(isOurs: isOurs, total: total, at: at)
        // The machine has said how far after all, and what stood in the field was only the distance that was set.
        if isFinishing, body?.isMeasured == true { takeBackTyped() }
        wasInDoubt = distance?.isInDoubt == true
        if was, body?.clock.isPaused == false { return goOn(.resumed) }
        write()
        showPreview()
        moved?(.turned)
    }

    /// Once, when the time set has gone by. The run goes on until Finish.
    private func sayTheTimeIsUp(after seconds: Double) {
        guard let planned = body?.plannedSeconds, body?.toldTimeIsUp != true, seconds >= planned else { return }
        body?.toldTimeIsUp = true
        write()
        // Long past, with the app closed until now, the notice has said it.
        if RestTap.isDue(at: now, endsAt: now.addingTimeInterval(planned - seconds)) { services.timeIsUp() }
    }

    /// The notice for the end of the time set, by the clock as it goes now. None while the clock stands.
    private func setTimeAlert() {
        guard let body else { return }
        if body.stretches != nil { return setHoldAlert(body) }
        guard let planned = body.plannedSeconds else { return }
        if let end = body.timeIsUp(from: now) {
            services.timeAlert?.set(endsAt: end, title: RunCopy.done(RunCopy.minutes(planned)), body: RunCopy.keepGoing)
        } else {
            services.timeAlert?.cancel()
        }
    }

    /// The same for the end of the hold in hand.
    private func setHoldAlert(_ body: RunBody) {
        guard let stretches = body.stretches, let hold = stretches.current, !body.clock.isPaused, body.finishPressedAt == nil else {
            services.timeAlert?.cancel()
            return
        }
        services.timeAlert?.set(endsAt: body.clock.countsFrom.addingTimeInterval(stretches.endsAt), title: StretchCopy.done(hold),
                                body: StretchCopy.after(stretches.next))
    }

    /// The player's maximum and resting heart rate. Nil until a maximum is known.
    var heartReference: CardioXP.HeartRateReference? { services.heartReference() }

    /// Whether a zone can be told at all.
    var knowsZones: Bool { services.heartReference() != nil }

    /// Whether a heart moves the player on a gym machine that says nothing of how far. This device has to keep the readings for it.
    var movesByHeart: Bool { services.hearts != nil && services.heartReference() != nil }

    /// The zone the heart is in now, 1 to 5. Nil with no fresh reading.
    var heartZone: Int? { body.flatMap { zone($0, at: now) } }

    /// Of a heart that is in no run of this device's: the iPhone's workout, which this Watch helps with.
    func zone(of beats: Double) -> Int? {
        services.heartReference().map { HeartZones.zone(beats: beats, reference: $0, constants: ScoringVersion.current.cardio) }
    }

    private func zone(_ body: RunBody, at now: Date) -> Int? { read(body, at: now, HeartZones.zone) }

    private func isAtWork(_ body: RunBody, at now: Date) -> Bool { read(body, at: now, HeartZones.isAtWork) ?? false }

    private func read<Value>(_ body: RunBody, at now: Date, _ rule: (Double, CardioXP.HeartRateReference, CardioXP.Constants) -> Value) -> Value? {
        guard let heart, heart.isFresh(at: now), let reference = services.heartReference() else { return nil }
        let version = body.figures.flatMap { ScoringVersion.supported(id: $0.scoringVersion) } ?? .current
        return rule(heart.beats, reference, version.cardio)
    }

    private func showPreview() {
        guard let body else { return }
        // Nobody knows how far a machine out of reach has gone, so nothing is lost yet.
        if !isFinishing, signal == .lost, distance?.kind == .machine, case .figures = preview { return }
        preview = RunPreview.read(body, at: now)
        if !isFinishing, case .figures(let figures) = preview { self.body?.keep(figures) }
    }

    /// The race clock goes on. Only the time shown, and paid, stands still.
    func pause() {
        guard body?.clock.isPaused == false else { return }
        isHere()
        stand(.paused)
    }

    /// `over` is when the last hold of a stretch ended, which `tick` finds.
    private func stand(_ event: TrialEvent.Session, at over: Date? = nil) {
        guard body != nil, !isFinishing else { return }
        if over == nil {
            if let newest = distance?.newest { hear(newest) }
            tick()
            // That may have been the end of a stretch, or have stood the workout still already (`askWhose`).
            guard !isFinishing, event != .paused || body?.clock.isPaused != true else { return }
        }
        standStill(event, at: over ?? now)
    }

    /// A press that is no answer to the question.
    private func isHere() {
        body?.saw(.pressed(now))
        if distance?.isInDoubt != true { distance?.pressed(at: now) }
    }

    private func standStill(_ event: TrialEvent.Session, at: Date) {
        body?.clock.pause(at: at)
        body?.pauseRace(at: at)
        moveHeart(at: at)
        body?.turns?.pause(at: at)
        // From here to `resume` the track is level. The last stroke before a pause
        // is on the machine too, and at the end it is taken in.
        let last = event == .finished ? distance?.newest?.metres : nil
        if let metres = [body?.metres, last].compactMap({ $0 }).max() { body?.reach(metres, at: at) }
        if event == .finished {
            cancelInvitation()
            body?.finish(at: at)
            body?.save = .finished
        }
        // A belt's metres are put aside while the player is off it, and in doubt they are kept to ask about.
        if distance?.isInDoubt != true { distance?.pause(at: at) }
        write()
        setTimeAlert()
        services.recorder.pause(at: at)
        note(.session(event), at: at)
        moved?(.turned)
    }

    func resume() {
        guard body?.clock.isPaused == true, !isFinishing else { return }
        goOnPressed(.resumed)
    }

    /// By hand, so whoever is on the machine from now on is the player. Metres that came
    /// before are still asked about; time alone is not, for they would have said Yes.
    private func goOnPressed(_ event: TrialEvent.Session) {
        if let waits = distance?.unclaimed, waits < 1 {
            distance?.settle(isOurs: false, at: now)
            body?.unclaimed = nil
        }
        distance?.pressed(at: now)
        goOn(event)
    }

    private func goOn(_ event: TrialEvent.Session) {
        let at = now
        if let pausedAt = body?.clock.pausedAt { body?.saw(.waited(from: pausedAt, to: at)) }
        body?.clock.resume(at: at)
        // Out of the pose for as long as it stood, and so back into place first.
        if let active = body?.clock.activeSeconds(at: at) { body?.stretches?.getReady(at: active) }
        body?.resumeRace(at: at)
        moveHeart(at: at)
        if let metres = body?.metres { body?.reach(metres, at: at) }
        // Before it is written, or a belt opened again would still be put aside.
        distance?.resume(at: at)
        write()
        setTimeAlert()
        services.recorder.resume(at: at)
        note(.session(event), at: at)
        showPreview()
        moved?(.turned)
    }

    /// Somebody else to run with. They wait just ahead until Resume.
    func race(_ ghost: Ghost) {
        guard !isFinishing else { return }
        isHere()
        body?.race(ghost, at: now)
        write()
        moved?(.turned)
    }

    /// Which medals run along from now on.
    func race(medals: [MedalGhost]) {
        guard !isFinishing else { return }
        isHere()
        body?.race(medals: medals)
        write()
    }

    /// The ghost a step slower or faster.
    func stepGhost(isFaster: Bool) {
        guard !isFinishing else { return }
        isHere()
        body?.stepRace(isFaster: isFaster, at: now)
        write()
        moved?(.turned)
    }

    // MARK: - The finish

    /// Finish. Reading the page is a pause, so Keep going costs only the race.
    func finish() async {
        guard body != nil, !isFinishing else { return }
        if let last = lastDistanceAt { note(.age(.distance, seconds: Int(now.timeIntervalSince(last))), at: now) }
        stand(.finished)
        showPreview()
        await readFigures()
    }

    func keepGoing() {
        guard isFinishing, body?.stretches?.isOver != true else { return }
        body?.takeBackTheEnd()
        // The page is read in a pause of its own, whatever is said of the one before it.
        if body?.unclaimed != nil, let end = body?.finishPressedAt { body?.clock.pauseAfresh(from: end) }
        body?.finishPressedAt = nil
        takeBackTyped()
        body?.typedWatts = nil
        body?.save = .running
        // Its sources are gone if the app was closed on the finish.
        if let body, distance == nil, listening.isEmpty {
            listenAgain(body)
            let at = now
            Task {
                await distance?.start(from: body.metres ?? 0, at: at)
                // Where it went since Finish was a pause.
                distance?.pause(at: at)
                distance?.resume(at: at)
            }
        }
        goOnPressed(.keptGoing)
    }

    /// Nothing measures it, or something did and has stopped for good, or it was worked out from steps.
    var asksHowFar: Bool { isFinishing && body?.stretches == nil && (body?.asksHowFar == true || signal == .refused) }

    /// Whatever was measuring it has the word again.
    private func takeBackTyped() {
        if let measuredBy { body?.distanceSource = measuredBy }
        measuredBy = nil
        body?.typedMetres = nil
    }

    /// How far it went, from the player, where nothing measured it to the end.
    func type(metres: Double?) {
        guard asksHowFar else { return }
        body?.typedMetres = metres.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        // An estimate stays one: with the field empty again it is what there is.
        if body?.isEstimate == false {
            measuredBy = measuredBy ?? body?.distanceSource
            body?.distanceSource = .typed
        }
        write()
        showPreview()
    }

    /// A ride indoors that no machine told the watts of. It is paid by its time without them.
    var asksWatts: Bool { isFinishing && body?.isPaidByPower == true && body?.power?.averageWatts == nil }

    /// The average the bike's own screen shows, from the player.
    func type(watts: Double?) {
        guard asksWatts else { return }
        body?.typedWatts = watts.flatMap { RunBody.wattsAnybodyHolds.contains($0) ? $0 : nil }
        write()
        showPreview()
    }

    /// It was left going, and ended before Finish was pressed, or nobody can say whether it did.
    var asksHowLong: Bool { isFinishing && body?.asksHowLong == true }

    /// How long it took, from the player.
    func type(seconds: Double) {
        guard asksHowLong else { return }
        body?.put(activeSeconds: seconds)
        write()
        showPreview()
    }

    /// Saves it. It is on the disk as what is to be sent before it is gone as
    /// the run in hand, and from then another workout can start. It returns
    /// once this run has an answer, or none can be had now. One that needs a distance
    /// stays in hand, and on the disk, until the player has said how far it was. The
    /// server refuses one of no time, and it would wait here for nothing.
    func save() async {
        guard var run = body, run.canBeSaved else { return }
        run.save = .saving
        (run.machine, run.unclaimed) = (nil, nil)
        run.cutToItsEnd()
        do {
            try services.files.writeUnsent(RunDraft(deviceID: deviceID, revision: revision + 1, updatedAt: now, body: run), scope: scope)
        } catch {
            problem = .couldNotWrite
            return
        }
        // One left behind is taken away when the disk is next read (`load`).
        try? services.files.removeDraft(scope: scope)
        // Worked out by its end as it is saved, which a player who left it going has just put right.
        endedHeart = racingHeart?.result(run.clock, until: run.end(at: now), plannedSeconds: run.plannedSeconds)
        if run.kind.keepsHeart { services.hearts?.keep(run, until: run.end(at: now), wonBy: endedHeart?.wonBy, scope: scope) }
        ending = run
        owesRace = true
        saved = .sending
        forget()
        readUnsent()
        await sender.send()
        settle()
    }

    /// The question comes first, on the screen.
    func discard() async {
        guard let run = body else { return }
        do { try services.files.removeDraft(scope: scope) } catch {
            // It would be back at the next opening, so it is not gone.
            problem = .couldNotWrite
            return
        }
        note(.session(.discarded), at: now)
        forget()
        try? FileManager.default.removeItem(at: services.files.routeFile(run.runID, scope: scope))
        services.hearts?.remove(run.runID, scope: scope)
        let recorder = services.recorder
        await giveHealthTime { await recorder.discard(workoutID: run.runID.uuidString.lowercased()) }
    }

    private func forget() {
        cancelInvitation()
        asking?.cancel()
        stopListening()
        if body?.plannedSeconds != nil || body?.stretches != nil { services.timeAlert?.cancel() }
        body = nil
        heartRace = nil
        measuredBy = nil
        revision = 0
        writtenAt = 0
        problem = nil
        preview = .noDistance
        moved?(.turned)
    }

    /// The player is done with the finish, whatever became of the run.
    func leaveFinish() {
        ending = nil
        endedHeart = nil
        saved = nil
        (win, owesClimb, owesRace) = (nil, false, false)
        if let claimed { services.release(claimed) }
        claimed = nil
    }

    func climbStarted() { owesClimb = false }
    func raceSeen() { owesRace = false }

    // MARK: - Sending

    func sendUnsent() async {
        guard services.canRecord else { return }
        await sender.send()
        settle()
    }

    /// The player's own word, for one the server will never take. One that only waits is never taken away.
    func removeUnsent(_ runID: UUID) {
        guard unsent.contains(where: { $0.runID == runID && $0.setAsideReason != nil }),
              (try? services.files.removeUnsentRun(runID, scope: scope)) != nil else { return }
        try? FileManager.default.removeItem(at: services.files.routeFile(runID, scope: scope))
        services.hearts?.remove(runID, scope: scope)
        readUnsent()
    }

    private func willSend(_ runID: UUID, _ activityID: String) {
        services.recorded.add(activityID)
        guard ending?.runID == runID else { return }
        claimed = activityID
        services.claim(activityID)
    }

    private func received(_ runID: UUID, _ receipt: HealthActivityReceiptPayload) {
        services.hearts?.name(runID, receipt.activityID, scope: scope)
        guard ending?.runID == runID else { return }
        if receipt.linkState == .pending {
            // No result is coming for it.
            if let claimed { services.release(claimed) }
            claimed = nil
            saved = .asked(receipt)
        } else {
            saved = .accepted(activityID: receipt.activityID)
            (win, owesClimb) = (receipt.medal, receipt.medal != nil)
        }
    }

    /// What the finish says of a run the server has given no answer about.
    private func settle() {
        guard let ending, saved == .sending || saved == .waitingForSignal else { return }
        saved = unsent.first { $0.runID == ending.runID }?.setAsideReason.map(Saved.setAside) ?? .waitingForSignal
    }

    /// The figures it is paid by, now or at Finish. With no answer the ones from before stand.
    #if os(iOS)
    /// Keep "Stop showing" from Collections. The choice alone cannot prove ownership.
    private func readCompanion(for id: UUID) async {
        let playerScope = scope
        let key = "ironroad.activePet." + playerScope
        guard body?.runID == id, services.scope() == playerScope,
              let skill = services.defaults.string(forKey: key).flatMap(Skill.init(rawValue:)),
              PetModels.approved[skill] != nil, let client = services.client(),
              let pets = try? await client.pets(),
              pets.pets.contains(where: { $0.skill == skill.rawValue && $0.owned }),
              services.defaults.string(forKey: key) == skill.rawValue,
              !Task.isCancelled, !isFinishing, playerScope == scope, services.scope() == playerScope, body?.runID == id else { return }
        body?.race?.pet = skill
        write()
    }
    #endif

    private func cancelInvitation() {
        invitation?.cancel()
        invitation = nil
    }

    private func stillRecording(_ id: UUID, player: String) -> Bool {
        !Task.isCancelled && !isFinishing && player == scope && player == services.scope() && body?.runID == id
    }

    private func inviteRival(_ id: UUID, player: String) async {
        guard stillRecording(id, player: player), let client = services.client(),
              let profile = try? await client.rivalProfile(),
              stillRecording(id, player: player), signal == .good, distance?.isInDoubt == false,
              let run = body, run.canInviteRaceRival, profile.canMeetForCardio else { return }
        if profile.rowReturnsEnabled == true, run.activity == .rowing {
            guard let request = run.rowRivalRequest(profile),
                  let reply = try? await client.meetRival(request),
                  stillRecording(id, player: player),
                  body?.acceptRowRival(reply, for: request) == true else { return }
        } else {
            guard let reply = try? await client.meetRival(.init(workoutID: id, revision: profile.settings.revision,
                                                               weekStart: profile.weekStart, scheduled: profile.season?.plan == nil ? nil : true), activity: run.activity),
                  stillRecording(id, player: player), body?.canInviteRaceRival == true,
                  profile.confirmsCardioVisit(reply) else { return }
            body?.race?.meetRival(reply.settings, id: id, season: reply.season)
        }
        write()
    }

    #if os(iOS)
    /// A swim is only comparable once Finish has a distance and a prior swim.
    /// An edited field still refers to the same visit, keyed by the run ID.
    func inviteSwimRival(_ id: UUID) async {
        let player = scope
        func isCurrent() -> Bool {
            !Task.isCancelled && player == scope && player == services.scope() && body?.runID == id &&
            isFinishing && body?.activity == .swimming && body?.swimRivalName == nil
        }
        guard isCurrent(), let client = services.client(), let profile = try? await client.rivalProfile(),
              isCurrent(), profile.canMeetForCardio,
              let reply = try? await client.meetRival(.init(workoutID: id, revision: profile.settings.revision,
                                                          weekStart: profile.weekStart), activity: .swimming),
              isCurrent(), profile.confirmsCardioVisit(reply) else { return }
        body?.swimRivalName = reply.settings.name
        write()
    }
    #endif

    private func readFigures() async {
        guard let run = body, let client = services.client() else { return }
        let asked = scope
        guard let figures = try? await client.trainPlayerFigures(startedAt: run.clock.startedAt, at: run.end(at: now)),
              asked == scope, body?.runID == run.runID else { return }
        body?.figures = figures
        write()
        showPreview()
    }

    /// Another player, or another server. What was in hand is on the disk under
    /// its own player, and is there when they come back.
    func accountChanged() async {
        let next = services.scope()
        guard next != scope else { return }
        if body != nil {
            tick()
            write()
        }
        forget()
        leaveFinish()
        #if os(iOS)
        cancelRowOffer()
        #endif
        scope = next
        unsent = []
        await load()
    }

    /// The scene has gone to the back, or has come to the front.
    func went(away: Bool) {
        guard body != nil else { return }
        note(.app(away ? .asleep : .awake), at: now)
        tick()
        if away { write() }
    }
}

extension SkillsAPIClient {
    /// "Same activity?" for a run the server could not place by itself. It is on
    /// the activity's own entry, or on the workout's when the other half came with one.
    func question(about receipt: HealthActivityReceiptPayload) async -> ActivityQuestionPayload? {
        let own = try? await workout(id: receipt.activityID)
        if let question = own?.activity?.question { return question }
        guard let id = ActivityAwards.workoutID(foundingActivityID: receipt.activityID) else { return nil }
        return try? await workout(id: id).activities?.first { $0.activityID == receipt.activityID }?.question
    }
}

#if os(iOS)
extension LiveRun {
    /// The machine is paired, but the workout and its clock begin only on Start.
    func offerRow(metres: Double, ghost: Ghost?, recorder: BesideRow.Recorder? = nil, start: @escaping (UUID) async -> Void) {
        guard body == nil, ending == nil, !isStarting, scope == services.scope() else { return }
        let previous = ghost.flatMap { $0.runID != nil && $0.distanceMetres == metres ? $0.raceSeconds : nil }
        let ready = BesideRow(phase: .setup, plannedMetres: metres, previousSeconds: previous, rowerConnected: true, recorder: recorder)
        let at = now
        offeredRow = BesideState(workoutID: UUID().uuidString.lowercased(), kind: .row, startedAt: at, pausedAt: at, row: ready)
        startOfferedRow = start
        moved?(.turned)
    }

    func cancelRowOffer() {
        guard offeredRow != nil else { return }
        offeredRow = nil
        startOfferedRow = nil
        // Cancellation during preparation also needs to dismiss setup on the wrist.
        moved?(.turned)
    }

    /// No command surface for a typed distance, a different account, a pending
    /// machine handover or a workout that has already gone to the outbox.
    var wristRow: BesideRow? {
        guard scope == services.scope(), let body, body.activity == .rowing, body.distanceSource == .machine,
              body.unclaimed == nil, body.stretches == nil, !isFinishing || body.canBeSaved else { return nil }
        let xp = isFinishing ? reading(at: now)?.worth?.total : nil
        return BesideRow(phase: isFinishing ? .finish : .live,
                         rowerConnected: distance?.kind == .machine && signal != .lost,
                         xpWaiting: xp.flatMap { Int(exactly: $0.rounded()) }, rivalName: body.race?.rivalName,
                         canReceiveDrop: isFinishing && body.winningRowMeetingID != nil)
    }

    /// Use the recording device's normal write path, including local persistence
    /// when offline. Only the next host state can confirm a transition.
    func takeRowCommand(_ command: BesideRowCommand) async {
        if command.action == .start, body == nil, let offeredRow, scope == services.scope(),
           command.applies(to: offeredRow, now: now), let start = startOfferedRow,
           let id = UUID(uuidString: offeredRow.workoutID) {
            startOfferedRow = nil
            await start(id)
            // A refused start must disappear without cancelling a newer invitation.
            if self.offeredRow?.workoutID == offeredRow.workoutID { cancelRowOffer() }
            return
        }
        guard let body, let row = wristRow, command.applies(to: BesideState(body, row: row), now: now),
              lastWristCommand.map({ command.at > $0 }) ?? true else { return }
        lastWristCommand = command.at
        switch command.action {
        case .start: return
        case .resume: resume()
        case .pause: pause()
        case .finish: await finish()
        case .save: await save()
        case .keepGoing: keepGoing()
        case .discard: await discard()
        }
    }
}
#endif
