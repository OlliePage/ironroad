import Foundation
import HevyKit
import IronroadCore

// MARK: - Storage contract

/// Everything a forecast reads about the player, from one consistent read.
public struct XPForecastInputs: Sendable {
    /// The same raw stream `Projection.replay` folds for this player.
    public let stream: [ProjectionEntry]
    public let rawDecayPauses: [SkillDecay.PauseInterval]
    public let decaySpeeds: [SkillDecay.SpeedChange]
    public let kineticsWallet: KineticsWallet
    /// The latest dated body mass, when one exists.
    public let bodyMassKilograms: Double?
    public let equippedItemIDs: [EquipmentItemID]
    public let wornItems: [WornSlot: ItemID]
    public let smithGear: SmithGear?
    /// Titles of real workouts and activities by id, for days already done.
    public let titlesByEntryID: [String: String]
    /// Kinetics each real award forged, by id, read from its receipt.
    public let kineticsForgedByEntryID: [String: Int64]
    /// When the last recorded session ended, while the comeback bonus is on.
    public let comebackGapStartedAt: Date?
    /// The gaps the comeback bonus has already paid for.
    public let paidComebackGaps: [Comeback.PaidGap]
    /// A shake or potion already drunk that no workout has used yet, while mixing is on.
    public let waitingDrink: WorkoutDrinkPayload?
    /// What each Whetstone at work has still to add.
    public let whetstonesLeft: [Skill: Double]
    /// Minutes of yoga and Pilates already paid on this London day.
    public let flexibilityMinutesEarlierToday: Double

    public init(stream: [ProjectionEntry], rawDecayPauses: [SkillDecay.PauseInterval],
                decaySpeeds: [SkillDecay.SpeedChange] = [], kineticsWallet: KineticsWallet,
                bodyMassKilograms: Double?, equippedItemIDs: [EquipmentItemID], wornItems: [WornSlot: ItemID] = [:],
                smithGear: SmithGear? = nil,
                titlesByEntryID: [String: String],
                kineticsForgedByEntryID: [String: Int64] = [:], comebackGapStartedAt: Date? = nil,
                paidComebackGaps: [Comeback.PaidGap] = [], waitingDrink: WorkoutDrinkPayload? = nil,
                whetstonesLeft: [Skill: Double] = [:], flexibilityMinutesEarlierToday: Double) {
        self.waitingDrink = waitingDrink
        self.whetstonesLeft = whetstonesLeft
        self.flexibilityMinutesEarlierToday = flexibilityMinutesEarlierToday
        self.kineticsForgedByEntryID = kineticsForgedByEntryID
        self.comebackGapStartedAt = comebackGapStartedAt
        self.paidComebackGaps = paidComebackGaps
        self.stream = stream
        self.rawDecayPauses = rawDecayPauses
        self.decaySpeeds = decaySpeeds
        self.kineticsWallet = kineticsWallet
        self.bodyMassKilograms = bodyMassKilograms
        self.equippedItemIDs = equippedItemIDs
        self.wornItems = wornItems
        self.smithGear = smithGear
        self.titlesByEntryID = titlesByEntryID
    }
}

/// A saved plan: planning intent only, never a workout. It keeps its own
/// copy of the routine, so a later Hevy edit or deletion cannot rewrite it.
/// A past-session plan keeps the session the same way: a workout's
/// exercises as `snapshot`, an activity's evidence in `pastSession`, and the
/// past session's id in `routineID` (no schema change). An exercise planned by
/// itself is kept as one of those.
public struct XPForecastPlanRecord: Codable, Sendable, Equatable {
    public let id: String
    public let routineID: String
    public let folderTitle: String?
    public let snapshot: HevyRoutine
    public let plannedAt: Date
    public let timeZone: String
    public let overrides: [RoutinePlanOverride]
    public let createdAt: Date
    public let updatedAt: Date
    /// Rows saved before past sessions have no kind: they are routine plans.
    public let kind: XPForecastPlanKind
    public let pastSession: XPForecastPastSessionSnapshot?

    public init(id: String, routineID: String, folderTitle: String?, snapshot: HevyRoutine, plannedAt: Date,
                timeZone: String, overrides: [RoutinePlanOverride], createdAt: Date, updatedAt: Date,
                kind: XPForecastPlanKind = .routine, pastSession: XPForecastPastSessionSnapshot? = nil) {
        self.id = id
        self.routineID = routineID
        self.folderTitle = folderTitle
        self.snapshot = snapshot
        self.plannedAt = plannedAt
        self.timeZone = timeZone
        self.overrides = overrides
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.kind = kind
        self.pastSession = pastSession
    }

    private enum CodingKeys: String, CodingKey {
        case id, routineID, folderTitle, snapshot, plannedAt, timeZone, overrides, createdAt, updatedAt, kind, pastSession
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        routineID = try container.decode(String.self, forKey: .routineID)
        folderTitle = try container.decodeIfPresent(String.self, forKey: .folderTitle)
        snapshot = try container.decode(HevyRoutine.self, forKey: .snapshot)
        plannedAt = try container.decode(Date.self, forKey: .plannedAt)
        timeZone = try container.decode(String.self, forKey: .timeZone)
        overrides = try container.decode([RoutinePlanOverride].self, forKey: .overrides)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        kind = try container.decodeIfPresent(XPForecastPlanKind.self, forKey: .kind) ?? .routine
        pastSession = try container.decodeIfPresent(XPForecastPastSessionSnapshot.self, forKey: .pastSession)
    }

    /// Includes the occurrence, adjustments and edit time, even for a move
    /// between two otherwise identical sessions.
    public func rivalRevision() throws -> String {
        SHA256.hexDigest(Array(try APIJSONCoding.encode(self)))
    }

    /// The player's order: the plan for the earlier time, then the one made
    /// first. The ID is random, so it settles only what those leave open.
    public static func inOrder(_ one: XPForecastPlanRecord, _ other: XPForecastPlanRecord) -> Bool {
        (one.plannedAt, one.createdAt, one.id) < (other.plannedAt, other.createdAt, other.id)
    }

    /// The same as a forecast needs it, to give two that begin together their order.
    var turn: XPForecast.PlannedSession.Turn { .init(dueAt: plannedAt, madeAt: createdAt) }

    /// The same plan with another day, overrides or copy; everything else kept.
    func with(snapshot: HevyRoutine? = nil, folderTitle: String?? = nil, plannedAt: Date? = nil,
              timeZone: String? = nil, overrides: [RoutinePlanOverride]? = nil, updatedAt: Date? = nil) -> XPForecastPlanRecord {
        XPForecastPlanRecord(
            id: id, routineID: routineID, folderTitle: folderTitle ?? self.folderTitle, snapshot: snapshot ?? self.snapshot,
            plannedAt: plannedAt ?? self.plannedAt, timeZone: timeZone ?? self.timeZone,
            overrides: overrides ?? self.overrides, createdAt: createdAt, updatedAt: updatedAt ?? self.updatedAt,
            kind: kind, pastSession: pastSession)
    }
}

/// The last complete routine library read for one Hevy connection. The routines
/// a player has are `KeptRoutineLibrary`: this is where their first copy comes
/// from, and what the server before it would go back to.
public struct XPForecastCachedLibrary: Codable, Sendable, Equatable {
    public let connection: String
    public let fetchedAt: Date
    public let routines: [HevyRoutine]
    public let folders: [HevyRoutineFolder]

    public init(connection: String, fetchedAt: Date, routines: [HevyRoutine], folders: [HevyRoutineFolder]) {
        self.connection = connection
        self.fetchedAt = fetchedAt
        self.routines = routines
        self.folders = folders
    }

    public var library: HevyRoutineLibrary {
        HevyRoutineLibrary(routines: routines, folders: folders, fetchedAt: fetchedAt)
    }
}

/// Every method is scoped to the resolved user. Nothing here touches XP,
/// Energy, Atrophy, Kinetics, workouts, the bag or notifications: the only
/// writes are plans and the library cache.
public protocol XPForecastStore: Sendable {
    func inputs(at date: Date, for user: UserID) async throws -> XPForecastInputs
    func plans(for user: UserID) async throws -> [XPForecastPlanRecord]
    func insertPlan(_ plan: XPForecastPlanRecord, for user: UserID) async throws
    /// False when no plan has that id for this user.
    func replacePlan(_ plan: XPForecastPlanRecord, for user: UserID) async throws -> Bool
    func deletePlan(id: String, for user: UserID) async throws -> Bool
    func cachedLibrary(for user: UserID) async throws -> XPForecastCachedLibrary?
    func storeLibrary(_ library: XPForecastCachedLibrary, for user: UserID) async throws
    /// Sessions done in `[from, to]`, read-only: the player's workouts that
    /// are not deleted, with their exercises and sets, and activities only
    /// Health recorded (one that has a workout-app record is that workout).
    func pastSessions(from: Date, to: Date, for user: UserID) async throws -> [XPForecastPastSession]
    /// What the player usually keeps at this kind alone, in metres a second. Nil
    /// for one never done.
    func usualSpeed(of kind: WorkoutRecordingKind, for user: UserID) async throws -> Double?
}

public enum XPForecastServiceError: Error, Equatable, Sendable {
    case invalidRequest(String)
    case planNotFound
    case routineNotFound
    /// Not a session from the last `pastSessionDays` days.
    case pastSessionNotFound
    /// No complete library has been read yet, so a routine cannot be found.
    case libraryUnavailable(XPForecastLibraryProblem?)
    case tooManyPlans
}

// MARK: - The service

/// The XP Forecast's server side. Reads go through `XPForecast`, which
/// appends planned sessions to a copy of the replayed projection; writes are
/// plans and the routine library cache only.
public struct XPForecastService: Sendable {
    public typealias FetchLibrary = @Sendable (Date) async throws -> HevyRoutineLibrary
    /// Nil for a player who has no Hevy of their own connected.
    public typealias FindRoutines = @Sendable (UserID) async throws -> HevyRoutineSource?

    public static let maximumPlans = 500
    public static let maximumOverridesPerPlan = 200
    /// How far ahead a session can be planned.
    public static let maximumPlanningHorizon: TimeInterval = 400 * 86_400
    /// How many weeks a repeated plan is followed to find a milestone.
    public static let milestoneWeeks = 52
    /// How far back the past sessions offered for planning again reach.
    public static let pastSessionDays = 90

    let store: any XPForecastStore
    let templates: PlayerExerciseTemplates
    /// The owner's, whose key is the server's own.
    private let fetchLibrary: FetchLibrary
    private let playersRoutines: FindRoutines
    let bonusWeekends: (any BonusWeekendStore)?
    private let connection: String
    private let configuredBodyMassKilograms: Double
    private let versions: [Int: ScoringVersion]
    let scoringVersion: ScoringVersion
    private let outfits: OutfitLadder?
    let now: @Sendable () -> Date
    private let makeID: @Sendable () -> String
    private let ownRoutines: (any OwnRoutineStore)?
    private let workouts: (any LoggedWorkoutStore)?
    /// Who may lift in TRAIN, and so is offered the ready-made routines while
    /// they have none, and an exercise by itself. `ServerComposition` asks TRAIN.
    var offersStarters: @Sendable (UserID) -> Bool = { _ in false }

    /// `fetchLibrary` reads the owner's Hevy and nobody else's, and
    /// `playersRoutines` finds any other player's own. `connection` identifies
    /// the Hevy connection the owner's library came from;
    /// the first copy is never taken from another connection's. `outfits` is
    /// the gear engine, as `ScoringWorkoutProcessor` takes it. A server passes
    /// `playerTemplates`, which also finds a player's own exercises; without it
    /// `templates` is all there is. `ownRoutines` keeps the library, and
    /// `workouts` knows the weights last lifted, which a routine is priced with.
    public init(store: any XPForecastStore, templates: any ExerciseTemplateProviding, fetchLibrary: @escaping FetchLibrary,
                connection: String, configuredBodyMassKilograms: Double,
                versions: [Int: ScoringVersion] = ScoringVersion.registry, scoringVersion: ScoringVersion = .current,
                outfits: OutfitLadder? = nil,
                now: @escaping @Sendable () -> Date = Date.init,
                makeID: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() },
                bonusWeekends: (any BonusWeekendStore)? = nil,
                playerTemplates: PlayerExerciseTemplates? = nil,
                ownRoutines: (any OwnRoutineStore)? = nil, workouts: (any LoggedWorkoutStore)? = nil,
                playersRoutines: @escaping FindRoutines = { _ in nil }) {
        self.playersRoutines = playersRoutines
        self.ownRoutines = ownRoutines
        self.workouts = workouts
        self.bonusWeekends = bonusWeekends
        self.store = store
        self.templates = playerTemplates ?? PlayerExerciseTemplates(library: templates)
        self.fetchLibrary = fetchLibrary
        self.connection = connection
        self.configuredBodyMassKilograms = configuredBodyMassKilograms
        self.versions = versions
        self.scoringVersion = outfits == nil ? scoringVersion : .withOutfits
        self.outfits = outfits
        self.now = now
        self.makeID = makeID
    }

    /// A stable, non-reversible tag for a Hevy key, so a cached library is
    /// tied to the connection that read it without storing the key.
    public static func connectionTag(apiKey: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in apiKey.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }

    /// Where one player's routines are read from. The owner's key is never used
    /// for anybody else, and nobody else's for the owner.
    private func routineSource(for user: UserID) async throws -> HevyRoutineSource? {
        user == .owner ? HevyRoutineSource(tag: connection, fetch: fetchLibrary) : try await playersRoutines(user)
    }

    // MARK: Library

    public func library(plannedAt: Date?, weekStart: Date?, weekEnd: Date?, timeZone: String,
                        energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> XPForecastRoutineLibraryPayload {
        try await libraryPayload(cached: try await planningLibrary(for: user), problem: nil, plannedAt: plannedAt,
                                 weekStart: weekStart, weekEnd: weekEnd, timeZone: timeZone, energy: energy, for: user)
    }

    /// Reads every page again. On any failure the last complete library is
    /// served with the problem named; a partial read is never stored.
    public func refreshLibrary(plannedAt: Date?, weekStart: Date?, weekEnd: Date?, timeZone: String,
                               energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> XPForecastRoutineLibraryPayload {
        // A player with no Hevy here has nothing to read again, so nothing failed.
        guard let source = try await routineSource(for: user) else {
            return try await libraryPayload(cached: try await planningLibrary(for: user), problem: nil,
                                            plannedAt: plannedAt, weekStart: weekStart, weekEnd: weekEnd,
                                            timeZone: timeZone, energy: energy, for: user)
        }
        // The copy an earlier server left is taken first, so that what is said
        // to be new is new to the player.
        _ = try await currentLibrary(for: user)
        let fetchedAt = now()
        do {
            let fresh = try await source.fetch(fetchedAt)
            let cached = XPForecastCachedLibrary(
                connection: source.tag, fetchedAt: fetchedAt,
                routines: fresh.folders.flatMap(\.routines),
                folders: fresh.folders.compactMap { folder in
                    folder.id.map { id in HevyRoutineFolder(id: id, index: Double(fresh.folders.firstIndex(of: folder) ?? 0), title: folder.title) }
                })
            try await store.storeLibrary(cached, for: user)
            let update = try await ownRoutines?.take(cached.library, for: user)
            return try await libraryPayload(cached: try await planningLibrary(for: user), problem: nil, update: update, plannedAt: plannedAt,
                                            weekStart: weekStart, weekEnd: weekEnd, timeZone: timeZone, energy: energy, for: user)
        } catch let error as HevyError {
            return try await libraryPayload(cached: try await planningLibrary(for: user), problem: Self.problem(error),
                                            plannedAt: plannedAt, weekStart: weekStart, weekEnd: weekEnd,
                                            timeZone: timeZone, energy: energy, for: user)
        } catch is HevyRoutineLibrary.FetchError {
            return try await libraryPayload(cached: try await planningLibrary(for: user), problem: .unavailable,
                                            plannedAt: plannedAt, weekStart: weekStart, weekEnd: weekEnd,
                                            timeZone: timeZone, energy: energy, for: user)
        }
    }

    public func routineDetail(routineID: String?, planID: String?, pastSessionID: String? = nil, plannedAt: Date?,
                              timeZone: String, energy: RecoveryEnergyXPTier?,
                              for user: UserID) async throws -> XPForecastRoutineDetailPayload {
        let zone = try Self.zone(timeZone)
        let asOf = now()
        let cached = try await planningLibrary(for: user)
        let plans = try await store.plans(for: user)
        var routine: HevyRoutine
        var folderTitle: String?
        var overrides: [RoutinePlanOverride] = []
        var source: XPForecastPlanSource?
        var sessionID = "candidate"
        var date = plannedAt
        var turn: XPForecast.PlannedSession.Turn?
        // A Health activity has no exercises of its own: it shows as one line.
        var activity: XPForecastPastActivity?
        var exercise: PlannedExercisePayload?
        var repeated: Date?
        if let planID {
            guard let plan = plans.first(where: { $0.id == planID }) else { throw XPForecastServiceError.planNotFound }
            routine = plan.snapshot
            folderTitle = plan.folderTitle
            overrides = plan.overrides
            source = Self.source(of: plan, in: cached)
            sessionID = plan.id
            date = date ?? plan.plannedAt
            turn = date.map { .init(dueAt: $0, madeAt: plan.createdAt) }
            activity = plan.pastSession?.activity
            exercise = plan.pastSession?.exercise
            repeated = plan.pastSession?.occurredAt
        } else if let pastSessionID {
            let past = try await pastSession(id: pastSessionID, at: asOf, for: user)
            repeated = past.occurredAt
            switch past.content {
            case .workout(let workout): routine = workout
            case .activity(let recorded):
                routine = HevyRoutine(id: past.id, title: past.title)
                activity = recorded
            }
        } else {
            guard let routineID, !routineID.isEmpty else { throw XPForecastServiceError.invalidRequest("routineID") }
            guard let cached else { throw XPForecastServiceError.libraryUnavailable(nil) }
            guard let match = try await offered(routineID, in: cached, for: user) else { throw XPForecastServiceError.routineNotFound }
            (routine, folderTitle) = match
        }

        var session: XPForecastSessionPayload?
        var exerciseXP: [Int: Double] = [:]
        if let date, date >= asOf {
            let upcoming = try await stillAhead(leavingOut: sessionID, at: asOf, calendar: XPForecastCalendar(timeZone: zone), for: user)
            let context = try await planningContext(asOf: asOf, energy: energy, for: user, includingPreviousSets: activity == nil)
            let others = try await plannedSessions(upcoming, context: context, for: user)
            let candidate = if let activity {
                context.plannedSession(repeating: activity, title: routine.title, sessionID: sessionID, plannedAt: date, turn: turn)
            } else {
                RoutinePlanAdapter.plannedSession(routine: routine, templates: try await templatesFor([routine], for: user), overrides: overrides,
                                                  context: context.adapterContext(sessionID: sessionID, plannedAt: date, turn: turn))
            }
            // The page a row of the picker opens agrees with that row.
            let state = planID == nil ? context.pickerState : context.state
            let forecast = try XPForecast.forecast(state: state, sessions: others + [candidate], horizon: date)
            if let result = forecast.sessions.first(where: { $0.id == sessionID }) {
                session = sessionPayload(result, planned: candidate, routineID: routine.id, zone: zone, previous: context.previous,
                                         repeating: repeated)
                for exercise in result.exercises {
                    let coordinates = candidate.sourceCoordinatesByExerciseID[exercise.exerciseID] ?? []
                    for (row, coordinate) in zip(exercise.sets, coordinates) {
                        exerciseXP[coordinate.exerciseIndex, default: 0] += row.xpBySkill.total
                    }
                }
                for activity in result.activities {
                    if let index = Int(activity.key.dropFirst()) {
                        exerciseXP[index, default: 0] += Self.credited(activity.baseXPBySkill, from: result)
                    }
                }
            }
        }
        let reasons = Dictionary(grouping: session?.coverage.notEstimated.filter { $0.setIndex == nil } ?? [],
                                 by: { $0.exerciseIndex ?? -1 })
        if let activity {
            return XPForecastRoutineDetailPayload(
                id: routine.id ?? pastSessionID ?? "", title: routine.title ?? activity.title, folderTitle: nil, revision: nil,
                exercises: [XPForecastRoutineExercisePayload(
                    index: 0, title: exercise?.name ?? activity.title, templateID: nil, notes: nil, restSeconds: nil, supersetID: nil,
                    sets: [XPForecastRoutineSetPayload(index: 0, kind: nil, weightKilograms: nil, repetitions: nil,
                                                       repRangeStart: nil, repRangeEnd: nil, distanceMetres: activity.distanceMetres,
                                                       durationSeconds: activity.activeSeconds ?? activity.elapsedSeconds)],
                    xp: reasons[0] == nil ? exerciseXP[0] : nil, notEstimatedReason: reasons[0]?.first?.reason)],
                session: session, source: source)
        }
        return XPForecastRoutineDetailPayload(
            id: routine.id ?? routineID ?? "",
            title: routine.title ?? "Routine",
            folderTitle: folderTitle,
            revision: routine.revision,
            exercises: (routine.exercises ?? []).enumerated().map { index, exercise in
                XPForecastRoutineExercisePayload(
                    index: index, title: exercise.title ?? "Untitled exercise", templateID: exercise.exerciseTemplateID,
                    notes: exercise.notes, restSeconds: exercise.restSeconds,
                    supersetID: exercise.supersetID.flatMap { $0.isFinite ? Int(exactly: $0.rounded()) : nil },
                    sets: (exercise.sets ?? []).enumerated().map { setIndex, set in
                        XPForecastRoutineSetPayload(
                            index: setIndex, kind: set.type?.rawValue, weightKilograms: set.weightKg,
                            repetitions: set.plannedRepetitions, repRangeStart: set.repRange?.start,
                            repRangeEnd: set.repRange?.end, distanceMetres: set.distanceMeters,
                            durationSeconds: set.durationSeconds)
                    },
                    xp: reasons[index] == nil ? exerciseXP[index] : nil,
                    notEstimatedReason: reasons[index]?.first?.reason)
            },
            session: session,
            source: source)
    }

    // MARK: Plans

    public func plans(timeZone: String?, for user: UserID) async throws -> XPForecastPlanListPayload {
        let cached = try await planningLibrary(for: user)
        let plans = try await store.plans(for: user)
        return XPForecastPlanListPayload(plans: try plans.map { try planPayload($0, library: cached) })
    }

    public func createPlan(_ request: XPForecastPlanCreateRequest, for user: UserID) async throws -> XPForecastPlanPayload {
        let zone = try Self.zone(request.timeZone)
        try validatePlannable(request.plannedAt, zone: zone)
        switch (request.routineID, request.pastSessionID, request.exercise, request.templateID) {
        case (let routineID?, nil, nil, nil):
            guard !routineID.isEmpty, routineID.count <= 128 else { throw XPForecastServiceError.invalidRequest("routineID") }
            guard let library = try await planningLibrary(for: user) else {
                throw XPForecastServiceError.libraryUnavailable(nil)
            }
            guard let match = try await offered(routineID, in: library, for: user) else { throw XPForecastServiceError.routineNotFound }
            // Under the ID it was asked for by, which the phone matches to what
            // was picked, even when the player's own has taken its place since.
            let plan = try await insertNewPlan(
                routineID: routineID, folderTitle: match.folderTitle, snapshot: match.routine, request: request, kind: .routine, pastSession: nil, for: user)
            return try planPayload(plan, library: library)
        case (nil, let pastSessionID?, nil, nil):
            guard !pastSessionID.isEmpty, pastSessionID.count <= 160 else {
                throw XPForecastServiceError.invalidRequest("pastSessionID")
            }
            let past = try await pastSession(id: pastSessionID, at: now(), for: user)
            let snapshot: HevyRoutine
            var activity: XPForecastPastActivity?
            switch past.content {
            case .workout(let workout): snapshot = workout
            case .activity(let recorded):
                snapshot = HevyRoutine(id: past.id, title: past.title)
                activity = recorded
            }
            let plan = try await insertNewPlan(
                routineID: past.id, folderTitle: nil, snapshot: snapshot, request: request, kind: .pastSession,
                pastSession: .init(source: past.source, occurredAt: past.occurredAt, activity: activity), for: user)
            return try planPayload(plan, library: nil)
        case (nil, nil, let asked?, nil):
            let (exercise, activity) = try await planning(asked, for: user), id = XPForecastPastSession.exerciseID(exercise)
            let plan = try await insertNewPlan(
                routineID: id, folderTitle: nil, snapshot: HevyRoutine(id: id, title: exercise.title), request: request, kind: .pastSession,
                pastSession: .init(source: .activity, occurredAt: now(), activity: activity, exercise: exercise), for: user)
            return try planPayload(plan, library: nil)
        case (nil, nil, nil, let templateID?):
            let lift = try await lift(templateID, for: user)
            let plan = try await insertNewPlan(
                routineID: XPForecastPastSession.liftID(templateID), folderTitle: nil, snapshot: lift, request: request, kind: .pastSession,
                pastSession: .init(source: .workout, occurredAt: now(), activity: nil, templateID: templateID), for: user)
            return try planPayload(plan, library: nil)
        default:
            throw XPForecastServiceError.invalidRequest("routineID")
        }
    }

    private func insertNewPlan(routineID: String, folderTitle: String?, snapshot: HevyRoutine,
                               request: XPForecastPlanCreateRequest, kind: XPForecastPlanKind,
                               pastSession: XPForecastPastSessionSnapshot?, for user: UserID) async throws -> XPForecastPlanRecord {
        let existing = try await store.plans(for: user)
        guard existing.count < Self.maximumPlans else { throw XPForecastServiceError.tooManyPlans }
        let stamp = now()
        let plan = XPForecastPlanRecord(
            id: makeID(), routineID: routineID, folderTitle: folderTitle, snapshot: snapshot, plannedAt: request.plannedAt,
            timeZone: request.timeZone, overrides: [], createdAt: stamp, updatedAt: stamp, kind: kind,
            pastSession: pastSession)
        try await store.insertPlan(plan, for: user)
        return plan
    }

    // MARK: An exercise by itself

    /// One lift as a routine of its own, with the sets TRAIN would start it with.
    private func lift(_ templateID: String, for user: UserID) async throws -> HevyRoutine {
        guard !templateID.isEmpty, templateID.count <= 128,
              let template = try await templates.shown(templateID, to: user) else {
            throw XPForecastServiceError.invalidRequest("templateID")
        }
        let title = template.title ?? templateID, last = try await workouts?.lastSets(templateIDs: [templateID], for: user)[templateID]
        let sets = LiveWorkout.usualSets(last: last?.sets ?? [], kind: OfferedSets.kind(template)).enumerated().map { index, set in
            HevyRoutineSet(index: Double(index), type: HevySetType(rawValue: set.kind), weightKg: set.weightKilograms, reps: set.repetitions.map(Double.init),
                           distanceMeters: set.distanceMetres, durationSeconds: set.durationSeconds)
        }
        return HevyRoutine(id: XPForecastPastSession.liftID(templateID), title: title,
                           exercises: [HevyRoutineExercise(index: 0, title: title, exerciseTemplateID: templateID, sets: sets)])
    }

    /// What was asked for, under the server's own name for it, and what it would
    /// leave behind at the player's usual pace.
    private func planning(_ asked: PlannedExercisePayload, for user: UserID) async throws -> (PlannedExercisePayload, XPForecastPastActivity) {
        let exercise = PlannedExercisePayload(kind: asked.kind, target: asked.target)
        guard exercise.isPlannable else { throw XPForecastServiceError.invalidRequest("exercise") }
        return (exercise, XPForecastPastActivity(planning: exercise, usualSpeed: try await store.usualSpeed(of: exercise.kind, for: user)))
    }

    /// What an exercise would add on its day beside the saved plan, before it is
    /// added to it. One for a time that has passed is worked out for now.
    public func exerciseEstimate(kind: WorkoutRecordingKind, target: WorkoutTarget, plannedAt: Date?, timeZone: String,
                                 energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> XPForecastRoutineEstimatePayload {
        let asOf = now(), calendar = XPForecastCalendar(timeZone: try Self.zone(timeZone))
        let (exercise, activity) = try await planning(PlannedExercisePayload(kind: kind, target: target), for: user)
        let upcoming = try await stillAhead(at: asOf, calendar: calendar, for: user)
        let context = try await planningContext(asOf: asOf, energy: energy, for: user)
        let candidate = context.plannedSession(repeating: activity, title: exercise.title, sessionID: "candidate", plannedAt: max(plannedAt ?? asOf, asOf))
        return try estimate(candidate, beside: try await plannedSessions(upcoming, context: context, for: user), context: context)
            ?? XPForecastRoutineEstimatePayload(xp: 0, coverage: .init(candidate.coverage), topSkill: nil)
    }

    // MARK: Past sessions

    /// The latest of each distinct session from the last `pastSessionDays`
    /// days, newest first, each with what repeating it would add on
    /// `plannedAt`, computed exactly as a routine's estimate is. Read-only.
    public func pastSessions(plannedAt: Date?, weekStart: Date?, weekEnd: Date?, timeZone: String,
                             energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> XPForecastPastSessionListPayload {
        let asOf = now()
        let sessions = try await latestPastSessions(for: user)
        var estimates: [String: XPForecastRoutineEstimatePayload] = [:]
        if let plannedAt, plannedAt >= asOf {
            let calendar = XPForecastCalendar(timeZone: try Self.zone(timeZone))
            let upcoming = try await stillAhead(at: asOf, calendar: calendar, for: user)
            let context = try await planningContext(asOf: asOf, energy: energy, for: user, creditsFrom: weekStart)
            let saved = try await plannedSessions(upcoming, context: context, for: user)
            let templates = try await templatesFor(sessions.compactMap {
                if case .workout(let routine) = $0.content { return routine }
                return nil
            }, for: user)
            for past in sessions {
                let candidate = switch past.content {
                case .workout(let routine):
                    RoutinePlanAdapter.plannedSession(routine: routine, templates: templates,
                                                      context: context.adapterContext(sessionID: "candidate", plannedAt: plannedAt))
                case .activity(let activity):
                    context.plannedSession(repeating: activity, sessionID: "candidate", plannedAt: plannedAt)
                }
                estimates[past.id] = try estimate(candidate, beside: saved, context: context)
            }
        }
        return XPForecastPastSessionListPayload(sessions: sessions.map { past in
            var exerciseCount: Int?
            var activity: XPForecastPastActivity?
            switch past.content {
            case .workout(let routine): exerciseCount = routine.exercises?.count ?? 0
            case .activity(let recorded): activity = recorded
            }
            return XPForecastPastSessionPayload(
                id: past.id, source: past.source, title: past.title, occurredAt: past.occurredAt,
                exerciseCount: exerciseCount, activeSeconds: activity.flatMap { $0.activeSeconds ?? $0.elapsedSeconds },
                distanceMetres: activity?.distanceMetres, estimate: estimates[past.id])
        }, days: Self.pastSessionDays)
    }

    func latestPastSessions(for user: UserID) async throws -> [XPForecastPastSession] {
        XPForecastPastSession.latestOfEach(try await recentPastSessions(at: now(), for: user))
    }

    private func recentPastSessions(at asOf: Date, for user: UserID) async throws -> [XPForecastPastSession] {
        try await store.pastSessions(from: asOf.addingTimeInterval(-Double(Self.pastSessionDays) * 86_400), to: asOf,
                                     for: user)
    }

    /// Any session in the window, not only the latest of its kind, so a
    /// plan made from a list read a moment ago still finds it.
    func pastSession(id: String, at asOf: Date, for user: UserID) async throws -> XPForecastPastSession {
        guard let past = try await recentPastSessions(at: asOf, for: user).first(where: { $0.id == id }) else {
            throw XPForecastServiceError.pastSessionNotFound
        }
        return past
    }

    /// What `candidate` adds on its day beside the saved plan, for the picker.
    private func estimate(_ candidate: XPForecast.PlannedSession, beside saved: [XPForecast.PlannedSession],
                          context: PlanningContext) throws -> XPForecastRoutineEstimatePayload? {
        let result = try XPForecast.forecast(state: context.pickerState, sessions: saved + [candidate], horizon: candidate.plannedAt)
        guard let session = result.sessions.first(where: { $0.id == candidate.id }) else { return nil }
        return XPForecastRoutineEstimatePayload(xp: session.xp, coverage: .init(session.coverage),
                                                topSkill: session.topSkill?.rawValue)
    }

    public func updatePlan(id: String, _ request: XPForecastPlanUpdateRequest, for user: UserID) async throws -> XPForecastPlanPayload {
        let zone = try Self.zone(request.timeZone)
        try validatePlannable(request.plannedAt, zone: zone)
        guard request.overrides.count <= Self.maximumOverridesPerPlan,
              Set(request.overrides.map { [$0.exerciseIndex, $0.setIndex] }).count == request.overrides.count,
              request.overrides.allSatisfy(Self.isValid) else {
            throw XPForecastServiceError.invalidRequest("overrides")
        }
        guard let plan = try await store.plans(for: user).first(where: { $0.id == id }) else {
            throw XPForecastServiceError.planNotFound
        }
        // A past session never changes, so there is nothing to refresh; an
        // activity has no sets to change.
        if plan.kind == .pastSession, request.refreshSource { throw XPForecastServiceError.invalidRequest("refreshSource") }
        if plan.pastSession?.activity != nil, !request.overrides.isEmpty { throw XPForecastServiceError.invalidRequest("overrides") }
        let library = try await planningLibrary(for: user)
        var snapshot = plan.snapshot
        var folderTitle = plan.folderTitle
        var overrides = request.overrides.map {
            RoutinePlanOverride(exerciseIndex: $0.exerciseIndex, setIndex: $0.setIndex,
                                weightKilograms: $0.weightKilograms, repetitions: $0.repetitions, kind: $0.kind)
        }
        if request.refreshSource {
            guard let library else { throw XPForecastServiceError.libraryUnavailable(nil) }
            guard let fresh = try await offered(plan.routineID, in: library, for: user) else { throw XPForecastServiceError.routineNotFound }
            snapshot = fresh.routine
            // Those in the request may name places in an older copy: the phone
            // sends this again when the answer to the first was lost.
            overrides = RoutinePlanAdapter.overrides(plan.overrides, movedFrom: plan.snapshot, to: fresh.routine)
            folderTitle = fresh.folderTitle
        }
        // Changing its sets is not planning it again: a workout done since the
        // plan was made still settles it. Moving it to another day is.
        let staysOnItsDay = Self.dayString(plan.plannedAt, zone: zone) == Self.dayString(request.plannedAt, zone: zone)
        let updated = plan.with(
            snapshot: snapshot, folderTitle: .some(folderTitle), plannedAt: request.plannedAt, timeZone: request.timeZone,
            overrides: overrides, updatedAt: staysOnItsDay ? plan.updatedAt : now())
        guard try await store.replacePlan(updated, for: user) else { throw XPForecastServiceError.planNotFound }
        return try planPayload(updated, library: library)
    }

    public func deletePlan(id: String, for user: UserID) async throws {
        guard try await store.deletePlan(id: id, for: user) else { throw XPForecastServiceError.planNotFound }
    }

    // MARK: Forecast

    /// What the screens read. A session planned for today stays ahead until
    /// the day ends or one finished workout settles it (`stillAhead`), and a finished
    /// workout makes its day done even when it earned nothing.
    public func forecast(from: Date, to: Date, timeZone: String, energy: RecoveryEnergyXPTier?,
                         for user: UserID) async throws -> XPForecastPayload {
        try await forecast(from: from, to: to, timeZone: timeZone, energy: energy, moving: nil, forNudge: false, for: user)
    }

    /// What the nudges read: only a session whose time is still to come is
    /// ahead, and only a day with credits is done. `moving` puts one saved
    /// plan at another instant, for the slipped-session nudge's "what if it
    /// happens today", and `only` leaves out every other plan. Nothing is saved.
    public func nudgeForecast(from: Date, to: Date, timeZone: String, energy: RecoveryEnergyXPTier?,
                              moving: (planID: String, to: Date)?, only: Set<String>? = nil,
                              for user: UserID) async throws -> XPForecastPayload {
        try await forecast(from: from, to: to, timeZone: timeZone, energy: energy, moving: moving, only: only, forNudge: true, for: user)
    }

    private func forecast(from: Date, to: Date, timeZone: String, energy: RecoveryEnergyXPTier?,
                          moving: (planID: String, to: Date)?, only: Set<String>? = nil, forNudge: Bool,
                          for user: UserID) async throws -> XPForecastPayload {
        let zone = try Self.zone(timeZone)
        guard to > from, to.timeIntervalSince(from) <= 62 * 86_400 else {
            throw XPForecastServiceError.invalidRequest("period")
        }
        let calendar = XPForecastCalendar(timeZone: zone)
        let asOf = now()
        // Day boundaries in the period that have already begun, for the
        // done days' level-ups.
        var boundaries: [Date] = []
        var day = calendar.day(containing: from)
        while day.start < min(to, asOf) {
            boundaries.append(day.start)
            day = calendar.day(containing: calendar.end(of: day))
        }
        // Workouts are read before the credits: one that lands in between
        // then shows with its XP, never as a day that earned nothing.
        let upcoming = try await (forNudge ? store.plans(for: user).map { plan in
            let moved = moving?.planID == plan.id ? moving?.to : nil
            return UpcomingPlan(plan: plan.with(plannedAt: moved), doneAt: moved ?? plan.plannedAt)
        } : stillAhead(at: asOf, calendar: calendar, for: user))
            .filter { $0.doneAt >= asOf && only?.contains($0.plan.id) ?? true }.sorted { XPForecastPlanRecord.inOrder($0.plan, $1.plan) }
        // A day more than the period: a session begun on its last evening may end after midnight.
        let past = try await forNudge ? [] : store.pastSessions(from: from, to: min(to.addingTimeInterval(86_400), asOf), for: user)
        let workouts = past.filter { $0.source == .workout && $0.occurredAt <= min(to, asOf) }.sorted { $0.occurredAt < $1.occurredAt }
        let ended = try await forNudge ? [] : endedPlans(from: from, to: to, after: past, at: asOf, calendar: calendar, for: user)
        let window = from..<to
        let showsLifts = upcoming.contains { window.contains($0.doneAt) && $0.plan.pastSession?.activity == nil }
        let context = try await planningContext(asOf: asOf, energy: energy, for: user,
                                                checkpoints: boundaries + [from, to], creditsFrom: from,
                                                includingPreviousSets: showsLifts)
        let templates = try await templatesFor(upcoming.map(\.plan.snapshot), for: user)
        let sessions = plannedSessions(upcoming, templates: templates, context: context)
        let period = try XPForecast.forecast(state: context.state, sessions: sessions, horizon: max(to, asOf))
        let lastPlanned = sessions.map(\.plannedAt).max() ?? to
        let ahead = try XPForecast.forecast(state: context.state, sessions: sessions, horizon: max(to, lastPlanned, asOf))

        let periodStart: XPForecast.Standing
        if from <= asOf {
            periodStart = context.standings[from] ?? period.start
        } else {
            periodStart = try XPForecast.forecast(state: context.state, sessions: sessions, horizon: from).plan.end
        }

        let byID = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        let plansByID = Dictionary(uniqueKeysWithValues: upcoming.map { ($0.plan.id, $0.plan) })
        // What Reset goes back to, for the plans that have changes.
        let changed = forNudge ? [] : upcoming.filter { !$0.plan.overrides.isEmpty }
        let unchanged = plannedSessions(changed.map { UpcomingPlan(plan: $0.plan.with(overrides: []), doneAt: $0.doneAt) },
                                        templates: templates, context: context)
        let unchangedByID = Dictionary(uniqueKeysWithValues: unchanged.map { ($0.id, $0) })
        let sessionPayloads = period.sessions.filter { window.contains($0.plannedAt) }.map {
            sessionPayload($0, planned: byID[$0.id]!, routineID: plansByID[$0.id]?.routineID, zone: zone,
                           previous: context.previous, repeating: plansByID[$0.id]?.pastSession?.occurredAt,
                           unchanged: unchangedByID[$0.id])
        }

        // Done days: what the history credited, grouped by local day, or the
        // finished workouts of a day it credited nothing for.
        var actualDays: [XPForecastActualDayPayload] = []
        let creditsByDay = Dictionary(grouping: context.credits, by: { calendar.day(containing: $0.occurredAt).start })
        let workoutsByDay = Dictionary(grouping: workouts, by: { calendar.day(containing: $0.occurredAt).start })
        for start in boundaries {
            let credits = creditsByDay[start] ?? []
            let finished = workoutsByDay[start] ?? []
            guard !credits.isEmpty || !finished.isEmpty else { continue }
            let creditTitles = credits.compactMap { context.titles[$0.entryID] }
            let titles = credits.isEmpty ? finished.map(\.title) : creditTitles
            var xp: [Skill: Double] = [:]
            for credit in credits { for (skill, amount) in credit.xpBySkill { xp[skill, default: 0] += amount } }
            let dayStart = context.standings[start] ?? period.start
            let next = calendar.end(of: calendar.day(containing: start))
            let dayEnd = next <= asOf ? (context.standings[next] ?? period.start) : period.start
            let top = Skill.allCases.filter { (xp[$0] ?? 0) > 0 }.max { (xp[$0] ?? 0) < (xp[$1] ?? 0) }
            // Added up in the skills' own order. A dictionary's order varies, and
            // the last digit of its total with it.
            let skills = XPForecastSkillAmountPayload.rows(xp)
            actualDays.append(XPForecastActualDayPayload(
                day: Self.dayString(start, zone: zone),
                titles: titles,
                xp: skills.reduce(0) { $0 + $1.xp }, skills: skills,
                levelUps: XPForecastLevelUpPayload.rows(before: dayStart.levelsBySkill, after: dayEnd.levelsBySkill),
                powerBefore: dayStart.power, powerAfter: dayEnd.power, topSkill: top?.rawValue,
                kineticsForged: credits.reduce(0) { $0 + (context.kineticsForged[$1.entryID] ?? 0) }))
        }

        let nextPower = ahead.nextPowerLevel.map {
            XPForecastPowerDatePayload(power: $0.power, reachedAt: $0.session.plannedAt, planID: $0.session.id)
        }
        let milestoneTarget = XPForecast.nextPowerMilestone(above: period.start.power)
        // One week of the plan, in local days so that it holds each weekday
        // once whatever time its sessions are planned for. It starts today while
        // a session is still ahead today, or else tomorrow, or else at the first
        // session there is.
        func week(from day: Date) -> [XPForecast.PlannedSession] {
            let end = calendar.calendar.date(byAdding: .day, value: 7, to: calendar.day(containing: day).start) ?? day
            return sessions.filter { $0.plannedAt < end }
        }
        let tomorrow = calendar.end(of: calendar.day(containing: asOf))
        let nextWeek = week(from: sessions.contains { $0.plannedAt < tomorrow } ? asOf : tomorrow)
        let cycle = nextWeek.isEmpty ? sessions.first.map { week(from: $0.plannedAt) } ?? [] : nextWeek
        let milestoneDate = try XPForecast.dateReaching(
            power: milestoneTarget, state: context.state, cycle: cycle, cycleDays: 7,
            calendar: calendar.calendar, maximumCycles: Self.milestoneWeeks)
        var assumptions = context.assumptions
        for session in sessionPayloads { assumptions.append(contentsOf: session.assumptions) }
        // A period that is over ended as it did, whatever has happened since.
        let over = to <= asOf ? context.standings[to].map(XPForecastScenarioPayload.init(endedAt:)) : nil
        return XPForecastPayload(
            asOf: asOf, from: from, to: to, timeZone: timeZone,
            periodStart: .init(periodStart), now: .init(period.start),
            rest: over ?? .init(period.rest), plan: over ?? .init(period.plan),
            sessions: sessionPayloads, actualDays: actualDays, endedPlans: ended.isEmpty ? nil : ended,
            nextPower: nextPower, nextLevellingPlanID: ahead.nextLevellingSession?.id,
            milestone: cycle.isEmpty ? nil : .init(power: milestoneTarget, reachedAt: milestoneDate, planID: nil),
            assumptions: Self.unique(assumptions),
            kineticsBalance: context.state.kineticsWallet.balance,
            kineticsRemainderXP: context.state.kineticsWallet.progressXP)
    }

    // MARK: - Internals

    struct PlanningContext {
        let state: XPForecast.State
        let standings: [Date: XPForecast.Standing]
        let credits: [XPForecast.Credit]
        let titles: [String: String]
        let kineticsForged: [String: Int64]
        let bodyMass: Double?
        let bonusWeekend: BonusWeekend?
        let energyMultiplier: Double
        let energyAssumption: XPForecast.Assumption
        let boosts: [EquipmentXPBoost]
        let outfit: [WornOutfitPiece]
        /// What is worn, and what of it raises Prayer or Endurance now.
        let worn: [WornSlot: ItemID]
        let skillGear: [SkillGearBoost]
        let version: ScoringVersion
        /// The version an activity from the phone is scored under. A server that
        /// counts outfits stamps its own; without them the phone's stands,
        /// `ScoringVersion.current`, whatever this server scores workouts under.
        let activityVersion: ScoringVersion
        let assumptions: [String]
        /// Only session pages need the latest real sets per exercise.
        let previous: [String: XPForecastPreviousPayload]

        /// `state` with no comeback bonus or waiting drink in it, for the
        /// picker. Any session it offers could be the one that uses them, and
        /// the app adds up all that are ticked, so each is worth its own XP
        /// there and the saved plan is what counts them, once. A Whetstone
        /// stays: it pays every session, until it runs out.
        var pickerState: XPForecast.State {
            var state = state
            state.comebackGapStartedAt = nil
            state.waitingDrink = nil
            return state
        }

        func adapterContext(sessionID: String, plannedAt: Date, startsAt: Date? = nil, turn: XPForecast.PlannedSession.Turn? = nil,
                            version: ScoringVersion? = nil) -> RoutinePlanAdapter.Context {
            .init(sessionID: sessionID, plannedAt: plannedAt, version: version ?? self.version, bodyMassKilograms: bodyMass,
                  energyMultiplier: energyMultiplier, energyAssumption: energyAssumption, equipmentBoosts: boosts, outfit: outfit,
                  bonusWeekend: bonusWeekend, startsAt: startsAt, worn: worn, turn: turn)
        }

        /// The same activity again, priced under the version the real one will be.
        /// `title` is the plan's own, which for an exercise says its target.
        func plannedSession(repeating activity: XPForecastPastActivity, title: String? = nil, sessionID: String, plannedAt: Date,
                            startsAt: Date? = nil, turn: XPForecast.PlannedSession.Turn? = nil) -> XPForecast.PlannedSession {
            RoutinePlanAdapter.plannedSession(activity: activity.evidence(), title: title ?? activity.title,
                                              context: adapterContext(sessionID: sessionID, plannedAt: plannedAt, startsAt: startsAt,
                                                                      turn: turn, version: activityVersion))
        }
    }

    /// A saved plan, and when a forecast does it: at its own time, or at the end
    /// of today once that has passed.
    struct UpcomingPlan {
        let plan: XPForecastPlanRecord
        let doneAt: Date
    }

    /// `asOf` is the request's one reading of the clock: a second, later one
    /// would put a period that has ended before the state it starts from.
    func planningContext(asOf: Date, energy: RecoveryEnergyXPTier?, for user: UserID, checkpoints: [Date] = [],
                         creditsFrom: Date? = nil, includingPreviousSets: Bool = false) async throws -> PlanningContext {
        let inputs = try await store.inputs(at: asOf, for: user)
        let multiplier = RecoveryEnergyXPCalculator.multiplier(for: energy ?? .normal).value
        // Pauses are made effective through the farthest instant any part
        // of the forecast reaches, so a pause that is on stays on.
        let farHorizon = asOf.addingTimeInterval(Self.maximumPlanningHorizon + Double(Self.milestoneWeeks) * 7 * 86_400)
        let pauses = XPForecast.decayPauses(raw: inputs.rawDecayPauses, rules: .default, through: farHorizon)
        let folded = try XPForecast.foldRecordingCredits(
            stream: inputs.stream, versions: versions, decayPauses: pauses, decaySpeeds: inputs.decaySpeeds, asOf: asOf,
            kineticsWallet: inputs.kineticsWallet, pendingEnergyMultiplier: multiplier,
            checkpoints: checkpoints, creditsFrom: creditsFrom)
        var state = folded.state
        state.comebackGapStartedAt = inputs.comebackGapStartedAt
        state.paidComebackGaps = inputs.paidComebackGaps
        state.waitingDrink = inputs.waitingDrink
        state.whetstonesLeft = inputs.whetstonesLeft
        state.flexibilityMinutesEarlierToday = inputs.flexibilityMinutesEarlierToday
        var assumptions: [String] = []
        if folded.state.assumedPendingEnergy { assumptions.append(XPForecast.Assumption.pendingEnergyAtTodaysTier.copy) }
        if inputs.rawDecayPauses.contains(where: { $0.end == nil }) { assumptions.append(XPForecast.Assumption.pauseStaysOn.copy) }
        var previous: [String: XPForecastPreviousPayload] = [:]
        if includingPreviousSets {
            // Backdated imports can change scan order. Use the projection's chronology.
            for entry in inputs.stream.sorted(by: { $0.precedes($1) }).reversed() {
                guard case .workout(let workout) = entry, !workout.deleted, workout.occurredAt <= asOf else { continue }
                for exercise in workout.exercises where previous[exercise.id] == nil && !exercise.sets.isEmpty {
                    previous[exercise.id] = XPForecastPreviousPayload(
                        occurredAt: workout.occurredAt,
                        sets: exercise.sets.map { .init(weightKilograms: $0.weightKilograms, repetitions: $0.repetitions,
                                                        kind: XPForecastScoringContextPayload.kindName($0.kind)) })
                }
            }
        }
        let levels = folded.state.accumulator.currentTotals.mapValues(\.peakLevel)
        return PlanningContext(
            state: state, standings: folded.standings, credits: folded.credits, titles: inputs.titlesByEntryID,
            kineticsForged: inputs.kineticsForgedByEntryID,
            bodyMass: inputs.bodyMassKilograms ?? (user == .owner ? configuredBodyMassKilograms : nil),
            bonusWeekend: try await bonusWeekends?.live(at: asOf),
            energyMultiplier: multiplier, energyAssumption: energy == nil ? .energyUnknown : .energyAtTodaysTier,
            boosts: inputs.equippedItemIDs.sorted { $0.rawValue < $1.rawValue }.flatMap { EquipmentCatalog.item($0).xpBoosts }
                + (outfits == nil ? [] : Barbells.boosts(worn: inputs.wornItems, levelsBySkill: levels)),
            outfit: outfits?.wornPieces(inputs.wornItems, levelsBySkill: levels, smithGear: inputs.smithGear) ?? [],
            worn: inputs.wornItems,
            skillGear: scoringVersion.skillGear?.boosts(worn: inputs.wornItems, levelsBySkill: levels) ?? [],
            version: scoringVersion, activityVersion: outfits == nil ? .current : scoringVersion,
            assumptions: assumptions, previous: previous)
    }

    /// The saved plans still ahead for the screens. A later day's always is.
    /// Today's is until the local day ends, even once its time has passed,
    /// unless a session finished today has settled it (`waiting`). A plan left
    /// on an earlier day was missed (`endedPlans`).
    ///
    /// `planID` is left out of the answer and not of the matching: a workout
    /// already done would settle another in its place.
    func stillAhead(leavingOut planID: String? = nil, at asOf: Date, calendar: XPForecastCalendar,
                    for user: UserID) async throws -> [UpcomingPlan] {
        let today = calendar.day(containing: asOf)
        let tomorrow = calendar.end(of: today)
        let plans = try await store.plans(for: user)
        let todays = plans.filter { $0.plannedAt >= today.start && $0.plannedAt < tomorrow }
        // Begun from last night's plan and finished after midnight, it was that plan and none of today's.
        let earlier = Set(plans.filter { $0.plannedAt < today.start }.map(\.id))
        let finished = todays.isEmpty ? [] : try await store.pastSessions(from: today.start, to: asOf, for: user)
            .filter { !earlier.contains($0.planID ?? "") }
        // Which routine it was matters only where there is more than one plan to choose from.
        let standing = todays.count > 1 && finished.contains { $0.routineID != nil } ? try await currentLibrary(for: user)?.standing ?? [:] : [:]
        let waiting = Set(Self.waiting(todays, after: finished, standing: standing).map(\.id))
        // A forecast starts from now, and a week that has ended runs up to
        // now, so a session whose time has passed waits at the day's end.
        let lastMoment = tomorrow.addingTimeInterval(-1)
        return plans.compactMap { plan in
            if plan.id == planID { return nil }
            if plan.plannedAt >= tomorrow { return UpcomingPlan(plan: plan, doneAt: plan.plannedAt) }
            guard waiting.contains(plan.id) else { return nil }
            if plan.plannedAt >= asOf { return UpcomingPlan(plan: plan, doneAt: plan.plannedAt) }
            return lastMoment > asOf ? UpcomingPlan(plan: plan, doneAt: lastMoment) : nil
        }
    }

    /// The plans of the days in `[from, to)` that have ended, in their order, and
    /// whether each was done on its day, by the rule that settles today's
    /// (`waiting`). One that a workout says it was started from is done, though
    /// midnight came before its end. `sessions` are those finished since `from`.
    func endedPlans(from: Date, to: Date, after sessions: [XPForecastPastSession]? = nil, at asOf: Date,
                    calendar: XPForecastCalendar, for user: UserID) async throws -> [XPForecastEndedPlanPayload] {
        let end = min(to, calendar.day(containing: asOf).start)
        let every = try await store.plans(for: user)
        let plans = every.filter { $0.plannedAt >= from && $0.plannedAt < end }
            .sorted(by: XPForecastPlanRecord.inOrder)
        guard !plans.isEmpty else { return [] }
        let finished: [XPForecastPastSession] = if let sessions { sessions } else {
            try await store.pastSessions(from: from, to: min(to.addingTimeInterval(86_400), asOf), for: user)
        }
        let plansByDay = Dictionary(grouping: plans) { calendar.day(containing: $0.plannedAt).start }
        let finishedByDay = Dictionary(grouping: finished) { calendar.day(containing: $0.occurredAt).start }
        let mayChoose = plansByDay.values.contains { $0.count > 1 } && finished.contains { $0.routineID != nil }
        let standing = mayChoose ? try await currentLibrary(for: user)?.standing ?? [:] : [:]
        var missed: Set<String> = []
        for (day, planned) in plansByDay {
            // Begun from an earlier day's plan and finished after midnight, it was that plan and none of this day's.
            let earlier = Set(every.filter { $0.plannedAt < day }.map(\.id))
            let done = (finishedByDay[day] ?? []).filter { !earlier.contains($0.planID ?? "") }
            missed.formUnion(Self.waiting(planned, after: done, standing: standing).map(\.id))
        }
        missed.subtract(finished.compactMap(\.planID))
        return plans.map {
            XPForecastEndedPlanPayload(planID: $0.id, title: $0.snapshot.title ?? "Routine",
                                       day: XPForecastNudges.dayString(calendar.day(containing: $0.plannedAt)), isDone: !missed.contains($0.id))
        }
    }

    /// Those of one day's `plans` that no session of that day has settled, in
    /// their order. Each session, the oldest first, settles one it may: the plan
    /// it was started from, else one of the routine it was done from, else one of
    /// the lift, the run or the swim that it was and nothing else, else the first of the day
    /// it could be. `standing` has the ID a routine goes by now, for the two may
    /// know it by different ones.
    static func waiting(_ plans: [XPForecastPlanRecord], after sessions: [XPForecastPastSession],
                        standing: [String: String] = [:]) -> [XPForecastPlanRecord] {
        var left = plans.sorted(by: XPForecastPlanRecord.inOrder)
        for session in sessions.sorted(by: { ($0.occurredAt, $0.id) < ($1.occurredAt, $1.id) }) {
            let may = left.filter { $0.updatedAt <= session.occurredAt }
            let routineID = session.routineID.map { standing[$0] ?? $0 }, activity = onlyActivity(of: session), lift = onlyLift(of: session)
            let settled = may.first { $0.id == session.planID }
                ?? may.first { routineID != nil && (standing[$0.routineID] ?? $0.routineID) == routineID }
                ?? may.first { lift != nil && $0.pastSession?.templateID == lift }
                ?? may.first { activity != nil && onlyActivity(of: $0) == activity }
                ?? may.first { couldBe(session, $0) }
            left.removeAll { $0.id == settled?.id }
        }
        let waiting = Set(left.map(\.id))
        return plans.filter { waiting.contains($0.id) }
    }

    /// Whether a session that does not say which plan it was could be this one.
    /// A plan of a run, or of any one activity, takes that activity and no other,
    /// from Health or in a workout: a lift should not cancel it. Any other plan
    /// takes any gym workout, and nothing that only Health recorded: a walk to
    /// work should not cancel an evening session.
    private static func couldBe(_ session: XPForecastPastSession, _ plan: XPForecastPlanRecord) -> Bool {
        let planned = onlyActivity(of: plan)
        switch session.content {
        case .workout(let done): return planned == nil || activities(in: done).contains(planned)
        case .activity(let done): return planned == done.activity
        }
    }

    /// The exercise a workout was, where it had one and no other.
    private static func onlyLift(of session: XPForecastPastSession) -> String? {
        guard case .workout(let done) = session.content else { return nil }
        let lifted = Set((done.exercises ?? []).map(\.exerciseTemplateID))
        return lifted.count == 1 ? lifted.first ?? nil : nil
    }

    private static func onlyActivity(of plan: XPForecastPlanRecord) -> ActivityType? {
        plan.pastSession?.activity?.activity ?? onlyActivity(of: plan.snapshot)
    }

    private static func onlyActivity(of session: XPForecastPastSession) -> ActivityType? {
        switch session.content {
        case .workout(let done): onlyActivity(of: done)
        case .activity(let done): done.activity
        }
    }

    /// What a routine of a run, a ride or a swim, and nothing else, plans.
    /// Health cannot tell that a lift was done. Nor does it settle "general
    /// cardio", which stands for fourteen of Hevy's exercises.
    private static func onlyActivity(of routine: HevyRoutine) -> ActivityType? {
        let planned = activities(in: routine)
        guard planned.count == 1, let activity = planned.first ?? nil, activity != .mixedCardio else { return nil }
        return activity
    }

    /// What its exercises are, with nil among them for a lift.
    private static func activities(in routine: HevyRoutine) -> Set<ActivityType?> {
        Set((routine.exercises ?? []).map { exercise in
            exercise.exerciseTemplateID.flatMap { HevyActivityAdapter.activityByTemplateID[$0] }
        })
    }

    /// Plans from now on. A plan whose day has passed is not forecast. Whether
    /// it was done is `endedPlans`.
    private func plannedSessions(_ plans: [UpcomingPlan], context: PlanningContext, for user: UserID) async throws -> [XPForecast.PlannedSession] {
        let upcoming = plans.filter { $0.doneAt >= context.state.asOf }
        return plannedSessions(upcoming, templates: try await templatesFor(upcoming.map(\.plan.snapshot), for: user), context: context)
    }

    func plannedSessions(_ upcoming: [UpcomingPlan], templates: [String: HevyExerciseTemplate],
                                 context: PlanningContext) -> [XPForecast.PlannedSession] {
        upcoming.map { next in
            let plan = next.plan
            // A session whose time has passed would begin now, so it is in the
            // bonus weekend that is open now, not in one it was planned for.
            let startsAt = max(plan.plannedAt, context.state.asOf)
            if let activity = plan.pastSession?.activity {
                return context.plannedSession(repeating: activity, title: plan.snapshot.title, sessionID: plan.id, plannedAt: next.doneAt,
                                              startsAt: startsAt, turn: plan.turn)
            }
            return RoutinePlanAdapter.plannedSession(routine: plan.snapshot, templates: templates, overrides: plan.overrides,
                                                     context: context.adapterContext(sessionID: plan.id, plannedAt: next.doneAt, startsAt: startsAt,
                                                                                     turn: plan.turn))
        }
    }

    func templatesFor(_ routines: [HevyRoutine], for user: UserID) async throws -> [String: HevyExerciseTemplate] {
        let ids = Set(routines.flatMap { ($0.exercises ?? []).compactMap(\.exerciseTemplateID) })
        guard !ids.isEmpty else { return [:] }
        return try await templates.templates(forIDs: ids.sorted(), for: user)
    }

    /// The routines a player has: those Ironroad keeps from Hevy, and their own.
    struct CurrentLibrary: Sendable {
        let library: HevyRoutineLibrary
        let kept: KeptRoutineLibrary
        let own: [String: RoutineDocument]
        /// Every ID a routine has gone by, to the one it goes by now.
        let standing: [String: String]

        /// When Hevy was last read. Nil if it never was.
        var fetchedAt: Date? { kept.takenAt }

        /// By any ID it has gone by, for a list read before a change, a plan and
        /// a workout already done all ask by an old one.
        func routine(id: String) -> (routine: HevyRoutine, folderTitle: String?)? {
            guard let name = standing[id] else { return nil }
            for folder in library.folders {
                if let routine = folder.routines.first(where: { $0.id == name }) { return (routine, folder.id == nil ? nil : folder.title) }
            }
            return nil
        }

        /// The one of Hevy's that a routine is, or that it stands over.
        func hevys(_ id: String?) -> KeptRoutineLibrary.Routine? {
            let source = id.flatMap { own[$0]?.sourceRoutineID } ?? id
            return kept.routines.first { $0.id == source }
        }

        /// Ready-made routines, for a player who has none.
        var isReadyMade = false

        func isFromHevy(_ id: String?) -> Bool { id.flatMap { own[$0] }.map(\.isFromHevy) ?? true }
    }

    func currentLibrary(for user: UserID) async throws -> CurrentLibrary? {
        var kept = try await ownRoutines?.library(for: user) ?? .empty
        // Once: what the server before this one last read of Hevy.
        if kept.takenAt == nil, let cached = try await store.cachedLibrary(for: user),
           cached.connection == (try await routineSource(for: user))?.tag {
            if let ownRoutines {
                _ = try await ownRoutines.take(cached.library, for: user)
                kept = try await ownRoutines.library(for: user)
            } else {
                kept = kept.taking(cached.library, own: []).library
            }
        }
        let live = try await ownRoutines?.live(for: user) ?? []
        // An exercise the player made is called what they call it now.
        let made = Set(live.flatMap { $0.exercises.map(\.templateID) }).filter(OwnExerciseID.isOwn).sorted()
        let names = try await made.isEmpty ? [:] : templates.knownTemplates(forIDs: made, for: user).compactMapValues(\.title)
        let own = live.map { $0.calling(names) }
        guard kept.takenAt != nil || !own.isEmpty else { return nil }
        return CurrentLibrary(library: kept.library(own: own.map(OwnRoutineAdapter.routine), documents: own), kept: kept,
                              own: Dictionary(own.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }), standing: kept.standing(own: own))
    }

    /// What planning offers: the player's routines, and the ready-made ones that
    /// TRAIN offers too.
    private func planningLibrary(for user: UserID) async throws -> CurrentLibrary? {
        let library = try await currentLibrary(for: user)
        guard offersStarters(user), let ownRoutines else { return library }
        let listed = library?.library, hasNone = listed?.isEmpty ?? true, instant = now()
        let documents = try await ownRoutines.starters(for: user).offered(besideNone: hasNone).map { $0.document(at: instant) }
        guard !documents.isEmpty else { return library }
        let kept = library?.kept ?? .empty
        let folders = (listed?.folders ?? []).enumerated().compactMap { place, folder in
            folder.id.map { HevyRoutineFolder(id: $0, index: Double(place), title: folder.title) }
        }
        return CurrentLibrary(
            library: HevyRoutineLibrary(routines: (listed?.folders ?? []).flatMap(\.routines) + documents.map(OwnRoutineAdapter.routine),
                                        folders: folders, fetchedAt: listed?.fetchedAt ?? kept.takenAt ?? .distantPast),
            kept: kept, own: (library?.own ?? [:]).merging(documents.map { ($0.id, $0) }) { mine, _ in mine },
            standing: (library?.standing ?? [:]).merging(kept.standing(own: documents)) { mine, _ in mine }, isReadyMade: hasNone)
    }

    /// Routines of `library` with the sets START would begin with, which is what
    /// planning prices, shows and saves. The library itself stays as the player
    /// and Hevy wrote it.
    func offered(_ routines: [HevyRoutine], in library: CurrentLibrary?, for user: UserID) async throws -> [HevyRoutine] {
        let ids = Set(routines.flatMap { ($0.exercises ?? []).compactMap(\.exerciseTemplateID) }).sorted()
        guard let workouts, !ids.isEmpty else { return routines }
        let last = try await workouts.lastSets(templateIDs: ids, for: user).mapValues(\.offered)
        let known = try await templates.knownTemplates(forIDs: ids, for: user)
        return routines.map { OfferedSets.offered($0, own: $0.id.flatMap { library?.own[$0] }, templates: known, last: last) }
    }

    private func offered(_ id: String, in library: CurrentLibrary, for user: UserID) async throws -> (routine: HevyRoutine, folderTitle: String?)? {
        guard let match = library.routine(id: id) else { return nil }
        return (try await offered([match.routine], in: library, for: user)[0], match.folderTitle)
    }

    private func libraryPayload(cached: CurrentLibrary?, problem: XPForecastLibraryProblem?, update: RoutineUpdate? = nil, plannedAt: Date?,
                                weekStart: Date?, weekEnd: Date?, timeZone: String, energy: RecoveryEnergyXPTier?,
                                for user: UserID) async throws -> XPForecastRoutineLibraryPayload {
        let takesExercises = offersStarters(user) ? true : nil
        guard let cached else {
            return XPForecastRoutineLibraryPayload(fetchedAt: nil, problem: problem, folders: [], weekXP: nil, weekKinetics: nil,
                                                   takesExercises: takesExercises, takesLifts: takesExercises)
        }
        let library = cached.library
        var estimates: [String: XPForecastRoutineEstimatePayload] = [:]
        var weekXP: Double?
        var weekKinetics: Int64?
        var weekKineticsRemainderXP: Double?
        let asOf = now()
        if let plannedAt, plannedAt >= asOf {
            let calendar = XPForecastCalendar(timeZone: try Self.zone(timeZone))
            let upcoming = try await stillAhead(at: asOf, calendar: calendar, for: user)
            let context = try await planningContext(asOf: asOf, energy: energy, for: user, creditsFrom: weekStart)
            let sessions = try await plannedSessions(upcoming, context: context, for: user)
            let horizon = max(weekEnd ?? plannedAt, plannedAt)
            let base = try XPForecast.forecast(state: context.state, sessions: sessions, horizon: horizon)
            // What the week has earned, then its own sessions still ahead: the
            // plan runs from now, so for a later week it holds others too.
            let ahead = base.sessions.filter { $0.plannedAt >= weekStart ?? .distantPast && $0.plannedAt < weekEnd ?? .distantFuture }
            weekXP = context.credits.reduce(0) { $0 + $1.xpBySkill.total } + ahead.reduce(0) { $0 + $1.xp }
            weekKinetics = context.credits.reduce(0) { $0 + (context.kineticsForged[$1.entryID] ?? 0) }
                + ahead.reduce(0) { $0 + $1.kineticsForged }
            weekKineticsRemainderXP = base.plan.kineticsWallet.progressXP
            let routines = try await offered(library.folders.flatMap(\.routines), in: cached, for: user)
            // The ready-made ones are there before the list of exercises has ever
            // been read, and are offered then too, with no estimate.
            let templates = cached.isReadyMade ? try await templates.knownTemplates(forIDs: Set(routines.flatMap {
                ($0.exercises ?? []).compactMap(\.exerciseTemplateID)
            }).sorted(), for: user) : try await templatesFor(routines, for: user)
            for routine in routines {
                guard let id = routine.id else { continue }
                let candidate = RoutinePlanAdapter.plannedSession(
                    routine: routine, templates: templates,
                    context: context.adapterContext(sessionID: "candidate", plannedAt: plannedAt))
                estimates[id] = try estimate(candidate, beside: sessions, context: context)
            }
        }
        return XPForecastRoutineLibraryPayload(
            fetchedAt: cached.fetchedAt, problem: problem,
            folders: library.folders.map { folder in
                XPForecastRoutineFolderPayload(folderID: folder.id, title: folder.title, routines: folder.routines.compactMap { routine in
                    guard let id = routine.id else { return nil }
                    return XPForecastRoutineSummaryPayload(
                        id: id, title: routine.title ?? "Routine", revision: routine.revision,
                        exerciseCount: routine.exercises?.count ?? 0, estimate: estimates[id],
                        isFromHevy: cached.isFromHevy(id), isNewerInHevy: cached.hevys(id)?.sent != nil)
                })
            },
            weekXP: weekXP, weekKinetics: weekKinetics, weekKineticsRemainderXP: weekKineticsRemainderXP, update: update,
            takesExercises: takesExercises, takesLifts: takesExercises)
    }

    /// `repeating` is when a repeated past session was done, so its
    /// heart-rate assumption can name the day. `unchanged` is the same session
    /// without the plan's changes, if it has any.
    func sessionPayload(_ result: XPForecast.SessionForecast, planned: XPForecast.PlannedSession, routineID: String?,
                        zone: TimeZone, previous: [String: XPForecastPreviousPayload],
                        repeating: Date? = nil, unchanged: XPForecast.PlannedSession? = nil) -> XPForecastSessionPayload {
        XPForecastSessionPayload(
            planID: result.id, routineID: routineID, title: result.title, plannedAt: result.plannedAt,
            day: Self.dayString(result.plannedAt, zone: zone),
            xp: result.xp, skills: XPForecastSkillAmountPayload.rows(result.xpBySkill),
            muscleMemoryXP: result.muscleMemoryBySkill.total,
            powerBefore: result.before.power, powerAfter: result.after.power,
            totalLevelBefore: result.before.totalLevel, totalLevelAfter: result.after.totalLevel,
            levelUps: XPForecastLevelUpPayload.rows(before: result.before.levelsBySkill, after: result.after.levelsBySkill),
            nextLevels: Skill.allCases.compactMap { skill in
                guard let next = result.nextLevels[skill], (result.xpBySkill[skill] ?? 0) > 0 else { return nil }
                return .init(skill: skill.rawValue, level: next.level, xpRemaining: next.xpRemaining, repeats: next.repeats)
            },
            kineticsForged: result.kineticsForged, topSkill: result.topSkill?.rawValue,
            coverage: .init(result.coverage), assumptions: result.assumptions.map { assumption in
                if assumption == .whetstone { return Whetstone.forecastMessage(result.whetstoneXP) }
                guard assumption == .heartRateEffortRepeated, let repeating else { return assumption.copy }
                return "Repeats the heart-rate effort of your session on \(XPForecastText.shortDate(repeating, calendar: XPForecastCalendar(timeZone: zone)))."
            },
            exercises: (result.exercises.map(\.exerciseID) + planned.editableExerciseIDs.filter { id in
                !result.exercises.contains { $0.exerciseID == id }
            }).map { id in
                let forecast = result.exercises.first { $0.exerciseID == id }
                var weighted = 0
                let sets = planned.editableSets(exerciseID: id).map { set -> XPForecastPlannedSetPayload in
                    let kind = XPForecastScoringContextPayload.kindName(set.kind)
                    if set.isUnweighted {
                        // No weight yet, so no XP: the engine never sees it.
                        return XPForecastPlannedSetPayload(
                            exerciseIndex: set.coordinate?.exerciseIndex, setIndex: set.coordinate?.setIndex ?? 0,
                            weightKilograms: 0, repetitions: set.repetitions, kind: kind, xp: 0, isScored: false, message: nil)
                    }
                    defer { weighted += 1 }
                    let row = forecast?.sets.indices.contains(weighted) == true ? forecast?.sets[weighted] : nil
                    return XPForecastPlannedSetPayload(
                        exerciseIndex: set.coordinate?.exerciseIndex, setIndex: set.coordinate?.setIndex ?? row?.setIndex ?? 0,
                        weightKilograms: set.weightKilograms, repetitions: set.repetitions, kind: kind,
                        xp: row?.xpBySkill.total ?? 0, isScored: row?.isScored ?? false, message: row?.message)
                }
                let routineSets = unchanged.map { XPForecastScoringContextPayload.sets(of: id, in: $0) }
                return XPForecastExercisePayload(
                    exerciseID: id, title: forecast?.title ?? planned.exerciseTitles[id] ?? id, xp: forecast?.xp ?? 0,
                    skills: forecast.map { XPForecastSkillAmountPayload.rows($0.xpBySkill) } ?? [],
                    sets: sets, previous: previous[id],
                    usesBodyMass: planned.bodyMassExerciseIDs.contains(id),
                    unweightedSetCount: planned.editableSets(exerciseID: id).filter(\.isUnweighted).count,
                    routineSets: routineSets == XPForecastScoringContextPayload.sets(of: id, in: planned) ? nil : routineSets)
            },
            activities: result.activities.map {
                XPForecastActivityPayload(title: $0.title, xp: Self.credited($0.baseXPBySkill, from: result),
                                          skills: XPForecastSkillAmountPayload.rows($0.baseXPBySkill), activity: $0.activity)
            },
            scoringContext: planned.editableExerciseIDs.isEmpty ? nil : XPForecastScoringContextPayload(
                session: planned, comebackMultiplier: result.comebackMultiplier, drinkMultiplier: result.drinkMultiplier,
                totalsBefore: result.totalsBefore, rollingBests: result.rollingBestsBefore))
    }

    /// An activity's share of the session's credited XP: its skills' credit
    /// split by base XP where lifting shares a skill. A Whetstone's is not in it.
    static func credited(_ base: [Skill: Double], from result: XPForecast.SessionForecast) -> Double {
        var liftingBySkill: [Skill: Double] = [:]
        for exercise in result.exercises { for (skill, xp) in exercise.xpBySkill { liftingBySkill[skill, default: 0] += xp } }
        return base.keys.reduce(0) { total, skill in
            total + max(0, (result.xpBySkill[skill] ?? 0) - (result.whetstoneBySkill[skill] ?? 0) - (liftingBySkill[skill] ?? 0))
        }
    }

    private func planPayload(_ plan: XPForecastPlanRecord, library: CurrentLibrary?) throws -> XPForecastPlanPayload {
        let zone = try Self.zone(plan.timeZone), past = plan.pastSession
        return XPForecastPlanPayload(
            id: plan.id, routineID: plan.routineID, routineTitle: plan.snapshot.title ?? "Routine",
            folderTitle: plan.folderTitle, sourceRevision: plan.snapshot.revision,
            plannedAt: plan.plannedAt, timeZone: plan.timeZone, day: Self.dayString(plan.plannedAt, zone: zone),
            overrides: plan.overrides.map {
                XPForecastOverridePayload(exerciseIndex: $0.exerciseIndex, setIndex: $0.setIndex,
                                          weightKilograms: $0.weightKilograms, repetitions: $0.repetitions, kind: $0.kind)
            },
            source: Self.source(of: plan, in: library), createdAt: plan.createdAt, updatedAt: plan.updatedAt,
            kind: plan.kind, sourceDate: past?.isByItself == true ? nil : past?.occurredAt, exercise: past?.exercise)
    }

    /// A past-session plan is its own copy of something already done: it is
    /// never newer elsewhere and never deleted from the routine library.
    private static func source(of plan: XPForecastPlanRecord, in library: CurrentLibrary?) -> XPForecastPlanSource {
        guard plan.kind == .routine else { return .current }
        // A ready-made routine never changes. It can leave the list without
        // having been deleted: the player has made it, or another, their own.
        if StarterRoutines.isStarter(plan.routineID) { return .current }
        // Hevy may never have been read, but the player's own are always known.
        guard let library else { return RoutineDocument.isOwn(plan.routineID) ? .deleted : .current }
        guard let current = library.routine(id: plan.routineID)?.routine else { return .deleted }
        // The weights offered in one of the player's own move after every
        // workout, and that is no new version of it. Two of theirs may both be
        // at the same revision.
        if RoutineDocument.isOwn(current.id ?? "") {
            return current.id == plan.snapshot.id && current.revision == plan.snapshot.revision ? .current : .newerAvailable
        }
        // Hevy's time of change says it, for the plan's copy may hold other
        // weights. A routine Hevy gave no time is compared by what is in it.
        if let revision = current.revision { return revision == plan.snapshot.revision ? .current : .newerAvailable }
        return plan.snapshot.revision == nil && RoutineContents(current) == RoutineContents(plan.snapshot) ? .current : .newerAvailable
    }

    private func validatePlannable(_ date: Date, zone: TimeZone) throws {
        let calendar = XPForecastCalendar(timeZone: zone)
        guard date.timeIntervalSince1970.isFinite,
              calendar.canPlan(calendar.day(containing: date), today: now()) else {
            throw XPForecastServiceError.invalidRequest("plannedAt")
        }
        guard date.timeIntervalSince(now()) <= Self.maximumPlanningHorizon else {
            throw XPForecastServiceError.invalidRequest("plannedAt")
        }
    }

    private static func isValid(_ override: XPForecastOverridePayload) -> Bool {
        guard override.exerciseIndex >= 0, override.exerciseIndex < 100, override.setIndex >= 0, override.setIndex < 100 else {
            return false
        }
        if let weight = override.weightKilograms, !(weight.isFinite && weight >= 0 && weight <= 1_000) { return false }
        if let reps = override.repetitions, !(reps.isFinite && reps > 0 && reps <= 1_000) { return false }
        if let kind = override.kind, !["normal", "warmup", "dropset", "failure"].contains(kind) { return false }
        return true
    }

    static func zone(_ identifier: String) throws -> TimeZone {
        guard !identifier.isEmpty, let zone = TimeZone(identifier: identifier) else {
            throw XPForecastServiceError.invalidRequest("timeZone")
        }
        return zone
    }

    static func dayString(_ date: Date, zone: TimeZone) -> String {
        let day = XPForecastCalendar(timeZone: zone).day(containing: date)
        return String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
    }

    static func problem(_ error: HevyError) -> XPForecastLibraryProblem {
        switch error {
        case .unauthorised: .unauthorised
        case .rateLimited: .throttled
        default: .unavailable
        }
    }

    private static func unique(_ items: [String]) -> [String] {
        var seen: Set<String> = []
        return items.filter { seen.insert($0).inserted }
    }
}
