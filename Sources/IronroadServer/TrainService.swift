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
    let ownRoutines: (any OwnRoutineStore)?
    let ownExercises: (any OwnExerciseStore)?
    private let history: any WorkoutHistoryStore
    private let templates: PlayerExerciseTemplates
    private let library: (any TrainExerciseStore)?
    private let countsHistory: Bool
    private let records: (any LiftRecordsStore)?
    private let historyEnabled: Bool
    let on: Set<TrainPart>
    private let now: @Sendable () -> Date

    public init(forecasts: XPForecastService, workouts: any LoggedWorkoutStore, history: any WorkoutHistoryStore,
                templates: PlayerExerciseTemplates, library: (any TrainExerciseStore)? = nil, countsHistory: Bool = false,
                parts: Set<TrainPart>, ownRoutines: (any OwnRoutineStore)? = nil, ownExercises: (any OwnExerciseStore)? = nil,
                records: (any LiftRecordsStore)? = nil, historyEnabled: Bool = false,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.forecasts = forecasts
        self.workouts = workouts
        self.ownRoutines = ownRoutines
        self.ownExercises = ownExercises
        self.history = history
        self.templates = templates
        self.library = library
        self.countsHistory = countsHistory
        self.records = records
        self.historyEnabled = historyEnabled
        on = parts
        self.now = now
    }

    /// Only the owner may train here until friends can (`sh-train-friends`).
    public func parts(for user: UserID) -> TrainParts { TrainParts(user == .owner ? on : []) }

    // MARK: Routines

    struct Routine: Sendable {
        let routine: HevyRoutine
        let folderTitle: String?
        let source: Source
        /// Of the player's own and the ready-made ones. One of Hevy's has none
        /// until it is asked for.
        var document: RoutineDocument?
        /// The IDs and Hevy's title it has been done under, itself first.
        var names: [(id: String, title: String)]
    }

    /// Where a routine is kept.
    enum Source: String, Sendable { case hevy, ironroad, starter }

    /// The one reader of a player's routines: Hevy's, their own, and, for a
    /// player with neither, the ready-made ones they have not deleted.
    private func routines(for user: UserID) async throws -> (all: [Routine], fetchedAt: Date?, sources: [String: String]) {
        let library = try await forecasts.currentLibrary(for: user)
        let all = (library?.library.folders ?? []).flatMap { folder in
            folder.routines.map { routine -> Routine in
                let id = routine.id ?? "", document = library?.own[id]
                guard let document else {
                    return Routine(routine: routine, folderTitle: folder.title, source: .hevy, names: [(id, routine.title ?? "Routine")])
                }
                // Hevy's workouts say only their title, so the player's own is
                // looked for under the title it had in Hevy. What was done from
                // the routine before it was changed counts as well.
                let source = document.sourceRoutineID.map { ($0, library?.hevy?.routine(id: $0)?.title ?? document.title) }
                return Routine(routine: routine, folderTitle: folder.title, source: .ironroad, document: document,
                               names: [(id, "")] + [source].compactMap { $0 })
            }
        }
        guard all.isEmpty, let ownRoutines else { return (all, library?.fetchedAt, library?.sources ?? [:]) }
        let removed = try await ownRoutines.removedStarters(for: user)
        return (StarterRoutines.all.filter { !removed.contains($0.id) }.map(starter), library?.fetchedAt, [:])
    }

    private func starter(_ starter: StarterRoutine) -> Routine {
        let document = starter.document(at: now())
        return Routine(routine: OwnRoutineAdapter.routine(document, last: [:]), folderTitle: nil, source: .starter, document: document,
                       names: [(starter.id, "")])
    }

    /// The scored workouts done from a routine, newest first, under any of its names.
    private func runs(of entry: Routine, for user: UserID) async throws -> [RoutineRun] {
        var runs: [RoutineRun] = []
        for name in entry.names {
            runs += try await workouts.runs(routineID: name.id, title: name.title, limit: 3, for: user)
        }
        var seen: Set<String> = []
        return Array(runs.filter { seen.insert($0.workoutID).inserted }.sorted { $0.endedAt > $1.endedAt }.prefix(3))
    }

    private static func lengths(_ runs: [RoutineRun]) -> [TimeInterval] {
        runs.compactMap { run in run.startedAt.map { run.endedAt.timeIntervalSince($0) } }
    }

    /// The routine as its page shows it. The weights are the routine's own: the
    /// page offers last time's from the figures, as START does.
    private func document(of entry: Routine, templates: [String: HevyExerciseTemplate], last: [String: TrainLastSets]) -> RoutineDocument {
        if let document = entry.document { return document }
        var document = OwnRoutineAdapter.document(entry.routine, at: now())
        for exercise in document.exercises.indices {
            let id = document.exercises[exercise].templateID, planned = document.exercises[exercise].sets.map(\.set)
            for set in planned.indices {
                document.exercises[exercise].sets[set].set = planned[set].with(repetitions: Self.repetitions(
                    set, of: planned, kind: Self.kind(templates[id]), last: last[id]?.sets ?? []))
            }
        }
        return document
    }

    public func home(energy: RecoveryEnergyXPTier?, timeZone: String, for user: UserID) async throws -> TrainHomePayload {
        let parts = parts(for: user)
        guard parts[.lift] else { return TrainHomePayload(schemaVersion: 1, parts: parts) }
        let instant = now()
        let (routines, fetchedAt, sources) = try await routines(for: user)
        let templates = try await templates(of: routines.map(\.routine), for: user)
        // Every card says what it could reach, for the app shows whichever is
        // chosen without asking again. One reading of the last sets, and one of
        // the history inside `levelsInReach`, serve them all.
        let startable = routines.filter { $0.routine.id != nil }
        let last = try await workouts.lastSets(templateIDs: Self.templateIDs(of: startable.map(\.routine)), for: user)
        let levels = try await forecasts.levelsInReach(
            startable.map { (routine: $0.routine, overrides: Self.overrides($0, templates: templates, last: last)) },
            templates: templates, at: instant, energy: energy, for: user)
        let marks = try await records?.recordMarks(templateIDs: Set(Self.templateIDs(of: startable.map(\.routine))),
                                                   historyEnabled: historyEnabled, for: user) ?? [:]
        var cards: [TrainRoutineCard] = []
        for (entry, levels) in zip(startable, levels) {
            cards.append(try await card(entry, document: document(of: entry, templates: templates, last: last), templates: templates,
                                        inReach: Array(levels.prefix(2)),
                                        recordInReach: Self.recordInReach(entry, templates: templates, last: last, marks: marks), for: user))
        }

        let planned = try await forecasts.routineIDPlannedToday(at: instant, timeZone: timeZone, for: user)
        let suggested = cards.first(where: { $0.routineID == planned || $0.routineID == planned.flatMap { sources[$0] } })
            ?? cards.filter({ $0.lastDoneAt != nil }).min(by: { $0.lastDoneAt! < $1.lastDoneAt! }) ?? cards.first
        // One just made here stands first, for that is why it was made. Hevy's
        // that were never done keep the library's order, after the rest.
        func place(_ card: TrainRoutineCard) -> Date {
            card.lastDoneAt ?? (card.source == Source.ironroad.rawValue ? .distantFuture : .distantPast)
        }
        let order = cards.enumerated().sorted { (place($1.element), $0.offset) < (place($0.element), $1.offset) }
        return TrainHomePayload(schemaVersion: 1, parts: parts, suggested: suggested, routines: order.map(\.element),
                                problem: fetchedAt == nil ? "library_unavailable" : nil, fetchedAt: fetchedAt)
    }

    private func card(_ entry: Routine, document: RoutineDocument, templates: [String: HevyExerciseTemplate],
                      inReach: [XPForecastLevelUpPayload], recordInReach: TrainRecordInReach?, for user: UserID) async throws
        -> TrainRoutineCard {
        let routine = entry.routine
        let runs = try await runs(of: entry, for: user)
        let exercises = (routine.exercises ?? []).filter { $0.exerciseTemplateID != nil }
        var weights: [Skill: Double] = [:]
        for exercise in exercises {
            guard let template = exercise.exerciseTemplateID.flatMap({ templates[$0] }) else { continue }
            for (skill, share) in forecasts.skillShares(of: template) { weights[skill, default: 0] += share * Double(exercise.sets?.count ?? 0) }
        }
        return TrainRoutineCard(
            routineID: routine.id ?? "", title: routine.title ?? "Routine", folderTitle: entry.folderTitle, source: entry.source.rawValue,
            exerciseCount: exercises.count,
            setCount: document.workingSetCount,
            minutes: RoutineEdits.minutes(document.exercises, recentSeconds: Self.lengths(runs)),
            lastXP: try await xp(of: runs.first, for: user),
            lastDoneAt: runs.first?.endedAt,
            // The skills' own order settles a tie: a sort alone would not keep it.
            skills: Skill.allCases.enumerated().filter { (weights[$1] ?? 0) > 0 }
                .sorted { (-weights[$0.element]!, $0.offset) < (-weights[$1.element]!, $1.offset) }.map(\.element.rawValue),
            templateIDs: Self.templateIDs(of: [routine]), inReach: inReach, recordInReach: recordInReach)
    }

    /// The nearest record to what the routine's sets ask for, at the weights it offers.
    private static func recordInReach(_ entry: Routine, templates: [String: HevyExerciseTemplate], last: [String: TrainLastSets],
                                      marks: [String: LiftRecordMarks]) -> TrainRecordInReach? {
        LiftRecordRules.inReach((entry.routine.exercises ?? []).enumerated().flatMap { index, exercise -> [LiftRecordRules.PlannedSet] in
            guard let id = exercise.exerciseTemplateID, let own = marks[id] else { return [] }
            let title = movement(id, templates[id])?.name ?? exercise.title ?? templates[id]?.title ?? "Exercise"
            let kind = kind(templates[id])
            guard let load = kind.recordLoad else { return [] }
            return targets(exercise, own: entry.document?.exercises[index], kind: kind, last: last[id]).compactMap { set in
                guard !set.isWarmUp, let weight = set.weightKilograms, let count = set.repetitions else { return nil }
                return .init(templateID: id, title: title, weightKilograms: weight, repetitions: count, load: load, marks: own)
            }
        })
    }

    /// What the Log says the workout brought.
    private func xp(of run: RoutineRun?, for user: UserID) async throws -> Double? {
        guard let run else { return nil }
        return try await history.workout(id: run.workoutID, for: user)?.totalXPIncludingMuscleMemory
    }

    // MARK: Starting

    public func start(routineID: String, energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> TrainStartPayload {
        let (all, _, sources) = try await routines(for: user)
        // A ready-made one always answers, so that a workout begun from it
        // yesterday can be begun again after the player has made their own.
        let wanted = sources[routineID] ?? routineID
        guard let entry = all.first(where: { $0.routine.id == wanted })
                ?? (ownRoutines == nil ? nil : StarterRoutines.routine(id: routineID).map(starter)) else {
            throw XPForecastServiceError.routineNotFound
        }
        let routine = entry.routine
        let templates = try await templates(of: [routine], for: user)
        let exercises = (routine.exercises ?? []).filter { $0.exerciseTemplateID != nil }
        let ids = Self.unique(exercises.compactMap(\.exerciseTemplateID))
        let last = try await workouts.lastSets(templateIDs: ids, for: user)
        let figures = try await figures(ids: ids, templates: templates, last: last, rests: Self.rests([routine] + all.map(\.routine)),
                                        startedAt: nil, at: now(), energy: energy, for: user)
        let runs = try await runs(of: entry, for: user)
        return TrainStartPayload(
            schemaVersion: 1, routineID: routine.id ?? routineID, title: routine.title ?? "Routine",
            exercises: exercises.enumerated().map { index, exercise in
                let id = exercise.exerciseTemplateID ?? ""
                return .init(templateID: id, title: exercise.title ?? templates[id]?.title ?? "Exercise", notes: exercise.notes,
                             supersetID: Self.whole(exercise.supersetID), restSeconds: Self.whole(exercise.restSeconds),
                             targets: Self.targets(exercise, own: entry.document?.exercises[index], kind: Self.kind(templates[id]), last: last[id]))
            },
            figures: figures, lastXP: try await xp(of: runs.first, for: user),
            document: document(of: entry, templates: templates, last: last), recentSeconds: Self.lengths(runs))
    }

    /// The routine's sets with the weights offered. In one of the player's own a
    /// weight typed on its page may come before last time's (`RoutineEdits`).
    private static func targets(_ exercise: HevyRoutineExercise, own: RoutineDocument.Exercise?, kind: LiftEntryKind, last: TrainLastSets?)
        -> [LoggedSet] {
        let planned = own?.sets.map(\.set) ?? (exercise.sets ?? []).map { set in
            LoggedSet(kind: set.type.map(\.rawValue).flatMap { LoggedWorkouts.kinds.contains($0) ? $0 : nil } ?? "normal",
                      weightKilograms: set.weightKg, repetitions: set.plannedRepetitions.flatMap { whole($0) },
                      durationSeconds: set.durationSeconds, distanceMetres: set.distanceMeters)
        }
        let weights = own.map { RoutineEdits.offered($0.sets, last: last?.sets ?? [], lastDoneAt: last?.doneAt) }
            ?? LastTime.offeredWeights(planned, last: last?.sets ?? [])
        return planned.enumerated().map { index, set in
            LoggedSet(kind: set.kind, weightKilograms: weights[index],
                      repetitions: repetitions(index, of: planned, kind: kind, last: last?.sets ?? []),
                      durationSeconds: set.durationSeconds, distanceMetres: set.distanceMetres)
        }
    }

    /// The routine's, or the bottom of its range, or last time's, or eight. A
    /// hold or a run is not counted in repetitions.
    private static func repetitions(_ index: Int, of planned: [LoggedSet], kind: LiftEntryKind, last: [LoggedSet]) -> Int? {
        kind == .timed || kind == .distance ? planned[index].repetitions
            : planned[index].repetitions ?? LastTime.set(index, of: planned, in: last)?.repetitions ?? defaultRepetitions
    }

    /// The same targets as changes to the routine, which is how the forecast
    /// takes them.
    private static func overrides(_ entry: Routine, templates: [String: HevyExerciseTemplate],
                                  last: [String: TrainLastSets]) -> [RoutinePlanOverride] {
        (entry.routine.exercises ?? []).enumerated().flatMap { exerciseIndex, exercise -> [RoutinePlanOverride] in
            guard let id = exercise.exerciseTemplateID else { return [] }
            let kind = kind(templates[id])
            return targets(exercise, own: entry.document?.exercises[exerciseIndex], kind: kind, last: last[id]).enumerated()
                .map { setIndex, target in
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
            last: workouts.lastSets(templateIDs: ids, for: user), rests: Self.rests(routines(for: user).all.map(\.routine)),
            startedAt: startedAt, at: instant, energy: energy, for: user)
    }

    private func figures(ids: [String], templates: [String: HevyExerciseTemplate], last: [String: TrainLastSets], rests: [String: Int],
                         startedAt: Date?, at instant: Date, energy: RecoveryEnergyXPTier?, for user: UserID) async throws
        -> TrainFiguresPayload {
        let (player, scoring) = try await forecasts.scoringFigures(for: ids, templates: templates, startedAt: startedAt, at: instant,
                                                                   energy: energy, for: user)
        let marks = try await records?.recordMarks(templateIDs: Set(ids), historyEnabled: historyEnabled, for: user) ?? [:]
        return TrainFiguresPayload(player: player, exercises: ids.map { id in
            // An exercise nobody can look up is kept, with nothing to score it by.
            let template = templates[id]
            let movement = Self.movement(id, template)
            return TrainExerciseFigures(
                templateID: id, title: template?.title ?? id, shortName: movement?.name, mark: movement?.mark,
                entryKind: Self.kind(template),
                activity: template.flatMap(HevyActivityAdapter.activity(of:)).map { .init(type: $0.type, countsDistance: $0.countsDistance) },
                needsWeight: template?.scoring(under: forecasts.scoringVersion.lifting) == .weightedSetsOnly,
                shares: scoring.exercises.first { $0.id == id }?.attribution ?? [],
                rollingBest: scoring.rollingBests.first { $0.exerciseID == id },
                modifiers: scoring.modifiers.filter { $0.exerciseID == id },
                lastSets: last[id]?.sets ?? [], lastDoneAt: last[id]?.doneAt, restSeconds: rests[id],
                marks: marks[id].map { TrainRecordMarks(standing: $0) })
        })
    }

    // MARK: Every exercise

    /// Nil on a server with nowhere to read them.
    public func exercises(for user: UserID) async throws -> TrainExerciseListPayload? {
        guard let library else { return nil }
        return TrainExerciseListPayload(schemaVersion: 1, exercises: TrainExerciseOrder.matching(
            "", in: try await library.exercises(historyEnabled: countsHistory, for: user).compactMap(TrainExerciseListing.init)))
    }

    // MARK: Small things

    private static func movement(_ id: String, _ template: HevyExerciseTemplate?) -> LiftMovement? {
        // Nothing is read out of a name the player typed.
        if OwnExerciseID.isOwn(id) { return nil }
        return CanonicalLiftMovements.entry(for: id)?.movement ?? template?.title.map { LiftMovement.parse(title: $0, templateType: template?.type) }
    }

    /// A weight and its repetitions, for a type nobody has taught the app.
    private static func kind(_ template: HevyExerciseTemplate?) -> LiftEntryKind {
        HevyExerciseType(rawValue: template?.type).entryKind ?? .weighted
    }

    /// A routine with an exercise Hevy has not told us of is still shown and
    /// started: one new exercise must not hide them all while Hevy is down.
    private func templates(of routines: [HevyRoutine], for user: UserID) async throws -> [String: HevyExerciseTemplate] {
        let ids = Self.templateIDs(of: routines)
        return ids.isEmpty ? [:] : try await templates.knownTemplates(forIDs: ids.sorted(), for: user)
    }

    private static func templateIDs(of routines: [HevyRoutine]) -> [String] {
        unique(routines.flatMap { ($0.exercises ?? []).compactMap(\.exerciseTemplateID) })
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
