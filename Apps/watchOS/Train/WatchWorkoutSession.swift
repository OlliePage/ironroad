import Foundation
import HealthKit
import Observation

enum WatchSessionState: Equatable, Sendable { case idle, running, refused, takenByAnotherApp, failed }

/// How Apple Health took the workout.
enum WatchHealthSave: Equatable, Sendable { case saved, refused, noAnswer }

struct WatchPulse: Equatable, Sendable {
    let beatsPerMinute: Int
    let at: Date
    /// A figure older than this is not the player's heart now.
    static let goodFor: TimeInterval = 10
}

/// Apple's workout session, which keeps the app awake on the wrist, reads the
/// heart and saves the workout to Apple Health. A lift never waits for it: with
/// Health refused, or the session lost, every set is logged and saved the same.
@MainActor protocol WatchWorkoutKeeping: AnyObject {
    var state: WatchSessionState { get }
    var latest: WatchPulse? { get }
    var stateChanged: (@MainActor () -> Void)? { get set }
    func start(workoutID: String, at start: Date) async
    func finish(at end: Date) async -> WatchHealthSave
    func discard() async
    /// Takes up the session of this workout that was going when the app closed.
    func recover(workoutID: String) async -> Bool
}

extension WatchWorkoutKeeping {
    func pulse(at now: Date) -> Int? {
        latest.flatMap { (0...WatchPulse.goodFor).contains(now.timeIntervalSince($0.at)) ? $0.beatsPerMinute : nil }
    }
}

@MainActor @Observable
final class WatchWorkoutSession: NSObject, WatchWorkoutKeeping {
    private(set) var state = WatchSessionState.idle {
        didSet { if state != oldValue { stateChanged?() } }
    }
    private(set) var latest: WatchPulse?
    @ObservationIgnored var stateChanged: (@MainActor () -> Void)?
    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    /// Goes up with every start and every end, so that an answer about one session never settles another.
    @ObservationIgnored private var turn = 0

    func start(workoutID: String, at start: Date) async {
        guard session == nil else { return }
        guard HKHealthStore.isHealthDataAvailable() else { return state = .refused }
        turn += 1
        let own = turn
        try? await health.requestAuthorization(toShare: [.workoutType()],
                                               read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)])
        // The player may have discarded it while the question was open.
        guard own == turn, session == nil else { return }
        guard health.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return state = .refused }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        do {
            let session = try HKWorkoutSession(healthStore: health, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: configuration)
            hold(session, builder)
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)
            try await builder.addMetadata([HKMetadataKeyExternalUUID: workoutID])
            if own == turn, state != .takenByAnotherApp { state = .running }
        } catch {
            guard own == turn else { return }
            session?.end()
            forget(.failed)
        }
    }

    func recover(workoutID: String) async -> Bool {
        guard session == nil, HKHealthStore.isHealthDataAvailable() else { return false }
        turn += 1
        let own = turn
        guard let found = try? await health.recoverActiveWorkoutSession(), own == turn, session == nil else { return false }
        let builder = found.associatedWorkoutBuilder()
        guard builder.metadata[HKMetadataKeyExternalUUID] as? String == workoutID else {
            // Of a workout this app no longer has.
            found.end()
            builder.discardWorkout()
            return false
        }
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: found.workoutConfiguration)
        hold(found, builder)
        state = .running
        return true
    }

    /// Ten seconds at most: the workout has been sent already, and the player is waiting for the next page.
    func finish(at end: Date) async -> WatchHealthSave {
        guard let session, let builder else { return .refused }
        forget(.idle)
        session.end()
        return await withTaskGroup(of: WatchHealthSave.self) { group in
            group.addTask {
                do {
                    try await builder.endCollection(at: max(end, builder.startDate ?? end))
                    return try await builder.finishWorkout() == nil ? .refused : .saved
                } catch { return .refused }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return .noAnswer
            }
            defer { group.cancelAll() }
            return await group.next() ?? .noAnswer
        }
    }

    func discard() async {
        turn += 1
        let (session, builder) = (session, builder)
        forget(.idle)
        session?.end()
        builder?.discardWorkout()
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

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heart = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heart), let read = workoutBuilder.statistics(for: heart),
              let quantity = read.mostRecentQuantity() else { return }
        let beats = quantity.doubleValue(for: .count().unitDivided(by: .minute()))
        let pulse = WatchPulse(beatsPerMinute: Int(beats.rounded()), at: read.mostRecentQuantityDateInterval()?.end ?? Date())
        let which = ObjectIdentifier(workoutBuilder)
        Task { @MainActor in self.read(pulse, from: which) }
    }
}

#if DEBUG
/// For tests and photographs: what Health would have done, told in advance.
@MainActor @Observable
final class ScriptedWatchSession: WatchWorkoutKeeping {
    var state = WatchSessionState.idle { didSet { if state != oldValue { stateChanged?() } } }
    var latest: WatchPulse?
    @ObservationIgnored var stateChanged: (@MainActor () -> Void)?
    var isRefused = false
    var canRecover = false
    private(set) var started: [String] = []
    private(set) var finished = 0
    private(set) var discarded = 0

    func start(workoutID: String, at start: Date) async {
        started.append(workoutID)
        state = isRefused ? .refused : .running
    }
    func finish(at end: Date) async -> WatchHealthSave {
        guard state == .running else { return .refused }
        finished += 1
        state = .idle
        return .saved
    }
    func discard() async { discarded += 1; state = .idle }
    func recover(workoutID: String) async -> Bool {
        if canRecover { state = .running }
        return canRecover
    }
}
#endif
