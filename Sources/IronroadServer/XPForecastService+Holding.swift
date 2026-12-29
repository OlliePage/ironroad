import Foundation
import HevyKit
import IronroadCore

extension XPForecastService {
    /// The player's own workouts and what each keeps from fading: the routines
    /// they keep, then anything else they did in the last 90 days, runs and
    /// rides included. Newest first, routines never done last.
    public func holdingWorkouts(for user: UserID) async throws -> [HoldingWorkout] {
        try await holdingSources(for: user).found.map(\.workout)
    }

    /// The same for Home: with the levels each would bring at `plannedAt`,
    /// beside the plan, and with what the plan already has.
    public func holding(plannedAt: Date?, timeZone: String, energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> HoldingWorkoutsPayload {
        let (found, templates) = try await holdingSources(for: user)
        let asOf = now()
        guard let plannedAt, plannedAt >= asOf else { return HoldingWorkoutsPayload(workouts: found.map(\.workout)) }
        let calendar = XPForecastCalendar(timeZone: try Self.zone(timeZone))
        let upcoming = try await stillAhead(at: asOf, calendar: calendar, for: user)
            .sorted { $0.doneAt == $1.doneAt ? XPForecastPlanRecord.inOrder($0.plan, $1.plan) : $0.doneAt < $1.doneAt }
        let context = try await planningContext(asOf: asOf, energy: energy, for: user)
        let planTemplates = try await templatesFor(upcoming.map(\.plan.snapshot), for: user)
        let saved = plannedSessions(upcoming, templates: planTemplates, context: context)

        let workouts = try found.map { workout, source in
            let candidate = switch source {
            case .workout(let routine):
                RoutinePlanAdapter.plannedSession(routine: routine, templates: templates,
                                                  context: context.adapterContext(sessionID: "candidate", plannedAt: plannedAt))
            case .activity(let done): context.plannedSession(repeating: done, sessionID: "candidate", plannedAt: plannedAt)
            }
            // As the picker works a session out, so that its page agrees with this row.
            let result = try XPForecast.forecast(state: context.pickerState, sessions: saved + [candidate], horizon: plannedAt)
            return workout.levelling(result.sessions.first { $0.id == candidate.id }.map(Self.levelUps) ?? [])
        }

        let whole = try saved.last.map { try XPForecast.forecast(state: context.state, sessions: saved, horizon: max($0.plannedAt, asOf)) }
        let planned = upcoming.map { next in
            let plan = next.plan, result = whole?.sessions.first { $0.id == plan.id }
            let paid = plan.pastSession?.activity.map(skills(of:)) ?? skills(of: plan.snapshot, templates: planTemplates)
            return HoldingPlan(id: plan.id, plannedAt: next.doneAt, workout: HoldingWorkout(
                id: plan.kind == .pastSession ? plan.routineID : "routine:\(plan.routineID)", title: plan.snapshot.title ?? "Routine",
                skills: paid, lastDoneAt: nil, templateID: plan.snapshot.exercises?.first?.exerciseTemplateID,
                levelUps: result.map(Self.levelUps)), topSkill: result?.topSkill?.rawValue)
        }
        return HoldingWorkoutsPayload(workouts: workouts, planned: planned)
    }

    private static func levelUps(_ session: XPForecast.SessionForecast) -> [XPForecastLevelUpPayload] {
        XPForecastLevelUpPayload.rows(before: session.before.levelsBySkill, after: session.after.levelsBySkill)
    }

    /// Each with what it is made of, to be worked out again.
    private func holdingSources(for user: UserID) async throws
        -> (found: [(workout: HoldingWorkout, source: XPForecastPastSession.Content)], templates: [String: HevyExerciseTemplate]) {
        let past = try await latestPastSessions(for: user)
        let library = try await currentLibrary(for: user)
        let routines = try await offered((library?.library.folders ?? []).flatMap(\.routines).filter { $0.id != nil }, in: library, for: user)
        func key(_ title: String?) -> String { (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        var lastDone: [String: Date] = [:]
        for session in past where session.source == .workout { lastDone[key(session.title)] = session.occurredAt }

        let kept = Set(routines.map { key($0.title) })
        let others = past.filter { $0.source == .activity || !kept.contains(key($0.title)) }
        let templates = try await templatesFor(routines + others.compactMap {
            if case .workout(let done) = $0.content { return done }
            return nil
        }, for: user)

        let mine: [(workout: HoldingWorkout, source: XPForecastPastSession.Content)] = routines.map { routine in
            (HoldingWorkout(id: "routine:\(routine.id ?? "")", title: routine.title ?? "Routine",
                            skills: skills(of: routine, templates: templates), lastDoneAt: lastDone[key(routine.title)],
                            templateID: routine.exercises?.first?.exerciseTemplateID), .workout(routine))
        } + others.map { session in
            let (paid, picture): ([Skill], String?) = switch session.content {
            case .workout(let done): (skills(of: done, templates: templates), done.exercises?.first?.exerciseTemplateID)
            case .activity(let done): (skills(of: done), nil)
            }
            return (HoldingWorkout(id: session.id, title: session.title, skills: paid, lastDoneAt: session.occurredAt,
                                   templateID: picture), session.content)
        }
        let found = mine.enumerated().filter { !$1.workout.skills.isEmpty }.sorted {
            ($1.element.workout.lastDoneAt ?? .distantPast, $0.offset) < ($0.element.workout.lastDoneAt ?? .distantPast, $1.offset)
        }.map(\.element)
        return (found, templates)
    }

    private func skills(of done: XPForecastPastActivity) -> [Skill] {
        var evidence = done.evidence()
        // One planned with no target trains what it trains all the same: ten
        // minutes of it, as for a routine that does not say how long.
        if evidence.activeSeconds == nil, evidence.elapsedSeconds == nil { evidence.activeSeconds = 600 }
        let shares = skillShares(of: evidence)
        return Skill.allCases.filter { (shares[$0] ?? 0) > 0 }
    }

    private func skills(of routine: HevyRoutine, templates: [String: HevyExerciseTemplate]) -> [Skill] {
        let paid = (routine.exercises ?? []).reduce(into: Set<Skill>()) { found, exercise in
            guard let template = exercise.exerciseTemplateID.flatMap({ templates[$0] }) else { return }
            // A long run pays Endurance and a short one Conditioning, so its own length decides.
            let seconds = (exercise.sets ?? []).compactMap(\.durationSeconds).reduce(0) { $0 + Double($1) }
            for (skill, share) in skillShares(of: template, activeSeconds: seconds > 0 ? seconds : 600) where share > 0 { found.insert(skill) }
        }
        return Skill.allCases.filter(paid.contains)
    }

    /// How an exercise's XP is split between skills, adding up to 1. Empty when it pays nothing.
    func skillShares(of template: HevyExerciseTemplate, activeSeconds: Double = 600) -> [Skill: Double] {
        if let activity = HevyActivityAdapter.activity(of: template) {
            return skillShares(of: ActivityEvidence(activity: activity.type, source: .hevy, activeSeconds: activeSeconds))
        }
        if case .nothing = template.scoring(under: scoringVersion.lifting) { return [:] }
        return Dictionary(uniqueKeysWithValues: MuscleGroupAttribution.attribution(for: template).shares.map { ($0.skill, $0.share) })
    }

    private func skillShares(of evidence: ActivityEvidence) -> [Skill: Double] {
        let shares = (try? ActivityScoring.score(evidence, version: scoringVersion).skillShares) ?? [:]
        let whole = shares.total
        return whole > 0 ? shares.mapValues { $0 / whole } : [:]
    }
}

private extension HoldingWorkout {
    func levelling(_ levelUps: [XPForecastLevelUpPayload]) -> HoldingWorkout {
        HoldingWorkout(id: id, title: title, skills: skills, lastDoneAt: lastDoneAt, templateID: templateID, levelUps: levelUps)
    }
}
