import Foundation

/// The RuneScape experience curve.
///
/// ```
/// XP(L) = floor( (1/4) × Σ[n=1..L-1] floor(n + 300 × 2^(n/7)) )
/// ```
///
/// Used verbatim. The property worth preserving is that level 92 sits at
/// almost exactly half the XP of 99 — which is what makes the late game feel
/// like an achievement rather than a formality, and, by a pleasant accident of
/// the same curve, makes 92 the coin flip for a skill pet.
///
/// Skills cap at 99. Nothing beyond that is in scope.
public enum LevelCurve {

    public static let minimumLevel = 1
    public static let maximumLevel = 99

    /// Cumulative XP required to reach each level, index 0 holding level 1.
    ///
    /// Precomputed once. The curve is called on every set, every level check
    /// and every decay evaluation, and recomputing a 99-term sum each time is
    /// wasted work for a function whose output never changes.
    private static let cumulative: [Int] = {
        var table = [Int](repeating: 0, count: maximumLevel)
        var running = 0.0

        // Level 1 costs nothing; each subsequent level adds one term.
        for level in 2...maximumLevel {
            let n = Double(level - 1)
            running += (n + 300.0 * pow(2.0, n / 7.0)).rounded(.down)
            table[level - 1] = Int((running / 4.0).rounded(.down))
        }

        return table
    }()

    /// Total XP needed to reach `level`. Level 1 is 0; 99 is 13,034,431.
    public static func xp(forLevel level: Int) -> Int {
        let clamped = min(max(level, minimumLevel), maximumLevel)
        return cumulative[clamped - 1]
    }

    /// The level a given total XP reaches. Saturates at 99 — XP beyond that
    /// still accumulates in the ledger, it just stops buying levels.
    public static func level(forXP xp: Int) -> Int {
        guard xp > 0 else { return minimumLevel }
        if xp >= cumulative[maximumLevel - 1] { return maximumLevel }

        // Binary search: the table is sorted and this runs on every ingest.
        var low = 0
        var high = maximumLevel - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if cumulative[mid] <= xp { low = mid } else { high = mid - 1 }
        }
        return low + 1
    }

    /// XP still needed to reach the next level, or nil at 99.
    public static func xpToNextLevel(fromXP totalXP: Int) -> Int? {
        let current = level(forXP: totalXP)
        guard current < maximumLevel else { return nil }
        return xp(forLevel: current + 1) - totalXP
    }

    /// Progress through the current level, 0 to 1. Returns 1 at 99.
    ///
    /// This is the skill tile's progress ring, so it must be monotonic within
    /// a level and never exceed its bounds.
    public static func progressThroughLevel(fromXP totalXP: Int) -> Double {
        let current = level(forXP: totalXP)
        guard current < maximumLevel else { return 1.0 }

        let floorXP = xp(forLevel: current)
        let ceilingXP = xp(forLevel: current + 1)
        let span = ceilingXP - floorXP
        guard span > 0 else { return 0 }

        return min(max(Double(totalXP - floorXP) / Double(span), 0), 1)
    }

    /// Levels gained by adding `amount` to `currentXP`.
    ///
    /// Returned as a range rather than a count so the level-up card can name
    /// every level crossed. A big session can cross several at low levels, and
    /// showing only the last would hide most of what happened.
    public static func levelsGained(from currentXP: Int, adding amount: Int) -> ClosedRange<Int>? {
        guard amount > 0 else { return nil }
        let before = level(forXP: currentXP)
        let after = level(forXP: currentXP + amount)
        guard after > before else { return nil }
        return (before + 1)...after
    }
}
