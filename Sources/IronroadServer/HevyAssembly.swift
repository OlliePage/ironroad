import Foundation
import HevyKit
import IronroadCore
import Logging
import ServiceLifecycle

/// What scores one player's workouts, and the queue that feeds it.
struct HevyScoring: Sendable {
    let processor: ScoringWorkoutProcessor
    let ingest: WebhookIngestService
}

/// The stores that are tied to one player. The rest are given the player with
/// each question.
public struct PlayerHevyStores: Sendable {
    public let ingestLedger: any IngestLedger
    public let workoutScores: any WorkoutScoreStore

    public init(ingestLedger: any IngestLedger, workoutScores: any WorkoutScoreStore) {
        self.ingestLedger = ingestLedger
        self.workoutScores = workoutScores
    }
}

/// One gate for each player. Somebody with a Hevy of their own has two queues,
/// that one's and the lifts they log in Ironroad, and no two of their workouts
/// may be scored at once, whichever queue each is in.
private final class ScoringGates: @unchecked Sendable {
    private let lock = NSLock()
    private var gates: [UserID: ScoringSerializationGate] = [:]

    func gate(for player: UserID) -> ScoringSerializationGate {
        lock.withLock {
            if let gate = gates[player] { return gate }
            let gate = ScoringSerializationGate()
            gates[player] = gate
            return gate
        }
    }
}

/// Makes what reads and scores one player's Hevy. The owner's set and every
/// other player's come from here, so that both keep the same rules.
struct HevyAssembly: Sendable {
    let stores: ServerStores
    let settings: ServerSettings
    /// The server's own player, whose weight is the one in its settings.
    let ownPlayer: UserID
    /// Has the diaries judged after each score, when there is a push to send.
    let judgesDiaries: Bool
    let mixingEnabled: Bool
    let outfits: OutfitLadder?
    let meter: UsageMeter?
    let now: @Sendable () -> Date
    let logger: Logger
    private let gates = ScoringGates()

    func scoring(
        for player: UserID, with own: PlayerHevyStores, templates: any ExerciseTemplateProviding, runner: any BackgroundRunner,
        fetchWorkout: @escaping WorkoutImportService.FetchWorkout, copyingTo devServer: DevServer? = nil
    ) -> HevyScoring {
        let (stores, settings, ownPlayer, now) = (self.stores, self.settings, self.ownPlayer, self.now)
        let handOff = devServer.map { _ in WorkoutHandOff() }
        let dev: any DevForwarding
        if let devServer, let handOff {
            dev = DevServerClient(
                configuration: devServer.configuration, webhookPath: DevServerConfiguration.webhookPath,
                transport: devServer.transport, workoutSource: { try await handOff.take($0) }, logger: logger)
        } else {
            dev = NoDevServer()
        }
        // Without a dev server this is the fetch it was given, and nothing is held.
        let fetchFromHevy = handOff?.keeping(fetchWorkout) ?? fetchWorkout
        // Scoring alone reads both. The importers below ask Hevy what Hevy has.
        let fetchToScore: @Sendable (String) async throws -> HevyWorkout = { workoutID in
            guard LoggedWorkouts.isLoggedHere(workoutID: workoutID) else { return try await fetchFromHevy(workoutID) }
            guard let kept = try await stores.loggedWorkouts?.stored(workoutID: workoutID, for: player) else {
                throw LoggedWorkoutNotStored(workoutID: workoutID)
            }
            return LoggedWorkoutAdapter.workout(kept.submission, startedAt: kept.startedAt, endedAt: kept.endedAt)
        }
        // Bound to a typed local first, not written as a ternary in the call
        // below: the compiler cannot infer the closure's type through one there.
        let diaryMaterialise: (@Sendable (Date) async throws -> Void)?
        if judgesDiaries {
            diaryMaterialise = { date in
                guard let diaries = stores.diaries else { return }
                _ = try await diaries.diaries(at: date, for: player)
            }
        } else {
            diaryMaterialise = nil
        }
        var processor = ScoringWorkoutProcessor(
            fetchWorkout: fetchToScore,
            templates: templates,
            scoreStore: own.workoutScores,
            configuration: BodyweightConfiguration(bodyMassKilograms: settings.bodyMassKilograms),
            scoringVersion: settings.scoringVersion,
            bodyMassKilogramsAt: { date in
                guard let provider = stores.bodyMassProvider else {
                    guard player == ownPlayer else { throw WorkoutScoring.Error.bodyMassRequired }
                    return settings.bodyMassKilograms
                }
                guard let reading = try await provider.bodyMass(on: date, for: player) else {
                    throw WorkoutScoring.Error.bodyMassRequired
                }
                return reading.kilograms
            },
            isRepeat: { workoutID, interval, sets in
                let isRepeat = try await stores.loggedWorkouts?.markRepeat(
                    workoutID: workoutID, sharing: interval, sets: sets, at: now(), for: player) ?? false
                // Not scored, so there is nothing to copy.
                if isRepeat { await handOff?.drop(workoutID) }
                return isRepeat
            },
            leavesOut: { workoutID, endedAt in
                guard let sources = stores.workoutSources, try await !sources.hevy(for: player).wasOn(at: endedAt) else { return false }
                try await sources.leaveOut(workoutID: workoutID, endedAt: endedAt, at: now(), for: player)
                // Nor here.
                await handOff?.drop(workoutID)
                return true
            },
            clueScrollRules: settings.clueScrollRules,
            mixingEnabled: mixingEnabled,
            outfits: outfits,
            logger: logger,
            diaryMaterialise: diaryMaterialise
        )
        processor.serialization = gates.gate(for: player)
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: settings.webhookSecret),
            ledger: own.ingestLedger,
            processor: MeteredWorkoutProcessor(
                processor: handOff.map { HandingOffProcessor(processor: processor, handOff: $0) } ?? processor,
                meter: meter, user: player),
            archive: FileRawBodyArchive(directory: settings.archiveDirectory, now: now),
            runner: runner,
            dev: dev,
            logger: logger,
            now: now
        )
        return HevyScoring(processor: processor, ingest: ingest)
    }

    func retry(_ scoring: HevyScoring) -> FailedWorkoutRetryService {
        FailedWorkoutRetryService(ingest: scoring.ingest, interval: settings.failedIngestRetryInterval, logger: logger)
    }

    func workoutImport(
        for player: UserID, store: any WorkoutImportStore, scoring: HevyScoring,
        fetchWorkouts: @escaping WorkoutImportService.FetchPage, fetchWorkout: @escaping WorkoutImportService.FetchWorkout
    ) -> WorkoutImportService {
        WorkoutImportService(
            store: store, user: player, fetchPage: fetchWorkouts,
            fetchWorkout: fetchWorkout,
            submit: { await scoring.ingest.submitDiscoveredWorkout(workoutID: $0) },
            constants: WorkoutImportConstants(intervalSeconds:
                settings.workoutImportIntervalSeconds > 0
                    ? TimeInterval(settings.workoutImportIntervalSeconds)
                    : WorkoutImportConstants.default.intervalSeconds),
            now: now, meter: meter, logger: logger
        )
    }

    func liftHistoryImport(
        for player: UserID, store: any LiftHistoryImportStore,
        fetchWorkouts: @escaping WorkoutImportService.FetchPage, fetchWorkout: @escaping WorkoutImportService.FetchWorkout
    ) -> LiftHistoryImportService {
        LiftHistoryImportService(
            store: store, user: player, fetchPage: fetchWorkouts,
            fetchWorkout: fetchWorkout, now: now, meter: meter,
            rescans: { [stores] in try await stores.workoutSources?.hevy(for: player).isOn ?? true }, logger: logger
        )
    }

    func reconciliation(
        for player: UserID, store: any ReconciliationStore, scoring: HevyScoring,
        fetchWorkoutEvents: @escaping HevyCalls.FetchWorkoutEvents
    ) -> WorkoutReconciliationService {
        let processor = scoring.processor
        return WorkoutReconciliationService(
            store: store,
            user: player,
            fetchEvents: { since, page, pageSize in
                try await fetchWorkoutEvents(since, page, pageSize)
            },
            applyRevision: { revision, at in
                switch revision.kind {
                case .edited:
                    _ = try await processor.reingest(workoutID: revision.workoutID, causeKey: revision.causeKey, at: at)
                case .deleted:
                    _ = try await processor.markDeleted(workoutID: revision.workoutID, causeKey: revision.causeKey, at: at)
                case .unscored:
                    break // Discovery belongs to the common ingest queue.
                }
            },
            interval: settings.workoutReconciliationInterval,
            now: now,
            meter: meter,
            hevy: { [stores] in try await stores.workoutSources?.hevy(for: player) ?? HevySwitch() },
            logger: logger
        )
    }

    /// Everything for a player who gave their own key. The three settings that
    /// switch the owner's importers off switch theirs off too.
    func work(for reader: HevyConnections.Reader, with own: PlayerHevyStores) -> PlayerHevyWork {
        let (player, calls, stores, now) = (reader.user, reader.calls, self.stores, self.now)
        let runner = DetachedBackgroundRunner()
        let templates = stores.playerTemplates.reading { _ in reader.templates }
        let scoring = self.scoring(for: player, with: own, templates: templates.provider(for: player), runner: runner,
                                   fetchWorkout: calls.workout)
        var services: [any Service] = [retry(scoring)]
        var connect: @Sendable () async throws -> Void = {}
        if let store = stores.workoutImport, settings.workoutImportIntervalSeconds > 0 {
            connect = { _ = try await store.connect(at: now(), for: player) }
            services.append(workoutImport(for: player, store: store, scoring: scoring,
                                          fetchWorkouts: calls.workouts, fetchWorkout: calls.workout))
        }
        if let store = stores.liftHistoryImport, settings.liftHistoryImportEnabled {
            services.append(liftHistoryImport(for: player, store: store, fetchWorkouts: calls.workouts, fetchWorkout: calls.workout))
        }
        if let store = stores.reconciliation, settings.workoutReconciliationInterval > .zero {
            services.append(reconciliation(for: player, store: store, scoring: scoring, fetchWorkoutEvents: calls.workoutEvents))
        }
        return PlayerHevyWork(scoring: scoring, runner: runner, user: player, connect: connect, services: services, logger: logger)
    }
}
