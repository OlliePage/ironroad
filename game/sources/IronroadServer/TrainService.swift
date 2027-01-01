import Foundation
import HevyKit
import IronroadCore

/// What the TRAIN tab shows and what a workout needs to begin. It reads: the
/// workout itself is taken by `POST /train/workouts`.
public struct TrainService: Sendable {
    public static let maximumExercises = LoggedWorkoutLimits.exercises
    /// Repetitions to aim for when neither the routine nor last time says.
    /// How far from now figures may be asked for: a workout finished with no
    /// signal is priced at its own end, and a phone's clock may be a little fast.
    static let instants = -86_400.0...120.0

    private let forecasts: XPForecastService
    let workouts: any LoggedWorkoutStore
    let rookWagers: (any RookWagerStore)?
    let ownRoutines: (any OwnRoutineStore)?
    let ownExercises: (any OwnExerciseStore)?
    let history: any WorkoutHistoryStore
    let templates: PlayerExerciseTemplates
    private let library: (any TrainExerciseStore)?
    private let countsHistory: Bool
    private let records: (any LiftRecordsStore)?
    private let historyEnabled: Bool
    let on: Set<TrainPart>
    /// Where the lifts of anybody but the server's own player are scored. Nil
    /// on a server with nowhere to.
    let others: OthersLifts?
    private let now: @Sendable () -> Date

    public init(forecasts: XPForecastService, workouts: any LoggedWorkoutStore, history: any WorkoutHistoryStore,
                templates: PlayerExerciseTemplates, library: (any TrainExerciseStore)? = nil, countsHistory: Bool = false,
                parts: Set<TrainPart>, ownRoutines: (any OwnRoutineStore)? = nil, ownExercises: (any OwnExerciseStore)? = nil,
                records: (any LiftRecordsStore)? = nil, historyEnabled: Bool = false, others: OthersLifts? = nil,
                rookWagers: (any RookWagerStore)? = nil, now: @escaping @Sendable () -> Date = Date.init) {
        self.forecasts = forecasts
        self.workouts = workouts
        self.rookWagers = rookWagers
        self.ownRoutines = ownRoutines
        self.ownExercises = ownExercises
        self.history = history
        self.templates = templates
        self.library = library
        self.countsHistory = countsHistory
        self.records = records
        self.historyEnabled = historyEnabled
        on = parts
        self.others = others
        self.now = now
    }

    /// What needs nowhere to score a lift. A server without that for anybody but
    /// its own player refuses the others, and never scores one as the owner.
    private static let withoutLifting: Set<TrainPart> = [.run, .lockScreen, .watchRun, .machines]

    /// Whatever is on is for everybody who has been let in (Ollie, 28 December
    /// 2026). What a player gets out of it is worked out from their own weight,
    /// bests and totals.
    public func parts(for user: UserID) -> TrainParts {
        TrainParts(user == .owner || others != nil ? on : on.intersection(Self.withoutLifting))
    }

    /// Whether a player's phone is asked for the runs, walks and rides of all the
    /// years before Ironroad. The owner's alone: the privacy policy tells everybody
    /// that Ironroad looks back to their first scored session, or 30 days if there
    /// is none (`docs/product/2026-12-22-privacy-policy.md`).
    func wantsOlderOutings(of user: UserID) -> Bool { user == .owner && on.contains(.run) }

    // MARK: Routines

    struct Routine: Sendable {
        let routine: HevyRoutine
        let folder: (id: Int?, title: String)?
        let source: Source
        var isFromHevy = false
        /// Hevy's newer version of one the player has changed too.
        var sent: HevyRoutine?
        /// Of the player's own and the ready-made ones. One of Hevy's has none
        /// until it is asked for.
        var document: RoutineDocument?
        /// The IDs and Hevy's title it has been done under, itself first. Hevy's
        /// workouts say only their title.
        var names: [(id: String, title: String)]
    }

    /// Where a routine is kept.
    enum Source: String, Sendable { case hevy, ironroad, starter }

    /// The one reader of a player's routines: Hevy's, their own, and, for a
    /// player with neither, the ready-made ones they have not deleted.
    func routines(for user: UserID) async throws -> (all: [Routine], fetchedAt: Date?, standing: [String: String]) {
        let library = try await forecasts.currentLibrary(for: user)
        let all = (library?.library.folders ?? []).flatMap { folder in
            folder.routines.map { routine -> Routine in
                let id = routine.id ?? "", document = library?.own[id], hevys = library?.hevys(id)
                // What was done from it before it was changed here, or before
                // Hevy's version was taken again, counts as well.
                let source = document.map(\.sourceRoutineID) ?? id
                let titles = hevys.flatMap { library?.kept.titles(of: $0) } ?? [routine.title ?? "Routine"]
                let others = source.map { source -> [(String, String)] in titles.map { (source, $0) } + (library?.kept.versions[source] ?? []).map { ($0, "") } } ?? []
                return Routine(routine: routine, folder: (folder.id, folder.title), source: document == nil ? .hevy : .ironroad,
                               isFromHevy: document?.isFromHevy ?? true, sent: hevys?.sent, document: document,
                               names: (document == nil ? [] : [(id, "")]) + others.filter { document == nil || $0.0 != id })
            }
        }
        let starters = try await ownRoutines?.starters(for: user).offered(besideNone: all.isEmpty) ?? []
        return (all + starters.map(starter), library?.fetchedAt, library?.standing ?? [:])
    }

    private func starter(_ starter: StarterRoutine) -> Routine {
        let document = starter.document(at: now())
        return Routine(routine: OwnRoutineAdapter.routine(document), folder: nil, source: .starter, document: document,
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
        var document = entry.document ?? OwnRoutineAdapter.document(entry.routine, at: now())
        for exercise in document.exercises.indices {
            let id = document.exercises[exercise].templateID, planned = document.exercises[exercise].sets.map(\.set)
            for set in planned.indices {
                document.exercises[exercise].sets[set].set = planned[set].with(repetitions: OfferedSets.repetitions(
                    set, of: planned, kind: OfferedSets.kind(templates[id]), last: last[id]?.sets ?? []))
            }
        }
        return document
    }

    public func home(energy: RecoveryEnergyXPTier?, timeZone: String, for user: UserID) async throws -> TrainHomePayload {
        let parts = parts(for: user)
        guard parts[.lift] else { return TrainHomePayload(schemaVersion: 1, parts: parts) }
        let instant = now()
        let (routines, fetchedAt, standing) = try await routines(for: user)
        let templates = try await templates(of: routines.map(\.routine), for: user)
        // Every card says what it could reach, for the app shows whichever is
        // chosen without asking again. One reading of the last sets, and one of
        // the history inside `levelsInReach`, serve them all.
        let startable = routines.filter { $0.routine.id != nil }
        let last = try await workouts.lastSets(templateIDs: Self.templateIDs(of: startable.map(\.routine)), for: user)
        let levels = try await forecasts.levelsInReach(
            startable.map { OfferedSets.offered($0.routine, own: $0.document, templates: templates, last: last.mapValues(\.offered)) },
            templates: templates, at: instant, energy: energy, for: user)
        let marks = try await records?.recordMarks(templateIDs: Set(Self.templateIDs(of: startable.map(\.routine))),
                                                   historyEnabled: historyEnabled, for: user) ?? [:]
        var cards: [TrainRoutineCard] = []
        for (entry, levels) in zip(startable, levels) {
            cards.append(try await self.card(entry, document: document(of: entry, templates: templates, last: last), templates: templates,
                                        inReach: Array(levels.prefix(2)),
                                        recordInReach: Self.recordInReach(entry, templates: templates, last: last, marks: marks), for: user))
        }

        let today = try await forecasts.plannedToday(at: instant, timeZone: timeZone, energy: energy, for: user)
        func card(of plan: XPForecastPlanRecord) -> TrainRoutineCard? {
            plan.kind == .routine ? cards.first { $0.routineID == standing[plan.routineID] ?? plan.routineID } : nil
        }
        let planned = today.map { plan, xp in
            let current = card(of: plan)
            return TrainPlannedToday(planID: plan.id, routineID: current?.routineID, title: current?.title ?? plan.snapshot.title ?? "Routine", xp: xp,
                                     plannedAt: plan.plannedAt, pastSessionID: plan.kind == .pastSession ? plan.routineID : nil,
                                     exercise: plan.pastSession?.exercise)
        }
        // What an older app opens on: only ever a routine.
        let suggested = today.first(where: { $0.plan.kind == .routine }).flatMap { card(of: $0.plan) }
            ?? cards.filter({ $0.lastDoneAt != nil }).min(by: { $0.lastDoneAt! < $1.lastDoneAt! }) ?? cards.first
        // One just made here stands first, for that is why it was made. Hevy's
        // that were never done keep the library's order, after the rest.
        func place(_ card: TrainRoutineCard) -> Date {
            card.lastDoneAt ?? (card.source == Source.ironroad.rawValue ? .distantFuture : .distantPast)
        }
        let order = cards.enumerated().sorted { (place($1.element), $0.offset) < (place($0.element), $1.offset) }
        return TrainHomePayload(schemaVersion: 1, parts: parts, suggested: suggested, routines: order.map(\.element),
                                problem: fetchedAt == nil ? "library_unavailable" : nil, fetchedAt: fetchedAt, folders: Self.folders(of: startable),
                                planned: planned)
    }

    /// In the library's order.
    private static func folders(of routines: [Routine]) -> [RoutineFolder] {
        let folders = routines.compactMap { entry in entry.folder?.id.map { (id: $0, title: entry.folder?.title ?? "") } }
        let counts = Dictionary(folders.map { ($0.id, 1) }, uniquingKeysWith: +)
        var seen: Set<Int> = []
        return folders.filter { seen.insert($0.id).inserted }.map { RoutineFolder(folderID: $0.id, title: $0.title, count: counts[$0.id] ?? 0) }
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
            routineID: routine.id ?? "", title: routine.title ?? "Routine", folderTitle: entry.folder?.title, source: entry.source.rawValue,
            exerciseCount: exercises.count,
            setCount: document.workingSetCount,
            minutes: RoutineEdits.minutes(document.exercises, recentSeconds: Self.lengths(runs)),
            lastXP: try await xp(of: runs.first, for: user),
            lastDoneAt: runs.first?.endedAt,
            // The skills' own order settles a tie: a sort alone would not keep it.
            skills: Skill.allCases.enumerated().filter { (weights[$1] ?? 0) > 0 }
                .sorted { (-weights[$0.element]!, $0.offset) < (-weights[$1.element]!, $1.offset) }.map(\.element.rawValue),
            templateIDs: Self.templateIDs(of: [routine]), inReach: inReach, recordInReach: recordInReach, isFromHevy: entry.isFromHevy,
            isNewerInHevy: entry.sent != nil, folderID: entry.folder?.id)
    }

    /// The nearest record to what the routine's sets ask for, at the weights it offers.
    private static func recordInReach(_ entry: Routine, templates: [String: HevyExerciseTemplate], last: [String: TrainLastSets],
                                      marks: [String: LiftRecordMarks]) -> TrainRecordInReach? {
        LiftRecordRules.inReach((entry.routine.exercises ?? []).enumerated().flatMap { index, exercise -> [LiftRecordRules.PlannedSet] in
            guard let id = exercise.exerciseTemplateID, let own = marks[id] else { return [] }
            let title = movement(id, templates[id])?.name ?? exercise.title ?? templates[id]?.title ?? "Exercise"
            let kind = OfferedSets.kind(templates[id])
            guard let load = kind.recordLoad else { return [] }
            return OfferedSets.targets(exercise, own: entry.document?.exercises[index], kind: kind, last: last[id]?.offered).compactMap { set in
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
        let (all, _, standing) = try await routines(for: user)
        // A ready-made one always answers, so that a workout begun from it
        // yesterday can be begun again after the player has made their own.
        let wanted = standing[routineID] ?? routineID
        guard let entry = all.first(where: { $0.routine.id == wanted })
                ?? (ownRoutines == nil ? nil : StarterRoutines.routine(id: routineID).map(starter)) else {
            throw XPForecastServiceError.routineNotFound
        }
        return try await start(entry, rests: all.map(\.routine), energy: energy, for: user)
    }

    /// A plan as it was planned: its routine as the library has it now, with the
    /// day's changes moved onto it as "Update" moves them. Once the routine has
    /// gone, the plan's own copy.
    public func start(planID: String, energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> TrainStartPayload {
        guard let plan = try await forecasts.store.plans(for: user).first(where: { $0.id == planID }) else {
            throw XPForecastServiceError.planNotFound
        }
        // A run or a swim has no sets to start.
        guard plan.pastSession?.activity == nil else { throw XPForecastServiceError.invalidRequest("planID") }
        let (all, _, standing) = try await routines(for: user), rests = all.map(\.routine)
        if plan.kind == .routine, let entry = all.first(where: { $0.routine.id == standing[plan.routineID] ?? plan.routineID }) {
            let changes = RoutinePlanAdapter.overrides(plan.overrides, movedFrom: plan.snapshot, to: entry.routine)
            var payload = try await start(entry, changes: changes, planID: plan.id, rests: rests, energy: energy, for: user)
            payload.rivalLiftPlan = try RivalLiftPlan(id: plan.id, version: plan.rivalRevision(), exercises: payload.exercises)
            return payload
        }
        // A lift by itself is no routine's, though one may have its name.
        let source = plan.kind == .pastSession && plan.pastSession?.templateID == nil
            ? try await routine(ofPast: plan.routineID, title: plan.snapshot.title, in: all, for: user) : nil
        return try await start(Self.copy(plan.snapshot, countingAs: source), countingAs: source, changes: plan.overrides, planID: plan.id,
                               rests: rests, energy: energy, for: user)
    }

    /// A past workout again: its exercises, sets and repetitions, with the
    /// weights last lifted.
    public func start(pastSessionID: String, energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> TrainStartPayload {
        let past = try await forecasts.pastSession(id: pastSessionID, at: now(), for: user)
        guard case .workout(let workout) = past.content else { throw XPForecastServiceError.invalidRequest("pastSessionID") }
        let all = try await routines(for: user).all
        let source = try await routine(ofPast: past.id, title: past.title, in: all, for: user)
        return try await start(Self.copy(workout, countingAs: source), countingAs: source, rests: all.map(\.routine), energy: energy, for: user)
    }

    /// What was planned or done, as a routine of no library.
    private static func copy(_ routine: HevyRoutine, countingAs source: Routine?) -> Routine {
        Routine(routine: HevyRoutine(title: routine.title, exercises: routine.exercises), folder: nil, source: .hevy, names: source?.names ?? [])
    }

    /// The routine a past workout is a "last time" of, by the rule of `runs(of:)`.
    private func routine(ofPast pastSessionID: String, title: String?, in all: [Routine], for user: UserID) async throws -> Routine? {
        let workoutID = String(pastSessionID.dropFirst(XPForecastPastSession.workoutID("").count))
        guard LoggedWorkouts.isLoggedHere(workoutID: workoutID) else {
            return all.first { $0.names.contains { !$0.title.isEmpty && $0.title == title } }
        }
        guard let routineID = try await workouts.stored(workoutID: workoutID, for: user)?.submission.routineID else { return nil }
        return all.first { $0.names.contains { $0.id == routineID } }
    }

    /// Hevy's newer version of a routine the player has changed too, as START
    /// would begin it. Nil when none waits.
    func hevysVersion(of routineID: String, energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> HevyVersionPayload? {
        let (all, _, standing) = try await routines(for: user)
        guard let entry = all.first(where: { $0.routine.id == standing[routineID] }), let sent = entry.sent else { return nil }
        let theirs = Routine(routine: sent, folder: entry.folder, source: .hevy, isFromHevy: true, names: entry.names)
        return HevyVersionPayload(revision: sent.revision ?? "", start: try await start(theirs, rests: all.map(\.routine), energy: energy, for: user))
    }

    /// `changes` are a plan's, by the places `entry` has its exercises in.
    /// `source` is the routine that a copy with no ID of its own counts as.
    private func start(_ entry: Routine, countingAs source: Routine? = nil, changes: [RoutinePlanOverride] = [], planID: String? = nil,
                       rests others: [HevyRoutine], energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> TrainStartPayload {
        let routine = entry.routine, isCopy = routine.id == nil, title = routine.title ?? "Routine"
        let templates = try await templates(of: [routine], for: user)
        let places = (routine.exercises ?? []).enumerated().filter { $0.element.exerciseTemplateID != nil }
        let ids = Self.unique(places.compactMap(\.element.exerciseTemplateID)), rests = Self.rests([routine] + others)
        let last = try await workouts.lastSets(templateIDs: ids, for: user)
        let figures = try await figures(ids: ids, templates: templates, last: last, rests: rests,
                                        startedAt: nil, at: now(), energy: energy, for: user)
        let runs = try await runs(of: entry, for: user)
        let exercises = places.map { index, exercise -> TrainStartPayload.Exercise in
            let id = exercise.exerciseTemplateID ?? "", kind = OfferedSets.kind(templates[id])
            let offered = OfferedSets.targets(exercise, own: entry.document?.exercises[index], kind: kind, last: last[id]?.offered)
            return .init(templateID: id, title: exercise.title ?? templates[id]?.title ?? "Exercise", notes: exercise.notes,
                         supersetID: Self.whole(exercise.supersetID),
                         restSeconds: Self.whole(exercise.restSeconds) ?? (isCopy ? rests[id] : nil),
                         targets: OfferedSets.changed(offered, by: changes.filter { $0.exerciseIndex == index }, kind: kind,
                                                      holdSeconds: forecasts.scoringVersion.lifting.holdSecondsPerRepetition))
        }
        return TrainStartPayload(
            schemaVersion: 1, routineID: routine.id ?? source?.routine.id ?? "", title: title, exercises: exercises,
            figures: figures, lastXP: try await xp(of: runs.first, for: user),
            document: isCopy ? Self.page(of: exercises, title: title, at: now()) : document(of: entry, templates: templates, last: last),
            recentSeconds: Self.lengths(runs), planID: planID)
    }

    /// A copy as a page shows it. It has no ID, so that it can never be saved
    /// over the routine it counts as, and its weights are those it starts with.
    private static func page(of exercises: [TrainStartPayload.Exercise], title: String, at instant: Date) -> RoutineDocument {
        RoutineDocument(id: "", title: title, createdAt: instant, exercises: exercises.map { exercise in
            .init(templateID: exercise.templateID, title: exercise.title, notes: exercise.notes,
                  restSeconds: exercise.restSeconds ?? LiveWorkout.usualRest, supersetID: exercise.supersetID,
                  sets: exercise.targets.map { .init(set: $0, weightTypedAt: instant) })
        })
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
        let templates = try await self.templates.shown(templates, to: user)
        let (player, scoring) = try await forecasts.scoringFigures(for: ids, templates: templates, startedAt: startedAt, at: instant,
                                                                   energy: energy, for: user)
        let marks = try await records?.recordMarks(templateIDs: Set(ids), historyEnabled: historyEnabled, for: user) ?? [:]
        let past = try await records?.pastSets(templateIDs: Set(ids.filter { OfferedSets.kind(templates[$0]) == .weighted }),
                                               historyEnabled: historyEnabled, for: user) ?? [:]
        return TrainFiguresPayload(player: player, exercises: ids.map { id in
            // An exercise nobody can look up is kept, with nothing to score it by.
            let template = templates[id]
            let movement = Self.movement(id, template)
            return TrainExerciseFigures(
                templateID: id, title: template?.title ?? id, shortName: movement?.name, mark: movement?.mark,
                entryKind: OfferedSets.kind(template),
                activity: template.flatMap(HevyActivityAdapter.activity(of:)).map { .init(type: $0.type, countsDistance: $0.countsDistance) },
                needsWeight: template?.scoring(under: forecasts.scoringVersion.lifting) == .weightedSetsOnly,
                shares: scoring.exercises.first { $0.id == id }?.attribution ?? [],
                rollingBest: scoring.rollingBests.first { $0.exerciseID == id },
                modifiers: scoring.modifiers.filter { $0.exerciseID == id },
                lastSets: last[id]?.sets ?? [], lastDoneAt: last[id]?.doneAt, restSeconds: rests[id],
                marks: Self.marks(standing: marks[id], history: past[id].map { sessions in
                    LiftHistoryFacts.facts(sessions, now: startedAt ?? instant,
                                           countsTonnes: Self.isTypedWhole(id, title: template?.title, mark: movement?.mark))
                }))
        })
    }

    private static func marks(standing: LiftRecordMarks?, history: [LiftHistoryFact]?) -> TrainRecordMarks? {
        standing == nil && history == nil ? nil : TrainRecordMarks(standing: standing, history: history)
    }

    /// Whether the weight typed is all that is lifted. Of a pair of dumbbells it
    /// is one of them, and of an exercise the player made nobody can say.
    private static func isTypedWhole(_ id: String, title: String?, mark: String?) -> Bool {
        if OwnExerciseID.isOwn(id) { return false }
        return LiftKit.of(templateID: id, title: title ?? id, mark: mark, entryKind: .weighted) != .dumbbells || LiftKit.isOneDumbbell(templateID: id)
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
