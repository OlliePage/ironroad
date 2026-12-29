import Foundation

/// Where a skill's XP came from. Earned and granted remain separate because
/// later mechanics read earned XP, while level calculation uses their sum.
///
/// Lives in `IronroadCore`, not `IronroadServer`, because `Projection.replay`
/// (`Projection.swift`) emits `kind` on every `ProjectedXPEvent` and Core has
/// no dependency on Server to borrow the type from there — this is the same
/// struct `/skills` has always used, moved down rather than duplicated, so
/// the projection and the read path can never drift onto two different
/// shapes of "where XP came from".
public enum XPKind: String, Sendable, Codable, CaseIterable, Hashable {
    case earned
    case granted
}

/// A skill's XP, broken down by source, with `total`, `level` and
/// `peakLevel` derived from it. The same struct `/skills` reads for the live
/// totals and `Projection.replay` emits for a replayed stream — moved to
/// `IronroadCore` (from `IronroadServer.Stores`) so both can share it without
/// Core taking a dependency on Server.
public struct SkillTotals: Sendable, Equatable {
    public let skill: Skill
    public let earned: Double
    public let granted: Double
    /// Cumulative XP Atrophy has removed, summed from the append-only
    /// `skill_decay_event` log. Zero for a skill decay has never evaluated.
    /// Decay never edits `earned` or `granted`, so deleting every decay row
    /// restores `total` (and `level`) to exactly what they were before —
    /// the projection discipline the map and Energy already follow.
    public let decayed: Double
    /// Cumulative XP muscle memory has paid over sessions' base XP while the
    /// skill climbed back towards `peakLevel`, summed from the append-only
    /// `muscle_memory_event` log (`MuscleMemory` in IronroadCore holds the
    /// rule). Kept out of `earned` so the neglect bonus and the pet curve,
    /// which read earned XP only, stay honest; kept out of `peakLevel` so the
    /// bonus can never raise the target it pays towards.
    public let muscleMemory: Double

    /// `earned + granted + muscleMemory - decayed`, floored at zero.
    public var total: Double {
        let raw = earned + granted + muscleMemory - decayed
        guard !raw.isNaN else { return 0 }
        return max(0, raw)
    }

    public var level: Int { Self.level(forTotal: total) }

    /// The level `earned + granted` alone reaches, as if nothing had ever
    /// faded. The number the rules use: which gear may be worn, and how far
    /// muscle memory pays double. It is not the best level the skill has
    /// stood at, which can be lower (fade from 49, then earn enough to have
    /// reached 50) or higher (the double XP is outside it, and a weekend, a
    /// comeback, a drink and Energy all multiply that too). Words name that
    /// one, `HeadlineNumbers.BestsHeld`.
    public var peakLevel: Int { Self.level(forTotal: earned + granted) }

    /// Whether it has ever lost XP. One that has not only ever rose, so it
    /// stands at its best and its records need no reading to say so. That holds
    /// whatever XP is multiplied by; `level < peakLevel` does not.
    public var hasFaded: Bool { decayed > 0 }

    /// The level `earned` alone reaches: no lamps, no decay, no muscle-memory
    /// bonus. What the neglect bonus compares.
    public var earnedLevel: Int { Self.level(forTotal: earned) }

    public init(
        skill: Skill,
        earned: Double,
        granted: Double,
        decayed: Double = 0,
        muscleMemory: Double = 0
    ) {
        self.skill = skill
        self.earned = earned
        self.granted = granted
        self.decayed = decayed
        self.muscleMemory = muscleMemory
    }

    static func level(forTotal total: Double) -> Int {
        // Avoid converting an arbitrarily large Double to Int. Levels cap at
        // 99, so values beyond that threshold need no exact conversion.
        let maximumXP = Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel))
        guard total < maximumXP else { return LevelCurve.maximumLevel }
        guard total.isFinite, total > 0 else { return LevelCurve.minimumLevel }
        return LevelCurve.level(forXP: Int(total.rounded(.down)))
    }
}
