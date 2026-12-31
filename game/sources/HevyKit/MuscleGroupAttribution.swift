import IronroadCore
import Foundation

/// Maps Hevy's twenty muscle groups onto the app's skills, and turns an
/// exercise template into the per-skill shares a set's XP is split by.
///
/// Since the owner's ruling of 12 Oct 2026 the split comes first from an
/// authored, cited per-exercise table (`exercise_attribution` and its sibling
/// tables in `game/content/ironroad-content.sqlite`, compiled into
/// `BuiltInContent.swift`). Only a template the table has no row for falls
/// back to Hevy's own muscle tags, which this type reconciles with the app's
/// skills.
public enum MuscleGroupAttribution {

    /// Tunable shares. Every constant in the XP path is a guess worth tuning,
    /// so none of them are inlined at the call site.
    public struct Constants: Sendable, Equatable {
        /// Share of a set's XP awarded to the primary muscle group's skill.
        public var primaryShare: Double
        /// Share awarded to *each* supporting muscle's skill. A bench press
        /// (one main, two supporting) therefore pays 1.0 + 0.33 + 0.33 of the
        /// set's XP in total — compounds are meant to pay more.
        public var secondaryShare: Double

        public init(primaryShare: Double = ExerciseAttributionTable.primaryShare,
                    secondaryShare: Double = ExerciseAttributionTable.secondaryShare) {
            self.primaryShare = primaryShare
            self.secondaryShare = secondaryShare
        }

        public static let `default` = Constants()
    }

    /// The skill a Hevy muscle group feeds, or nil where it feeds none.
    ///
    /// Four of Hevy's groups collapse into `back` (counted once per exercise
    /// by `attribution`). Five map to no skill at all
    /// — `abductors`, `adductors`, `neck`, `full_body` and `other` — and score
    /// nothing rather than being folded somewhere on a hunch.
    ///
    /// `cardio` is deliberately unmapped too: endurance and conditioning are
    /// fed from HealthKit heart rate on-device, never from Hevy, so a
    /// cardio-tagged lift must not quietly create lifting-sourced cardio XP.
    public static func skill(for group: HevyMuscleGroup) -> Skill? {
        switch group {
        case .chest: .chest
        case .shoulders: .shoulders
        case .biceps: .biceps
        case .triceps: .triceps
        case .forearms: .forearms
        case .quadriceps: .quads
        case .hamstrings: .hamstrings
        case .glutes: .glutes
        case .calves: .calves
        case .abdominals: .core

        // Four Hevy groups, one skill.
        case .lats, .upperBack, .traps, .lowerBack: .back

        // No skill. Scored as nothing, and surfaced via `unmapped` so the
        // decision can be revisited on evidence rather than guesswork.
        case .abductors, .adductors, .neck, .fullBody, .other: nil

        // HealthKit's territory, never Hevy's.
        case .cardio: nil

        // Anything Hevy adds after this was written.
        case .unknown: nil
        }
    }

    /// A skill and its share of a set's XP.
    public struct Share: Sendable, Equatable {
        public let skill: Skill
        public let share: Double

        public init(skill: Skill, share: Double) {
            self.skill = skill
            self.share = share
        }
    }

    /// The result of attributing one exercise template, including what could
    /// not be attributed. The unmapped list is not a warning to be swallowed —
    /// it is how you find out that a mapping decision was wrong.
    public struct Attribution: Sendable, Equatable {
        public let shares: [Share]
        public let unmapped: [HevyMuscleGroup]

        public var isEmpty: Bool { shares.isEmpty }

        public init(shares: [Share], unmapped: [HevyMuscleGroup]) {
            self.shares = shares
            self.unmapped = unmapped
        }
    }

    /// Split an exercise template into per-skill shares.
    ///
    /// The authored table wins: main muscles earn `primaryShare`, supporting
    /// ones `secondaryShare`, and a template with a row but no skills scores
    /// nothing (stretches, warm-ups) with nothing reported unmapped.
    ///
    /// With no row, Hevy's tags decide. Hevy folds lats, upper back, traps and
    /// lower back into the one `back` skill, so each skill is counted once, at
    /// the larger of its candidate shares; summing would pay Back up to four
    /// shares for a row that only tags different parts of the same muscle.
    ///
    /// An unmapped primary does not void the whole exercise: its mapped
    /// secondaries still score. Discarding real work because Hevy tagged the
    /// primary `full_body` would lose training history, and XP is append-only.
    ///
    /// Order is stable and follows `Skill.allCases`, so output is deterministic
    /// and diffable.
    public static func attribution(
        for template: HevyExerciseTemplate,
        constants: Constants = .default,
        table: ExerciseAttributionTable = .builtIn
    ) -> Attribution {
        if let id = template.id, let roles = table.roles(for: id) {
            let shares = Skill.allCases.compactMap { skill in
                roles[skill].map { Share(skill: skill, share: $0 == .main ? constants.primaryShare : constants.secondaryShare) }
            }
            return Attribution(shares: shares, unmapped: [])
        }

        var best: [Skill: Double] = [:]
        var unmapped: [HevyMuscleGroup] = []

        if let primary = template.primaryMuscleGroup {
            if let skill = skill(for: primary) {
                best[skill] = max(best[skill] ?? 0, constants.primaryShare)
            } else {
                unmapped.append(primary)
            }
        }

        for secondary in template.secondaryMuscleGroups ?? [] {
            if let skill = skill(for: secondary) {
                best[skill] = max(best[skill] ?? 0, constants.secondaryShare)
            } else {
                unmapped.append(secondary)
            }
        }

        let shares = Skill.allCases
            .compactMap { skill in
                best[skill].map { Share(skill: skill, share: $0) }
            }

        return Attribution(shares: shares, unmapped: unmapped)
    }
}
