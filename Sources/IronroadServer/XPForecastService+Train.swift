import Foundation
import HevyKit
import IronroadCore

/// The forecast's figures, for a workout being logged now instead of one
/// planned for later.
extension XPForecastService {
    /// What the player and each of `templateIDs` are scored with at `instant`.
    /// The answers come out of a forecast of a made-up routine with one priced
    /// set of each, so that an exercise has its shares, its best and its gear
    /// however little the routine says about it. One that pays no lifting XP is
    /// missing from `exercises`.
    ///
    /// `startedAt` is when the workout began; `instant` when nothing has.
    func scoringFigures(
        for templateIDs: [String], templates: [String: HevyExerciseTemplate], startedAt: Date?, at instant: Date,
        energy: RecoveryEnergyXPTier?, for user: UserID
    ) async throws -> (player: TrainPlayerFigures, scoring: XPForecastScoringContextPayload) {
        let context = try await planningContext(asOf: instant, energy: energy, for: user)
        let probe = RoutinePlanAdapter.plannedSession(
            routine: HevyRoutine(id: "probe", title: "Probe", exercises: templateIDs.map { id in
                HevyRoutineExercise(title: templates[id]?.title, exerciseTemplateID: id,
                                    sets: [HevyRoutineSet(type: .normal, weightKg: 1, reps: 1, durationSeconds: 60)])
            }),
            templates: templates, context: context.adapterContext(sessionID: "probe", plannedAt: instant))
        let forecast = try XPForecast.forecast(state: context.state, sessions: [probe], horizon: instant)
        let scoring = XPForecastScoringContextPayload(
            session: probe, totalsBefore: forecast.sessions[0].totalsBefore, rollingBests: forecast.sessions[0].rollingBestsBefore)

        // The forecast's own multipliers are for a session still to begin. One
        // that has begun is judged as the scorer will judge it: a weekend counts
        // if the workout starts or ends in it, and a gap ends where it started.
        let began = min(startedAt ?? instant, instant)
        var weekend = try await bonusWeekends?.live(at: instant)
        if weekend == nil, began < instant { weekend = try await bonusWeekends?.live(at: began) }
        let comeback = Comeback.earned(start: began, previousEnd: context.state.comebackGapStartedAt,
                                       paidGaps: context.state.paidComebackGaps)?.multiplier
        let drink = context.state.waitingDrink.flatMap { $0.isUsed(withComeback: comeback ?? 1) ? $0.multiplier : nil }
        return (TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: context.version.id, instant: instant, bodyMassKilograms: context.bodyMass,
            energyMultiplier: context.energyMultiplier, trainingMultiplier: weekend == nil ? nil : BonusWeekend.multiplier,
            comebackMultiplier: comeback, drinkMultiplier: drink,
            flexibilityMinutesEarlierToday: context.flexibilityMinutesEarlierToday, totalsBefore: scoring.totalsBefore,
            skillGear: context.skillGear.isEmpty ? nil : context.skillGear), scoring)
    }

    /// The levels each of `routines` would bring if it were done now, in the
    /// same order. The player's history is read once for all.
    func levelsInReach(_ routines: [HevyRoutine], templates: [String: HevyExerciseTemplate],
                       at instant: Date, energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> [[XPForecastLevelUpPayload]] {
        guard !routines.isEmpty else { return [] }
        let context = try await planningContext(asOf: instant, energy: energy, for: user)
        return try routines.map { routine in
            let session = RoutinePlanAdapter.plannedSession(
                routine: routine, templates: templates,
                context: context.adapterContext(sessionID: "today", plannedAt: instant))
            guard let done = try XPForecast.forecast(state: context.state, sessions: [session], horizon: instant).sessions.first else {
                return []
            }
            return XPForecastLevelUpPayload.rows(before: done.before.levelsBySkill, after: done.after.levelsBySkill)
        }
    }

    /// The plans still ahead today, the first first, each with what it pays in
    /// the week: its changes on it, beside the others. What a Whetstone adds is
    /// not in it, as it is not in the figure the workout itself runs up and is
    /// paid, but on a line of its own there. With none planned the player's
    /// history is not read.
    func plannedToday(at instant: Date, timeZone: String, energy: RecoveryEnergyXPTier?, for user: UserID) async throws
        -> [(plan: XPForecastPlanRecord, xp: Double?)] {
        let calendar = XPForecastCalendar(timeZone: try Self.zone(timeZone))
        let tomorrow = calendar.end(of: calendar.day(containing: instant))
        let today = try await stillAhead(at: instant, calendar: calendar, for: user).filter { $0.doneAt < tomorrow }
            .sorted { ($0.plan.plannedAt, $0.plan.createdAt, $0.plan.id) < ($1.plan.plannedAt, $1.plan.createdAt, $1.plan.id) }
        guard let last = today.map(\.doneAt).max() else { return [] }
        let context = try await planningContext(asOf: instant, energy: energy, for: user)
        // Those Hevy has not told us of leave a gap in the figure, never the tab empty.
        let ids = Set(today.flatMap { $0.plan.snapshot.exercises ?? [] }.compactMap(\.exerciseTemplateID)).sorted()
        let known = ids.isEmpty ? [:] : try await templates.knownTemplates(forIDs: ids, for: user)
        let sessions = plannedSessions(today, templates: known, context: context)
        let paid = try XPForecast.forecast(state: context.state, sessions: sessions, horizon: last).sessions
        return today.map { next in
            let session = paid.first { $0.id == next.plan.id }
            return (next.plan, session.flatMap { $0.coverage.estimatedExerciseCount == 0 ? nil : $0.xp - $0.whetstoneXP })
        }
    }
}
