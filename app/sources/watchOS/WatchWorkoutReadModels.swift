import Combine
import Foundation
import IronroadCore

/// A validated last-successful Watch read. Ownership includes the complete saved
/// configuration generation; disk identity excludes the notification-write key.
@MainActor
final class WatchScopedRead<Value: Codable & Sendable>: ObservableObject {
    @Published private(set) var value: Value?
    @Published private(set) var isLoading = false
    @Published private(set) var failure: WatchReadFailure?
    @Published private(set) var lastSuccessfulUpdate: Date?
    /// When the server was asked for `value`, which tells how things stood then
    /// and not when the answer came in. Nil for what an earlier launch saved.
    @Published private(set) var lastSuccessfulReadStartedAt: Date?
    /// A cached read can settle the order of two outfits, never acknowledge a new action.
    private(set) var observedAt: Date?
    @Published private(set) var cacheError: String?
    /// The server has answered since this began or the connection changed.
    /// Until then `value` is what an earlier launch saved.
    private(set) var hasAnswered = false
    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<Value>
    private let cacheContext: String
    private let validate: @Sendable (Value) throws -> Void
    private let request: @Sendable (URL, String) async throws -> Value
    private let now: @Sendable () -> Date
    private var identity: ReadRequestIdentity?
    private var generation = 0
    private var observation: AnyCancellable?

    init(settings: ConnectionSettings, cache: ReadSnapshotCache<Value>, cacheContext: String = "",
         validate: @escaping @Sendable (Value) throws -> Void,
         now: @escaping @Sendable () -> Date = Date.init,
         request: @escaping @Sendable (URL, String) async throws -> Value) {
        self.settings = settings
        self.cache = cache
        self.cacheContext = cacheContext
        self.validate = validate
        self.request = request
        self.now = now
        configurationDidChange()
        observation = settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version: version)
        }
    }

    func refresh() async {
        guard !Task.isCancelled else { return }
        configurationDidChange()
        guard let configuration = settings.configuration else {
            failure = .connectionRequired
            return
        }
        generation &+= 1
        let owner = generation
        let scope = ReadRequestIdentity.current(settings)
        let startedAt = now()
        isLoading = true
        defer { if owner == generation { isLoading = false } }
        do {
            let payload = try await request(configuration.url, configuration.key)
            guard accepts(owner, scope) else { return }
            try validate(payload)
            hasAnswered = true
            value = payload
            failure = nil
            let date = now()
            lastSuccessfulUpdate = date
            lastSuccessfulReadStartedAt = startedAt
            observedAt = startedAt
            do {
                try cache.save(payload, at: date, scope: diskScope(scope), observedAt: startedAt)
                cacheError = nil
            } catch { cacheError = ReadSnapshotCacheError.cannotSave.localizedDescription }
        } catch {
            guard accepts(owner, scope) else { return }
            failure = WatchReadFailure(error)
        }
    }

    func cancelRefresh() { generation &+= 1; isLoading = false }

    func configurationDidChange(version: Int? = nil) {
        let next = ReadRequestIdentity.current(settings, version: version)
        guard next != identity else { return }
        let changesScope = next.scope != identity?.scope
        identity = next
        cancelRefresh()
        guard changesScope else { return }
        hasAnswered = false
        observedAt = nil
        value = nil; failure = nil; lastSuccessfulUpdate = nil; lastSuccessfulReadStartedAt = nil; cacheError = nil
        guard next.scope != "unconfigured" else { return }
        do {
            if let saved = try cache.load(scope: diskScope(next)) {
                try validate(saved.value)
                value = saved.value
                lastSuccessfulUpdate = saved.savedAt
                observedAt = saved.observedAt ?? saved.savedAt
            }
        } catch { cacheError = ReadSnapshotCacheError.unreadable.localizedDescription }
    }

    var valueInCurrentScope: Value? {
        identity?.scope == ReadRequestIdentity.current(settings).scope ? value : nil
    }

    private func accepts(_ owner: Int, _ scope: ReadRequestIdentity) -> Bool {
        !Task.isCancelled && generation == owner && identity == scope && scope == .current(settings)
    }

    private func diskScope(_ identity: ReadRequestIdentity) -> String {
        cacheContext.isEmpty ? identity.scope : identity.scope + ":" + cacheContext
    }
}

@MainActor
final class WatchWorkoutListViewModel: ObservableObject {
    var workouts: [WorkoutSummaryPayload] {
        (read.value?.workouts ?? []).sorted {
            if $0.endedAt != $1.endedAt { return $0.endedAt > $1.endedAt }
            return $0.id > $1.id
        }
    }
    /// Lifts the server cannot pay until the player has said what they weigh.
    var waiting: [WaitingWorkoutPayload] { read.value?.waiting ?? [] }
    var isLoading: Bool { read.isLoading }
    var errorMessage: String? { read.failure?.message }
    var hasLoadedOnce: Bool { read.value != nil }
    var lastSuccessfulUpdate: Date? { read.lastSuccessfulUpdate }
    var cacheError: String? { read.cacheError }
    private let read: WatchScopedRead<WorkoutListPayload>
    private var observation: AnyCancellable?

    init(settings: ConnectionSettings, cache: ReadSnapshotCache<WorkoutListPayload> = .history(),
         now: @escaping @Sendable () -> Date = Date.init,
         request: @escaping @Sendable (URL, String) async throws -> WorkoutListPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).workouts()
         }) {
        read = .init(settings: settings, cache: cache, validate: ReadPayloadValidation.workouts,
                     now: now, request: request)
        observation = read.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    func refresh() async { await read.refresh() }
    func cancelRefresh() { read.cancelRefresh() }
    func configurationDidChange(version: Int? = nil) { read.configurationDidChange(version: version) }
}

@MainActor
final class WatchWorkoutDetailViewModel: ObservableObject {
    var detail: WorkoutDetailPayload? { read.value }
    var isLoading: Bool { read.isLoading }
    var errorMessage: String? { read.failure?.message }
    var lastSuccessfulUpdate: Date? { read.lastSuccessfulUpdate }
    var cacheError: String? { read.cacheError }
    private let read: WatchScopedRead<WorkoutDetailPayload>
    private var observation: AnyCancellable?

    init(workoutID: String, settings: ConnectionSettings, rootURL: URL? = nil,
         request: @escaping @Sendable (URL, String, String) async throws -> WorkoutDetailPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).workout(id: $2)
         }) {
        let validate: @Sendable (WorkoutDetailPayload) throws -> Void = { value in
            guard value.id == workoutID else { throw SkillsAPIError.malformedResponse }
            try WatchWorkoutReadValidation.detail(value)
        }
        read = .init(settings: settings,
            cache: .init(kind: "watch-workout", rootURL: rootURL, validate: validate),
            cacheContext: "workout:" + workoutID, validate: validate,
            request: { try await request($0, $1, workoutID) })
        observation = read.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    func refresh() async { await read.refresh() }
    func cancelRefresh() { read.cancelRefresh() }
    func configurationDidChange(version: Int? = nil) { read.configurationDidChange(version: version) }
}

/// A workout detail with no exercise list. A Health session never has one by
/// design, so it must not read as old history.
enum WatchWorkoutDetailCopy {
    static func emptyExercisePanel(workoutID: String, detailMessage: String?) -> (title: String, message: String) {
        // Stage 5, Task 4: an activity id (Hevy-held or Health-only) is
        // never old history — checked ahead of the derived-award branch so
        // it is never mistaken for one. In practice a Hevy-held activity's
        // own detail never reaches this panel (its receipt sits inside its
        // workout instead, owner decision 6, and its own `workout(id:)`
        // read carries no `activity`), but the id-based check stays correct
        // defensively either way.
        if ActivityAwards.isActivityAwardID(workoutID) {
            return ("RECORDED ACTIVITY", detailMessage ?? "Recorded activity. See its full receipt above.")
        }
        if DerivedAwards.isDerivedAwardID(workoutID) {
            return ("RECORDED IN APPLE HEALTH",
                    detailMessage ?? "Scored from what Apple Health recorded. There is no set list for this session.")
        }
        return ("SUMMARY SAVED",
                detailMessage ?? "This workout predates detailed set history. Its awarded XP is still included.")
    }
}

/// The line under a workout's title, on its row and on its own page.
enum WatchWorkoutMetadata {
    /// An entry with no Hevy workout behind it has no exercises to count. The
    /// row has room for one fact after the date: how long it was, or else the
    /// app that recorded it.
    static func row(_ workout: WorkoutSummaryPayload) -> String {
        let date = workout.endedAt.formatted(
            .dateTime.day().month(.abbreviated)
        ).uppercased()
        if ActivityReceipts.recordingApp(entryID: workout.id) != nil {
            let fact = length(startedAt: workout.startedAt, endedAt: workout.endedAt)
                ?? ActivityReceipts.appName(for: workout.logBadge ?? LogBadge(entryID: workout.id)).uppercased()
            return "\(date) | \(fact)"
        }
        let noun = workout.exerciseCount == 1 ? "EXERCISE" : "EXERCISES"
        return "\(date) | \(workout.exerciseCount) \(noun)"
    }

    static func page(startedAt: Date?, endedAt: Date) -> String {
        let date = endedAt.formatted(
            .dateTime.day().month(.abbreviated).hour().minute()
        ).uppercased()
        guard let minutes = length(startedAt: startedAt, endedAt: endedAt) else { return date }
        return "\(date) | \(minutes)"
    }

    /// Nil under a minute: an older Apple Health award stores its end as its
    /// start, and "0 MIN" would read as a fault.
    private static func length(startedAt: Date?, endedAt: Date) -> String? {
        guard let startedAt, endedAt.timeIntervalSince(startedAt) >= 60 else { return nil }
        return "\(Int(endedAt.timeIntervalSince(startedAt) / 60)) MIN"
    }
}

enum WatchWorkoutReadValidation {
    static func detail(_ value: WorkoutDetailPayload) throws {
        let sets = value.exercises.flatMap(\.sets)
        let totals = [value.totalXP] + value.exercises.map(\.totalXP) + sets.map(\.totalXP)
        let awards = value.attributions + value.exercises.flatMap(\.attributions) + sets.flatMap(\.attributions)
        let metrics = sets.flatMap { [$0.weightKilograms, $0.repetitions, $0.distanceMetres,
                                     $0.durationSeconds, $0.rpe].compactMap { $0 } }
        guard !value.id.isEmpty,
              [value.startedAt, value.endedAt].compactMap({ $0 })
                .allSatisfy({ $0.timeIntervalSinceReferenceDate.isFinite }),
              totals.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < Double(Int.max) }),
              awards.allSatisfy({ $0.xp.isFinite && $0.xp >= 0 && $0.xp < Double(Int.max) }),
              metrics.allSatisfy({ $0.isFinite && abs($0) < Double(Int.max) }),
              Set(value.exercises.map(\.index)).count == value.exercises.count,
              value.exercises.allSatisfy({ Set($0.sets.map(\.index)).count == $0.sets.count }) else {
            throw SkillsAPIError.malformedResponse
        }
    }
}
