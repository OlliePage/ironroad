import CoreLocation
import Foundation
import HealthKit
import IronroadCore
import Observation

/// Records a run, a walk, a ride, a swim or a row with Apple Health on this iPhone. Health holds the
/// session, the heart rate and the calories; the distance and the route are
/// Ironroad's, so Health shows the figure the player saw.
@available(iOS 26.0, *)
@MainActor @Observable
final class AppleWorkoutRecorder: NSObject, WorkoutRecorder {
    private(set) var state = WorkoutRecorderState.idle

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private let heart: SessionHeartRateSource
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    /// Whose session it is. Nil with none in hand, and for one taken up again that does not say.
    @ObservationIgnored private var workoutID: String?
    /// Goes up with every start and every end, so that a session Apple gives back late is not taken for the next run's.
    @ObservationIgnored private var turn = 0

    /// As Health has them: what it calls the workout, and what it keeps its distance as. A stretch goes nowhere.
    nonisolated private static func types(_ activity: ActivityType) -> (workout: HKWorkoutActivityType, distance: HKQuantityType?) {
        switch activity {
        case .walking: (.walking, HKQuantityType(.distanceWalkingRunning))
        case .cycling: (.cycling, HKQuantityType(.distanceCycling))
        case .swimming: (.swimming, HKQuantityType(.distanceSwimming))
        case .rowing: (.rowing, HKQuantityType(.distanceRowing))
        case .stretching: (.flexibility, nil)
        default: (.running, HKQuantityType(.distanceWalkingRunning))
        }
    }

    init(heart: SessionHeartRateSource) {
        self.heart = heart
        super.init()
    }

    /// Asks for what a run writes, and for the heart rate other devices put there.
    /// Its own workouts and routes an app may always read back, and Health shows
    /// its sheet only for what it has not asked about.
    /// A ride's distance is asked for when a ride is first started, and not before. A swim's and a row's are too, and the watts of a ride indoors.
    func ask(for kind: WorkoutRecordingKind) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        var writes: Set<HKSampleType> = [.workoutType(), HKQuantityType(.activeEnergyBurned)]
        if let distance = Self.types(kind.activity).distance {
            writes.insert(HKSeriesType.workoutRoute())
            writes.insert(distance)
        }
        if kind.activity == .cycling, kind.isIndoor { writes.insert(HKQuantityType(.cyclingPower)) }
        await store.ask(toShare: writes, read: [SessionHeartRateSource.type])
    }

    private var isAllowed: Bool { HKHealthStore.isHealthDataAvailable() && store.authorizationStatus(for: .workoutType()) == .sharingAuthorized }

    // MARK: - While it runs

    func start(kind: WorkoutRecordingKind, workoutID: String, at: Date) async {
        turn += 1
        (session, builder, self.workoutID) = (nil, nil, workoutID)
        guard isAllowed else { return state = .lost(.refused) }
        state = .running
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: Self.configuration(kind))
            let builder = session.associatedWorkoutBuilder()
            take(session, builder, kind.activity)
            session.startActivity(with: at)
            try await builder.beginCollection(at: at)
            // At once, so that a session taken up after a crash says whose it is.
            try await builder.addMetadata(Self.metadata(kind, workoutID))
        } catch {
            if self.workoutID == workoutID { lose(error) }
        }
    }

    private static func configuration(_ kind: WorkoutRecordingKind) -> HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = types(kind.activity).workout
        configuration.locationType = kind.isIndoor ? .indoor : .outdoor
        return configuration
    }

    nonisolated private static func metadata(_ kind: WorkoutRecordingKind, _ workoutID: String) -> [String: Any] {
        var metadata: [String: Any] = [HKMetadataKeyExternalUUID: workoutID, HKMetadataKeyIndoorWorkout: kind.isIndoor]
        if kind.activity == .swimming {
            metadata[HKMetadataKeySwimmingLocationType] = (kind.isIndoor ? HKWorkoutSwimmingLocationType.pool : .openWater).rawValue
        }
        return metadata
    }

    /// `activity` is nil for one taken up again, which says itself what it is.
    private func take(_ session: HKWorkoutSession, _ builder: HKLiveWorkoutBuilder, _ activity: ActivityType? = nil) {
        let source = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: session.workoutConfiguration)
        // Ours goes in at the end. With both, Health would add them together.
        let kinds = [ActivityType.running, .walking, .cycling, .swimming, .rowing, .stretching]
        let mine = activity ?? kinds.first { Self.types($0).workout == session.workoutConfiguration.activityType } ?? .running
        if let distance = Self.types(mine).distance { source.disableCollection(for: distance) }
        if mine == .cycling { source.disableCollection(for: HKQuantityType(.cyclingPower)) }
        builder.dataSource = source
        builder.delegate = heart
        session.delegate = self
        (self.session, self.builder) = (session, builder)
    }

    private func lose(_ error: any Error) {
        let isAnother = (error as? HKError)?.code == .errorAnotherWorkoutSessionStarted
        state = .lost(isAnother ? .anotherApp : .failed)
    }

    func pause(at: Date) {
        guard state == .running else { return }
        session?.pause()
        state = .paused
    }

    func resume(at: Date) {
        guard state == .paused else { return }
        session?.resume()
        state = .running
    }

    func recover() async -> Bool {
        if session == nil { await takeUp() }
        return session != nil
    }

    /// Another run may begin while Apple looks for the session, and then it keeps its own.
    private func takeUp() async {
        let own = turn
        guard isAllowed, let found = try? await store.recoverActiveWorkoutSession(), own == turn, session == nil else { return }
        let builder = found.associatedWorkoutBuilder()
        take(found, builder)
        workoutID = builder.metadata[HKMetadataKeyExternalUUID] as? String ?? workoutID
        state = found.state == .paused ? .paused : .running
    }

    /// Whether what is in hand is this run's. One taken up again that does not say whose it is can only be.
    private func isOf(_ id: String) -> Bool { workoutID == nil || workoutID == id }

    // MARK: - The end

    func finish(_ figures: RecordedFigures, at end: Date) async -> WorkoutRecorderSave {
        let live = await letGo(of: figures.workoutID, at: end)
        guard isAllowed else { return .refused }
        do {
            // It may have been saved just before the app closed.
            if let there = try await saved(figures.workoutID) { return .saved(there) }
        } catch {
            // It cannot say whether it has it, and must never have it twice.
            return .noAnswer
        }
        let builder: HKWorkoutBuilder = live ?? HKWorkoutBuilder(healthStore: store, configuration: Self.configuration(figures.kind), device: .local())
        do {
            if live == nil { try await begin(builder, figures, end) }
            // Each is a permission of its own, and a no costs only itself.
            if let samples = Self.samples(figures, end) { try? await builder.addSamples(samples) }
            let watts = figures.power.map {
                HKQuantitySample(type: HKQuantityType(.cyclingPower), quantity: HKQuantity(unit: .watt(), doubleValue: $0.watts), start: $0.start, end: $0.end)
            }
            if !watts.isEmpty { try? await builder.addSamples(watts) }
            await addRoute(figures.routeFile, to: builder, end)
            try await builder.endCollection(at: end)
            // Nil on a locked iPhone, where it is saved and cannot be read back.
            guard let workout = try await builder.finishWorkout() else { return .noAnswer }
            return .saved(SavedWorkout(id: workout.uuid.uuidString.lowercased(), start: workout.startDate, end: workout.endDate))
        } catch {
            builder.discardWorkout()
            return .refused
        }
    }

    /// Ends this run's session, before Health is asked anything, and gives what it collected. A run that has begun since keeps its own.
    private func letGo(of id: String, at end: Date) async -> HKLiveWorkoutBuilder? {
        guard isOf(id) else { return nil }
        // The app may have closed after Save.
        if session == nil { await takeUp() }
        guard isOf(id) else { return nil }
        let builder = builder, isLive = builder?.metadata[HKMetadataKeyExternalUUID] as? String == id
        if isLive { session?.stopActivity(with: end) }
        leave()
        return isLive ? builder : nil
    }

    private func saved(_ workoutID: String) async throws -> SavedWorkout? {
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [workoutID]),
            HKQuery.predicateForObjects(from: .default()),
        ])
        return try await HKSampleQueryDescriptor(predicates: [.workout(mine)], sortDescriptors: [], limit: 1).result(for: store).first
            .map { SavedWorkout(id: $0.uuid.uuidString.lowercased(), start: $0.startDate, end: $0.endDate) }
    }

    /// Apple did not keep its session, or never gave one, so it is written from what Ironroad knows.
    private func begin(_ builder: HKWorkoutBuilder, _ figures: RecordedFigures, _ end: Date) async throws {
        try await builder.beginCollection(at: figures.clock.startedAt)
        try await builder.addMetadata(Self.metadata(figures.kind, figures.workoutID))
        let events = figures.clock.pauses(until: end).flatMap { pause in
            [HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: pause.start, duration: 0), metadata: nil),
             HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: pause.end, duration: 0), metadata: nil)]
        }
        if !events.isEmpty { try await builder.addWorkoutEvents(events) }
    }

    /// One for each ten seconds that went anywhere. Together they are the whole distance.
    private static func samples(_ figures: RecordedFigures, _ end: Date) -> [HKSample]? {
        guard let metres = figures.metres, metres > 0, let type = types(figures.kind.activity).distance else { return nil }
        let start = figures.clock.startedAt, step = Double(ActivityTrackSubmission.stepSeconds)
        func sample(_ metres: Double, _ from: Date, _ to: Date, _ metadata: [String: Any]? = nil) -> HKSample {
            HKQuantitySample(type: type, quantity: HKQuantity(unit: .meter(), doubleValue: metres), start: from, end: to, metadata: metadata)
        }
        guard !figures.track.isEmpty else { 
            return [sample(metres, start, end, end.timeIntervalSince(start) < step ? nil : [HKMetadataKeyWasUserEntered: true])]
        }
        var samples: [HKSample] = [], sum = 0.0, from = start
        for (index, total) in figures.track.enumerated() {
            let to = start.addingTimeInterval(Double(index + 1) * step)
            guard to < end, total <= metres else { break }
            if total > sum { samples.append(sample(total - sum, from, to)) }
            (sum, from) = (total, to)
        }
        if metres > sum { samples.append(sample(metres - sum, from, end)) }
        return samples
    }

    private func addRoute(_ file: URL?, to builder: HKWorkoutBuilder, _ end: Date) async {
        guard let file, let route = RouteFile(url: file).read(), !route.fixes.isEmpty,
              store.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized,
              let line = builder.seriesBuilder(for: HKSeriesType.workoutRoute()) as? HKWorkoutRouteBuilder else { return }
        let places = route.fixes.filter { $0.at <= end }.map { fix in
            let place = route.start.place(of: fix)
            return CLLocation(coordinate: .init(latitude: place.latitude, longitude: place.longitude), altitude: 0,
                              horizontalAccuracy: fix.accuracy, verticalAccuracy: -1, course: -1, speed: fix.speed ?? -1, timestamp: fix.at)
        }
        try? await line.insertRouteData(places)
    }

    func discard(workoutID id: String) async {
        guard isOf(id) else { return }
        if session == nil { await takeUp() }
        // Another run may have begun meanwhile.
        guard isOf(id) else { return }
        builder?.discardWorkout()
        leave()
    }

    private func leave() {
        turn += 1
        session?.end()
        (session, builder, workoutID) = (nil, nil, nil)
        state = .idle
    }
}

@available(iOS 26.0, *)
extension AppleWorkoutRecorder: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended else { return }
        let id = ObjectIdentifier(workoutSession)
        Task { @MainActor in
            // Ended by nobody here: a second workout app has taken it.
            guard session.map(ObjectIdentifier.init) == id, state == .running || state == .paused else { return }
            state = .lost(.anotherApp)
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        let id = ObjectIdentifier(workoutSession)
        Task { @MainActor in
            guard session.map(ObjectIdentifier.init) == id else { return }
            lose(error)
        }
    }
}
