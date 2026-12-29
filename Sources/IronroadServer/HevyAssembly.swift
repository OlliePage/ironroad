import Foundation
import HevyKit
import IronroadCore
import Logging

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
        let processor = ScoringWorkoutProcessor(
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
}
