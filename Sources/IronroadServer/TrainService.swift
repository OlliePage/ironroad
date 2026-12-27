import Foundation
import HevyKit
import IronroadCore

/// What the TRAIN tab shows and what a workout needs to begin. It reads: the
/// workout itself is taken by `POST /train/workouts`.
public struct TrainService: Sendable {
    public static let maximumExercises = LoggedWorkoutLimits.exercises
    /// Repetitions to aim for when neither the routine nor last time says.
    static let defaultRepetitions = 8
    /// How far from now figures may be asked for: a workout finished with no
    /// signal is priced at its own end, and a phone's clock may be a little fast.
    static let instants = -86_400.0...120.0

    private let forecasts: XPForecastService
    let workouts: any LoggedWorkoutStore
    private let history: any WorkoutHistoryStore
    private let templates: PlayerExerciseTemplates
    let on: Set<TrainPart>
    private let now: @Sendable () -> Date

    public init(forecasts: XPForecastService, workouts: any LoggedWorkoutStore, history: any WorkoutHistoryStore,
                templates: PlayerExerciseTemplates, parts: Set<TrainPart>, now: @escaping @Sendable () -> Date = Date.init) {
        self.forecasts = forecasts
        self.workouts = workouts
        self.history = history
        self.templates = templates
        on = parts
        self.now = now
    }

    /// Only the owner may train here until friends can (`sh-train-friends`).
    public func parts(for user: UserID) -> TrainParts { TrainParts(user == .owner ? on : []) }

    // MARK: Routines

    /// The one reader of a player's routines. `source` says where one is kept.
    func routines(for user: UserID) async throws -> [(routine: HevyRoutine, folderTitle: String?, source: String)] {
        guard let library = try await forecasts.currentLibrary(for: user)?.library else { return [] }
        return library.folders.flatMap { folder in
            folder.routines.map { (routine: $0, folderTitle: folder.title, source: "hevy") }
        }
    }

    public func home(energy: RecoveryEnergyXPTier?, timeZone: String, for user: UserID) async throws -> TrainHomePayload {
        let parts = parts(for: user)
        guard parts[.lift] else { return TrainHomePayload(schemaVersion: 1, parts: parts) }
        let instant = now()
        let fetchedAt = try await forecasts.currentLibrary(for: user)?.fetchedAt
        let routines = try await routines(for: user)
        let templates = try await templates(of: routines.map(\.routine), for: user)
        var cards: [TrainRoutineCard] = []
        for entry in routines where entry.routine.id != nil {
            cards.append(try await card(entry.routine, folderTitle: entry.folderTitle, source: entry.source, templates: templates, for: user))
        }

        var suggested: TrainRoutineCard?
        let planned = try await forecasts.routineIDPlannedToday(at: instant, timeZone: timeZone, for: user)
        if let card = cards.first(where: { $0.routineID == planned })
            ?? cards.filter({ $0.lastDoneAt != nil }).min(by: { $0.lastDoneAt! < $1.lastDoneAt! }) ?? cards.first,
           let routine = routines.first(where: { $0.routine.id == card.routineID })?.routine {
            let last = try await workouts.lastSets(templateIDs: card.templateIDs, for: user)
            let levels = try await forecasts.levelsInReach(
                [(routine: routine, overrides: Self.overrides(routine, templates: templates, last: last))], templates: templates,
                at: instant, energy: energy, for: user)
            suggested = card.with(inReach: Array(levels[0].prefix(2)))
        }
        // Those never done keep the library's order, after the rest.
        let order = cards.enumerated().sorted {
            ($1.element.lastDoneAt ?? .distantPast, $0.offset) < ($0.element.lastDoneAt ?? .distantPast, $1.offset)
        }
        return TrainHomePayload(schemaVersion: 1, parts: parts, suggested: suggested, routines: order.map(\.element),
                                problem: fetchedAt == nil ? "library_unavailable" : nil, fetchedAt: fetchedAt)
    }

    private func card(_ routine: HevyRoutine, folderTitle: String?, source: String, templates: [String: HevyExerciseTemplate],
                      for user: UserID) async throws -> TrainRoutineCard {
        let id = routine.id ?? "", title = routine.title ?? "Routine"
        let runs = try await workouts.runs(routineID: id, title: title, limit: 3, for: user)
        let lengths = runs.compactMap { run in run.startedAt.map { run.endedAt.timeIntervalSince($0) / 60 } }.sorted()
        let exercises = (routine.exercises ?? []).filter { $0.exerciseTemplateID != nil }
        var weights: [Skill: Double] = [:]
        for exercise in exercises {
            guard let template = exercise.exerciseTemplateID.flatMap({ templates[$0] }) else { continue }
            for (skill, share) in skillShares(of: template) { weights[skill, default: 0] += share * Double(exercise.sets?.count ?? 0) }
        }
        return TrainRoutineCard(
            routineID: id, title: title, folderTitle: folderTitle, source: source, exerciseCount: exercises.count,
            setCount: exercises.reduce(0) { $0 + ($1.sets?.count ?? 0) },
            minutes: lengths.isEmpty ? nil : Int(((lengths[(lengths.count - 1) / 2] + lengths[lengths.count / 2]) / 2).rounded()),
            lastXP: try await xp(of: runs.first, for: user),
            lastDoneAt: runs.first?.endedAt,
            // The skills' own order settles a tie: a sort alone would not keep it.
            skills: Skill.allCases.enumerated().filter { (weights[$1] ?? 0) > 0 }
                .sorted { (-weights[$0.element]!, $0.offset) < (-weights[$1.element]!, $1.offset) }.map(\.element.rawValue),
            templateIDs: Self.unique(exercises.compactMap(\.exerciseTemplateID)), inReach: [])
    }

    /// What the Log says the workout brought: its lifting, the muscle memory on
    /// its tiles, and the runs, rows and rides in it, which are awards of their own.
    private func xp(of run: RoutineRun?, for user: UserID) async throws -> Double? {
        guard let run, let detail = try await history.workout(id: run.workoutID, for: user) else { return nil }
        return detail.totalXP
            + WorkoutSkillTileFigure.bonusXP(attributions: detail.attributions, bonus: detail.bonusAttributions)
            + (detail.activities ?? []).flatMap(\.credited).reduce(0) { $0 + $1.xp }
    }

    private func skillShares(of template: HevyExerciseTemplate) -> [Skill: Double] {
        if let activity = HevyActivityAdapter.activity(of: template) {
            let shares = (try? ActivityScoring.score(ActivityEvidence(activity: activity.type, source: .hevy, activeSeconds: 600),
                                                     version: forecasts.scoringVersion).skillShares) ?? [:]
            let whole = shares.values.reduce(0, +)
            return whole > 0 ? shares.mapValues { $0 / whole } : [:]
        }
        if case .nothing = template.scoring(under: forecasts.scoringVersion.lifting) { return [:] }
        return Dictionary(uniqueKeysWithValues: MuscleGroupAttribution.attribution(for: template).shares.map { ($0.skill, $0.share) })
    }

    // MARK: Starting

    public func start(routineID: String, energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> TrainStartPayload {
        let all = try await routines(for: user)
        guard let routine = all.first(where: { $0.routine.id == routineID })?.routine else {
            throw XPForecastServiceError.routineNotFound
        }
        let templates = try await templates(of: [routine], for: user)
        let exercises = (routine.exercises ?? []).filter { $0.exerciseTemplateID != nil }
        let ids = Self.unique(exercises.compactMap(\.exerciseTemplateID))
        let last = try await workouts.lastSets(templateIDs: ids, for: user)
        let figures = try await figures(ids: ids, templates: templates, last: last, rests: Self.rests([routine] + all.map(\.routine)),
                                        startedAt: nil, at: now(), energy: energy, for: user)
        let title = routine.title ?? "Routine"
        let run = try await workouts.runs(routineID: routineID, title: title, limit: 1, for: user).first
        return TrainStartPayload(
            schemaVersion: 1, routineID: routineID, title: title,
            exercises: exercises.map { exercise in
                let id = exercise.exerciseTemplateID ?? ""
                return .init(templateID: id, title: exercise.title ?? templates[id]?.title ?? "Exercise", notes: exercise.notes,
                             supersetID: Self.whole(exercise.supersetID), restSeconds: Self.whole(exercise.restSeconds),
                             targets: Self.targets(exercise, kind: Self.kind(templates[id]), last: last[id]?.sets ?? []))
            },
            figures: figures, lastXP: try await xp(of: run, for: user))
    }

    /// The routine's sets with the weights offered (`LastTime`). Repetitions are
    /// the routine's, or the bottom of its range, or last time's, or eight.
    private static func targets(_ exercise: HevyRoutineExercise, kind: LiftEntryKind, last: [LoggedSet]) -> [LoggedSet] {
        let planned = (exercise.sets ?? []).map { set in
            LoggedSet(kind: set.type.map(\.rawValue).flatMap { LoggedWorkouts.kinds.contains($0) ? $0 : nil } ?? "normal",
                      weightKilograms: set.weightKg, repetitions: set.plannedRepetitions.flatMap { whole($0) },
                      durationSeconds: set.durationSeconds, distanceMetres: set.distanceMeters)
        }
        let weights = LastTime.offeredWeights(planned, last: last)
        return planned.enumerated().map { index, set in
            // A hold or a run is not counted in repetitions.
            let counted = kind == .timed || kind == .distance ? set.repetitions
                : set.repetitions ?? LastTime.set(index, of: planned, in: last)?.repetitions ?? defaultRepetitions
            return LoggedSet(kind: set.kind, weightKilograms: weights[index], repetitions: counted,
                             durationSeconds: set.durationSeconds, distanceMetres: set.distanceMetres)
        }
    }

    /// The same targets as changes to the routine, which is how the forecast
    /// takes them.
    private static func overrides(_ routine: HevyRoutine, templates: [String: HevyExerciseTemplate],
                                  last: [String: TrainLastSets]) -> [RoutinePlanOverride] {
        (routine.exercises ?? []).enumerated().flatMap { exerciseIndex, exercise -> [RoutinePlanOverride] in
            guard let id = exercise.exerciseTemplateID else { return [] }
            let kind = kind(templates[id])
            return targets(exercise, kind: kind, last: last[id]?.sets ?? []).enumerated().map { setIndex, target in
                RoutinePlanOverride(exerciseIndex: exerciseIndex, setIndex: setIndex, weightKilograms: target.weightKilograms,
                                    // On a hold these would replace its seconds.
                                    repetitions: kind == .timed ? nil : target.repetitions.map(Double.init))
            }
        }
    }

    // MARK: Figures

    /// `at` is when the workout ends, or nothing while it runs. No IDs at all is
    /// allowed: a run needs only the player's own figures.
    public func figures(ids: [String], startedAt: Date?, at: Date?, energy: RecoveryEnergyXPTier?, for user: UserID) async throws
        -> TrainFiguresPayload {
        let ids = Self.unique(ids), today = now()
        guard ids.count <= Self.maximumExercises else { throw XPForecastServiceError.invalidRequest("ids") }
        let instant = at.flatMap { Self.instants.contains($0.timeIntervalSince(today)) ? $0 : nil } ?? today
        return try await figures(
            ids: ids, templates: ids.isEmpty ? [:] : templates.templates(forIDs: ids.sorted(), for: user),
            last: workouts.lastSets(templateIDs: ids, for: user), rests: Self.rests(routines(for: user).map(\.routine)),
            startedAt: startedAt, at: instant, energy: energy, for: user)
    }

    private func figures(ids: [String], templates: [String: HevyExerciseTemplate], last: [String: TrainLastSets], rests: [String: Int],
                         startedAt: Date?, at instant: Date, energy: RecoveryEnergyXPTier?, for user: UserID) async throws
        -> TrainFiguresPayload {
        let (player, scoring) = try await forecasts.scoringFigures(for: ids, templates: templates, startedAt: startedAt, at: instant,
                                                                   energy: energy, for: user)
        return TrainFiguresPayload(player: player, exercises: ids.map { id in
            // An exercise nobody can look up is kept, with nothing to score it by.
            let template = templates[id]
            let movement = CanonicalLiftMovements.entry(for: id)?.movement
                ?? template?.title.map { LiftMovement.parse(title: $0, templateType: template?.type) }
            return TrainExerciseFigures(
                templateID: id, title: template?.title ?? id, shortName: movement?.name, mark: movement?.mark,
                entryKind: Self.kind(template),
                activity: template.flatMap(HevyActivityAdapter.activity(of:)).map { .init(type: $0.type, countsDistance: $0.countsDistance) },
                needsWeight: template?.scoring(under: forecasts.scoringVersion.lifting) == .weightedSetsOnly,
                shares: scoring.exercises.first { $0.id == id }?.attribution ?? [],
                rollingBest: scoring.rollingBests.first { $0.exerciseID == id },
                modifiers: scoring.modifiers.filter { $0.exerciseID == id },
                lastSets: last[id]?.sets ?? [], lastDoneAt: last[id]?.doneAt, restSeconds: rests[id])
        })
    }

    // MARK: Small things

    /// A weight and its repetitions, for a type nobody has taught the app.
    private static func kind(_ template: HevyExerciseTemplate?) -> LiftEntryKind {
        HevyExerciseType(rawValue: template?.type).entryKind ?? .weighted
    }

    private func templates(of routines: [HevyRoutine], for user: UserID) async throws -> [String: HevyExerciseTemplate] {
        let ids = Set(routines.flatMap { ($0.exercises ?? []).compactMap(\.exerciseTemplateID) })
        return ids.isEmpty ? [:] : try await templates.templates(forIDs: ids.sorted(), for: user)
    }

    /// The rest each exercise has in the first of `routines` that gives it one.
    private static func rests(_ routines: [HevyRoutine]) -> [String: Int] {
        var rests: [String: Int] = [:]
        for exercise in routines.flatMap({ $0.exercises ?? [] }) {
            guard let id = exercise.exerciseTemplateID, rests[id] == nil else { continue }
            rests[id] = whole(exercise.restSeconds)
        }
        return rests
    }

    private static func whole(_ value: Double?) -> Int? { value.flatMap { Int(exactly: $0.rounded()) } }

    private static func unique(_ ids: [String]) -> [String] {
        var seen: Set<String> = []
        return ids.filter { seen.insert($0).inserted }
    }
}

private extension TrainRoutineCard {
    func with(inReach: [XPForecastLevelUpPayload]) -> TrainRoutineCard {
        TrainRoutineCard(routineID: routineID, title: title, folderTitle: folderTitle, source: source, exerciseCount: exerciseCount,
                         setCount: setCount, minutes: minutes, lastXP: lastXP, lastDoneAt: lastDoneAt, skills: skills,
                         templateIDs: templateIDs, inReach: inReach)
    }
}
