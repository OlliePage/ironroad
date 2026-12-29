import Foundation
import HealthKit
import IronroadCore
import Observation

enum WatchSessionState: Equatable, Sendable { case idle, running, refused, takenByAnotherApp, failed }

/// How Apple Health took the workout.
enum WatchHealthSave: Equatable, Sendable { case saved(SavedWorkout), refused, noAnswer }

struct WatchPulse: Equatable, Sendable {
    let beatsPerMinute: Int
    let at: Date
    /// A figure older than this is not the player's heart now.
    static let goodFor: TimeInterval = 10
}

/// A workout whose session is over, for Health to save or to forget. The next one can have begun before Health answers.
@MainActor struct WatchEndedWorkout {
    /// `route` is the file of a run's route, for Apple's map.
    let save: @MainActor (_ end: Date, _ route: URL?) async -> WatchHealthSave
    let discard: @MainActor () -> Void
}

/// Apple's workout session, which keeps the app awake on the wrist, reads the
/// heart, measures a run and saves the workout to Apple Health. A lift never
/// waits for it: with Health refused, or the session lost, every set is logged
/// and saved the same. A run is the same but for its distance, which is Apple's.
@MainActor protocol WatchWorkoutKeeping: AnyObject {
    var state: WatchSessionState { get }
    var latest: WatchPulse? { get }
    var stateChanged: (@MainActor () -> Void)? { get set }
    /// Both side buttons pressed together. Apple asks the app, and does nothing itself.
    var pauseAsked: (@MainActor () -> Void)? { get set }
    /// Waited for before a session of the player's own begins.
    var willStart: (@MainActor () async -> Void)? { get set }
    /// Whose session this is, from the moment it is asked for. Nil when there is none.
    var workoutID: String? { get }
    /// As Apple has it, which is what an app opened again must go by.
    var isPaused: Bool { get }
    /// Health's own question, for a lift or for a run. Asked once, by Apple.
    func ask(for run: WorkoutRecordingKind?) async
    /// `run` is nil for a lift.
    func start(workoutID: String, run: WorkoutRecordingKind?, at start: Date) async
    func pause()
    func resume()
    /// Each run asks for streams of its own, before `start`.
    func distances() -> AsyncStream<DistanceReading>
    func pulses() -> AsyncStream<HeartRateReading>
    /// The workout Health already has under this ID. Throws when Health cannot say.
    func find(workoutID: String) async throws -> SavedWorkout?
    /// Ends the session and lets go of it at once, so that the next workout has one whatever Health does with this. Nil when there is none.
    func letGo() -> WatchEndedWorkout?
    func discard() async
    /// Takes up the session of this workout that was going when the app closed.
    func recover(workoutID: String) async -> Bool

    // For a workout that is going on the iPhone (`WatchBesideSession`).

    /// Begins a session for it. It is never finished, only discarded.
    func help(_ kind: WorkoutRecordingKind?, at start: Date) async
    /// Shows the session to the iPhone, which can then be heard and spoken to.
    func mirror(received: @escaping @MainActor (Data) -> Void, lost: @escaping @MainActor () -> Void) async throws
    func send(_ data: Data) async throws
    /// Throws away one that was going when the app closed. A workout of the player's own is left alone.
    func discardHelper() async
}

extension WatchWorkoutKeeping {
    func start(workoutID: String, at start: Date) async { await self.start(workoutID: workoutID, run: nil, at: start) }

    /// The end of a lift. It has been sent already, so Health is waited for this long and no longer. What it does later it does
    /// unheard, under the lift's own ID.
    func finish(at end: Date, within wait: Duration = .seconds(10)) async -> WatchHealthSave {
        guard let ended = letGo() else { return .refused }
        return await RunSender.first(within: wait) { await ended.save(end, nil) } ?? .noAnswer
    }

    func pulse(at now: Date) -> Int? {
        latest.flatMap { (0...WatchPulse.goodFor).contains(now.timeIntervalSince($0.at)) ? $0.beatsPerMinute : nil }
    }
}

@MainActor @Observable
final class WatchWorkoutSession: NSObject, WatchWorkoutKeeping {
    private(set) var state = WatchSessionState.idle {
        didSet {
            guard state != oldValue else { return }
            stateChanged?()
            // Nothing will measure the run any more, and it should not wait for it.
            if [.refused, .takenByAnotherApp, .failed].contains(state) { distanceVoice?.yield(.init(metres: 0, at: Date(), signal: .refused)) }
        }
    }
    private(set) var latest: WatchPulse?
    @ObservationIgnored var stateChanged: (@MainActor () -> Void)?
    @ObservationIgnored var pauseAsked: (@MainActor () -> Void)?
    @ObservationIgnored var willStart: (@MainActor () async -> Void)?
    @ObservationIgnored private var received: (@MainActor (Data) -> Void)?
    @ObservationIgnored private var lost: (@MainActor () -> Void)?
    @ObservationIgnored private var distanceVoice: AsyncStream<DistanceReading>.Continuation?
    @ObservationIgnored private var heartVoice: AsyncStream<HeartRateReading>.Continuation?
    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    /// Goes up with every start and every end, so that an answer about one session never settles another.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private(set) var workoutID: String?
    /// The workout whose session Apple is asked to give back.
    @ObservationIgnored private var sought: String?

    nonisolated private static let way = HKQuantityType(.distanceWalkingRunning)
    /// Stands where a workout's ID would, so that a helper's session is never taken for the player's own.
    private static let helperID = "ironroad-beside"

    var isPaused: Bool { session?.state == .paused }
    /// The player has said no to Health, or the Watch has none.
    static var isRefused: Bool {
        !HKHealthStore.isHealthDataAvailable() || HKHealthStore().authorizationStatus(for: .workoutType()) == .sharingDenied
    }

    func ask(for run: WorkoutRecordingKind?) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        await health.ask(
            toShare: run == nil ? [.workoutType()] : [.workoutType(), HKSeriesType.workoutRoute()],
            read: Set([HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)] + (run == nil ? [] : [Self.way])))
    }

    func start(workoutID: String, run: WorkoutRecordingKind?, at start: Date) async {
        await begin(workoutID, run, asking: run, at: start)
    }

    /// `asking` says which of Health's questions it needs. A helper measures no distance and draws no route.
    private func begin(_ workoutID: String, _ run: WorkoutRecordingKind?, asking: WorkoutRecordingKind?, at start: Date) async {
        guard self.session == nil else { return }
        guard HKHealthStore.isHealthDataAvailable() else { return state = .refused }
        turn += 1
        let own = turn
        (self.workoutID, sought) = (workoutID, nil)
        await willStart?()
        await ask(for: asking)
        // The player may have discarded it while the question was open.
        guard own == turn, self.session == nil else { return }
        guard health.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return forget(.refused) }
        let configuration = WorkoutConfiguration.make(run)
        guard let session = try? HKWorkoutSession(healthStore: health, configuration: configuration) else { return forget(.failed) }
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: configuration)
        hold(session, builder)
        session.startActivity(with: start)
        var metadata: [String: any Sendable] = [HKMetadataKeyExternalUUID: workoutID]
        if let run { metadata[HKMetadataKeyIndoorWorkout] = run.isIndoor }
        let hasBegun = await RunSender.first(within: .seconds(10)) { [metadata] () async -> Bool in
            do {
                try await builder.beginCollection(at: start)
                try await builder.addMetadata(metadata)
                return true
            } catch { return false }
        }
        guard own == turn else { return }
        if hasBegun == false {
            session.end()
            forget(.failed)
        } else if state != .takenByAnotherApp {
            // With no answer yet too: the session is on, and whoever waits for it can end it.
            state = .running
        }
    }

    func recover(workoutID: String) async -> Bool {
        let isHere = await takeUp(workoutID)
        // Nothing measures the rest of this run, unless another has begun since: then it is that one's distance that is heard.
        if !isHere, self.workoutID == nil { distanceVoice?.yield(.init(metres: 0, at: Date(), signal: .refused)) }
        return isHere
    }

    private func takeUp(_ workoutID: String) async -> Bool {
        // Never in the place of one that has begun since, even while Health's question about that one is open.
        guard session == nil, self.workoutID == nil || self.workoutID == workoutID, HKHealthStore.isHealthDataAvailable() else { return false }
        turn += 1
        let own = turn
        (self.workoutID, sought) = (nil, workoutID)
        guard let found = try? await health.recoverActiveWorkoutSession() else { return false }
        let builder = found.associatedWorkoutBuilder(), whose = builder.metadata[HKMetadataKeyExternalUUID] as? String
        // Of a workout this app no longer has, or one that was thrown away while Apple looked for it.
        let isNobodys = own == turn ? whose != workoutID : whose == workoutID && sought != whose && self.workoutID != whose
        if isNobodys {
            found.end()
            builder.discardWorkout()
        }
        guard own == turn, !isNobodys else { return false }
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: found.workoutConfiguration)
        hold(found, builder)
        (self.workoutID, sought) = (workoutID, nil)
        state = .running
        return true
    }

    func pause() { session?.pause() }
    func resume() { session?.resume() }

    func distances() -> AsyncStream<DistanceReading> {
        distanceVoice?.finish()
        let (stream, voice) = AsyncStream.makeStream(of: DistanceReading.self)
        distanceVoice = voice
        return stream
    }

    func pulses() -> AsyncStream<HeartRateReading> {
        heartVoice?.finish()
        let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
        heartVoice = voice
        return stream
    }

    func find(workoutID: String) async throws -> SavedWorkout? {
        guard HKHealthStore.isHealthDataAvailable(), health.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return nil }
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [workoutID]),
            HKQuery.predicateForObjects(from: .default()),
        ])
        return try await HKSampleQueryDescriptor(predicates: [.workout(mine)], sortDescriptors: [], limit: 1).result(for: health).first
            .map(Self.saved)
    }

    nonisolated private static func saved(_ workout: HKWorkout) -> SavedWorkout {
        SavedWorkout(id: workout.uuid.uuidString.lowercased(), start: workout.startDate, end: workout.endDate)
    }

    func letGo() -> WatchEndedWorkout? {
        // A start that Health answers only now is for nothing.
        turn += 1
        guard let session, let builder else {
            (workoutID, sought) = (nil, nil)
            return nil
        }
        let health = health
        forget(.idle)
        session.end()
        return WatchEndedWorkout(save: { end, route in
            do {
                if let route { await WatchRouteReader.add(route, to: builder, of: health, until: end) }
                try await builder.endCollection(at: max(end, builder.startDate ?? end))
                // Nil on a locked Watch, where it is saved and cannot be read back.
                guard let workout = try await builder.finishWorkout() else { return .noAnswer }
                return .saved(Self.saved(workout))
            } catch { return .refused }
        }, discard: { builder.discardWorkout() })
    }

    func discard() async {
        turn += 1
        let (session, builder) = (session, builder)
        forget(.idle)
        session?.end()
        builder?.discardWorkout()
    }

    // MARK: - Helping the iPhone

    func help(_ kind: WorkoutRecordingKind?, at start: Date) async { await begin(Self.helperID, kind, asking: nil, at: start) }

    func mirror(received: @escaping @MainActor (Data) -> Void, lost: @escaping @MainActor () -> Void) async throws {
        guard let session else { throw HKError(.errorNoData) }
        (self.received, self.lost) = (received, lost)
        try await session.startMirroringToCompanionDevice()
    }

    func send(_ data: Data) async throws {
        guard let session else { throw HKError(.errorNoData) }
        try await session.sendToRemoteWorkoutSession(data: data)
    }

    func discardHelper() async {
        guard session == nil, HKHealthStore.isHealthDataAvailable(),
              let found = try? await health.recoverActiveWorkoutSession(), session == nil else { return }
        let builder = found.associatedWorkoutBuilder()
        guard builder.metadata[HKMetadataKeyExternalUUID] as? String == Self.helperID else { return }
        found.end()
        builder.discardWorkout()
    }

    private func hear(_ data: [Data], from which: ObjectIdentifier) {
        guard session.map(ObjectIdentifier.init) == which else { return }
        for message in data { received?(message) }
    }

    private func disconnected(_ which: ObjectIdentifier) {
        guard session.map(ObjectIdentifier.init) == which else { return }
        lost?()
    }

    private func hold(_ session: HKWorkoutSession, _ builder: HKLiveWorkoutBuilder) {
        self.session = session
        self.builder = builder
        session.delegate = self
        builder.delegate = self
    }

    private func forget(_ state: WatchSessionState) {
        session = nil
        builder = nil
        latest = nil
        (workoutID, sought) = (nil, nil)
        (received, lost) = (nil, nil)
        self.state = state
    }

    /// Ended, and not by this app: another one began a workout of its own.
    private func ended(_ ended: ObjectIdentifier, as state: WatchSessionState) {
        guard session.map(ObjectIdentifier.init) == ended else { return }
        latest = nil
        self.state = state
    }

    private func read(_ pulse: WatchPulse, from builder: ObjectIdentifier) {
        guard self.builder.map(ObjectIdentifier.init) == builder else { return }
        latest = pulse
        heartVoice?.yield(.init(beats: Double(pulse.beatsPerMinute), at: pulse.at))
    }

    private func read(_ metres: Double, at: Date, from builder: ObjectIdentifier) {
        guard self.builder.map(ObjectIdentifier.init) == builder else { return }
        distanceVoice?.yield(.init(metres: metres, at: at, signal: .good))
    }

    private func askToPause(_ asked: ObjectIdentifier) {
        guard session.map(ObjectIdentifier.init) == asked else { return }
        pauseAsked?()
    }
}

extension WatchWorkoutSession: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended || toState == .stopped else { return }
        let which = ObjectIdentifier(workoutSession)
        Task { @MainActor in self.ended(which, as: .takenByAnotherApp) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        let which = ObjectIdentifier(workoutSession)
        Task { @MainActor in self.ended(which, as: .failed) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didGenerate event: HKWorkoutEvent) {
        guard event.type == .pauseOrResumeRequest else { return }
        let which = ObjectIdentifier(workoutSession)
        Task { @MainActor in self.askToPause(which) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        let which = ObjectIdentifier(workoutSession)
        Task { @MainActor in self.hear(data, from: which) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: (any Error)?) {
        let which = ObjectIdentifier(workoutSession)
        Task { @MainActor in self.disconnected(which) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let builder = ObjectIdentifier(workoutBuilder)
        if collectedTypes.contains(Self.way), let read = workoutBuilder.statistics(for: Self.way), let sum = read.sumQuantity() {
            let metres = sum.doubleValue(for: .meter()), at = read.mostRecentQuantityDateInterval()?.end ?? read.endDate
            Task { @MainActor in self.read(metres, at: at, from: builder) }
        }
        let heart = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heart), let read = workoutBuilder.statistics(for: heart),
              let quantity = read.mostRecentQuantity() else { return }
        let beats = quantity.doubleValue(for: .count().unitDivided(by: .minute()))
        let pulse = WatchPulse(beatsPerMinute: Int(beats.rounded()), at: read.mostRecentQuantityDateInterval()?.end ?? Date())
        Task { @MainActor in self.read(pulse, from: builder) }
    }
}

#if DEBUG
/// For tests and photographs: what Health would have done, told in advance.
@MainActor @Observable
final class ScriptedWatchSession: WatchWorkoutKeeping {
    var state = WatchSessionState.idle { didSet { if state != oldValue { stateChanged?() } } }
    var latest: WatchPulse? { didSet { if let latest { heartVoice?.yield(.init(beats: Double(latest.beatsPerMinute), at: latest.at)) } } }
    @ObservationIgnored var stateChanged: (@MainActor () -> Void)?
    @ObservationIgnored var pauseAsked: (@MainActor () -> Void)?
    @ObservationIgnored var willStart: (@MainActor () async -> Void)?
    @ObservationIgnored private var distanceVoice: AsyncStream<DistanceReading>.Continuation?
    @ObservationIgnored private var heartVoice: AsyncStream<HeartRateReading>.Continuation?
    var isRefused = false
    var canRecover = false
    /// Nil saves it under `healthID`.
    var answer: WatchHealthSave?
    /// What Health has already, and whether it can say so.
    var held: SavedWorkout?
    var cannotSay = false
    /// It answers nothing about a finished workout while this is so.
    var hangs = false
    /// Nor about one that begins, nor whether it still has a session.
    var hangsAtStart = false
    @ObservationIgnored private var turn = 0
    static let healthID = "5c0e7a52-0000-4000-8000-00000000a001"
    private(set) var workoutID: String?
    private(set) var run: WorkoutRecordingKind?
    private(set) var startedAt = Date.distantPast
    var isPaused = false
    private(set) var routes: [URL] = []
    private(set) var started: [String] = []
    private(set) var finished = 0
    private(set) var discarded = 0

    /// Health's question, asked before any workout.
    private(set) var asked = 0
    func ask(for run: WorkoutRecordingKind?) async { asked += 1 }
    func start(workoutID: String, run: WorkoutRecordingKind?, at start: Date) async {
        await willStart?()
        started.append(workoutID)
        guard await isStill(workoutID) else { return }
        (self.workoutID, self.run, startedAt, isPaused) = (isRefused ? nil : workoutID, run, start, false)
        state = isRefused ? .refused : .running
        if isRefused { distanceVoice?.yield(.init(metres: 0, at: start, signal: .refused)) }
    }
    func pause() { isPaused = true }
    func resume() { isPaused = false }
    func distances() -> AsyncStream<DistanceReading> {
        let (stream, voice) = AsyncStream.makeStream(of: DistanceReading.self)
        distanceVoice = voice
        return stream
    }
    func pulses() -> AsyncStream<HeartRateReading> {
        let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
        heartVoice = voice
        return stream
    }
    /// The wrist has measured this much since START.
    func measure(_ metres: Double, at: Date, signal: DistanceReading.Signal = .good) {
        distanceVoice?.yield(.init(metres: metres, at: at, signal: signal))
    }
    func find(workoutID: String) async throws -> SavedWorkout? {
        await answered()
        if cannotSay { throw CancellationError() }
        return held
    }
    func letGo() -> WatchEndedWorkout? {
        turn += 1
        guard state == .running, workoutID != nil else {
            workoutID = nil
            return nil
        }
        let start = startedAt
        (state, workoutID) = (.idle, nil)
        return WatchEndedWorkout(save: { [self] end, route in
            finished += 1
            if let route { routes.append(route) }
            await answered()
            return answer ?? .saved(.init(id: Self.healthID, start: start, end: end))
        }, discard: { [self] in discarded += 1 })
    }
    private func answered() async { while hangs { try? await Task.sleep(for: .milliseconds(5)) } }
    /// Waits for Health's answer about this workout. False when it was let go of meanwhile, or another began.
    private func isStill(_ id: String) async -> Bool {
        turn += 1
        let own = turn
        workoutID = id
        while hangsAtStart { try? await Task.sleep(for: .milliseconds(5)) }
        return own == turn
    }
    func discard() async {
        turn += 1
        discarded += 1
        (state, workoutID) = (.idle, nil)
    }
    /// The app has closed. What Apple still has is what `recover` finds.
    func appClosed() { (state, workoutID) = (.idle, nil) }
    func recover(workoutID: String) async -> Bool {
        guard self.workoutID == nil || self.workoutID == workoutID, await isStill(workoutID) else { return false }
        self.workoutID = canRecover ? workoutID : nil
        if canRecover { state = .running } else { distanceVoice?.yield(.init(metres: 0, at: startedAt, signal: .refused)) }
        return canRecover
    }

    // MARK: - Helping the iPhone

    /// What it was asked to help with, in order. Nil is a lift.
    private(set) var helped: [WorkoutRecordingKind?] = []
    private(set) var mirrored = 0
    var cannotMirror = false
    /// Apple says neither that the iPhone has the session nor that it has not.
    var mirrorIsSilent = false
    /// Health's question is open for this long.
    @ObservationIgnored var whileAsked: (@MainActor () async -> Void)?
    /// What went to the iPhone.
    private(set) var told: [Data] = []
    /// A helper's session was going when the app closed.
    var hasHelper = false
    @ObservationIgnored private var received: (@MainActor (Data) -> Void)?
    @ObservationIgnored private var lost: (@MainActor () -> Void)?

    func help(_ kind: WorkoutRecordingKind?, at start: Date) async {
        helped.append(kind)
        await whileAsked?()
        startedAt = start
        state = isRefused ? .refused : .running
    }
    func mirror(received: @escaping @MainActor (Data) -> Void, lost: @escaping @MainActor () -> Void) async throws {
        mirrored += 1
        if cannotMirror { throw CancellationError() }
        (self.received, self.lost) = (received, lost)
        if mirrorIsSilent { try await Task.sleep(for: .seconds(86_400)) }
    }
    func send(_ data: Data) async throws { told.append(data) }
    func discardHelper() async { if hasHelper { (hasHelper, discarded) = (false, discarded + 1) } }
    /// The iPhone says this, and then it cannot be heard.
    func hear(_ state: BesideState) { if let data = state.data { received?(data) } }
    func loseLink() { lost?() }
}
#endif
