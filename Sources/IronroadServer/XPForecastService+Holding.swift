import Foundation
import HevyKit
import IronroadCore

extension XPForecastService {
    /// The player's own workouts and what each keeps from fading: the routines
    /// they keep, then anything else they did in the last 90 days, runs and
    /// rides included. Newest first, routines never done last.
    public func holdingWorkouts(for user: UserID) async throws -> [HoldingWorkout] {
        let past = try await latestPastSessions(for: user)
        let routines = (try await currentLibrary(for: user)?.library.folders ?? []).flatMap(\.routines).filter { $0.id != nil }
        func key(_ title: String?) -> String { (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        var lastDone: [String: Date] = [:]
        for session in past where session.source == .workout { lastDone[key(session.title)] = session.occurredAt }

        let kept = Set(routines.map { key($0.title) })
        let others = past.filter { $0.source == .activity || !kept.contains(key($0.title)) }
        let templates = try await templatesFor(routines + others.compactMap {
            if case .workout(let done) = $0.content { return done }
            return nil
        }, for: user)

        let mine = routines.map { routine in
            HoldingWorkout(id: "routine:\(routine.id ?? "")", title: routine.title ?? "Routine",
                           skills: skills(of: routine, templates: templates), lastDoneAt: lastDone[key(routine.title)])
        } + others.map { session in
            let paid = switch session.content {
            case .workout(let done): skills(of: done, templates: templates)
            case .activity(let done): Skill.allCases.filter { (skillShares(of: done.evidence())[$0] ?? 0) > 0 }
            }
            return HoldingWorkout(id: session.id, title: session.title, skills: paid, lastDoneAt: session.occurredAt)
        }
        return mine.enumerated().filter { !$1.skills.isEmpty }.sorted {
            ($1.element.lastDoneAt ?? .distantPast, $0.offset) < ($0.element.lastDoneAt ?? .distantPast, $1.offset)
        }.map(\.element)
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
        let whole = shares.values.reduce(0, +)
        return whole > 0 ? shares.mapValues { $0 / whole } : [:]
    }
}
