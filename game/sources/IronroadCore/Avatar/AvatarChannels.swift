/// Skill levels to the six §2.3 appearance channels, the §9.2 display
/// quantisation, and the §2.12 aura tier. A direct port of
/// `tools/character/ironroad_character/appearance.py`'s `u`,
/// `channels_from_levels`, `display` and `aura_tier` -- read there, and
/// checked against `tests/test_appearance.py`'s own values via
/// `game/tests/Fixtures/avatar/golden-vectors.json` (exported by
/// `tools/character/scripts/export_golden_vectors.py`).
public struct AvatarChannels: Equatable, Sendable {
    /// Per-mille (0...1000), undisplayed.
    public let massUpper: Int
    public let massLower: Int
    public let lean: Int
    public let bearing: Int
    public let weathering: Int
    public let prayer: Int

    // §9.1 skill groupings, copied from appearance.py's
    // _MASS_UPPER_SKILLS / _MASS_LOWER_SKILLS / _LEAN_SKILLS / _BEARING_SKILLS.
    private static let massUpperSkills: [Skill] = [
        .chest, .back, .shoulders, .biceps, .triceps, .forearms
    ]
    private static let massLowerSkills: [Skill] = [
        .quads, .hamstrings, .glutes, .calves
    ]
    private static let leanSkills: [Skill] = [.endurance, .conditioning]
    private static let bearingSkills: [Skill] = [.core, .flexibility]

    /// `levels` must carry every one of the fifteen skills; a skill missing
    /// from the dictionary is treated as level 1 (`u(1) == 0`), matching no
    /// contract behaviour of its own -- there is no such case in play, since
    /// every caller in this codebase supplies a level for all fifteen.
    public init(levels: [Skill: Int]) {
        massUpper = Self.meanU(levels, Self.massUpperSkills)
        massLower = Self.meanU(levels, Self.massLowerSkills)
        lean = Self.meanU(levels, Self.leanSkills)
        bearing = Self.meanU(levels, Self.bearingSkills)
        weathering = Self.u(levels[.endurance] ?? 1)
        prayer = Self.u(levels[.prayer] ?? 1)
    }

    /// Direct construction from already-computed per-mille channel values
    /// (a cached appearance, or a golden-vector fixture that records
    /// channels rather than levels), bypassing `channels_from_levels`.
    public init(
        massUpper: Int,
        massLower: Int,
        lean: Int,
        bearing: Int,
        weathering: Int,
        prayer: Int
    ) {
        self.massUpper = massUpper
        self.massLower = massLower
        self.lean = lean
        self.bearing = bearing
        self.weathering = weathering
        self.prayer = prayer
    }

    /// Skill level `[1, 99]` to a per-mille channel unit (§9.1): 0 at level
    /// 1, 1000 at level 99. Swift's truncating `/` matches Python's floor
    /// `//` for the contract's `[1, 99]` domain, where `(level - 1) * 1000`
    /// is never negative; this is not checked for a `level` outside that
    /// range, where the two would disagree.
    public static func u(_ level: Int) -> Int {
        ((level - 1) * 1000) / 98
    }

    /// Channel `c` (0...1000) quantised to the display step of 25 (§9.2):
    /// 41 values, 0, 25, ..., 1000. Swift's truncating `/` matches Python's
    /// floor `//` for that non-negative domain; not checked for a negative
    /// `c`, where the two would disagree.
    public static func display(_ channel: Int) -> Int {
        (channel / 25) * 25
    }

    /// The §2.12 aura tier ordinal (0-4) whose band contains `prayerLevel`,
    /// from `contract.AURA_TIERS`: pool [1,19], rim [20,49], motes [50,79],
    /// cast [80,98], halo [99,99]. A level below 1 maps to tier 0; above 99
    /// maps to tier 4 -- unreachable for a real skill level (always
    /// [1, 99]), but matching `appearance.aura_tier`'s fallback exactly.
    public static func auraTier(prayerLevel: Int) -> Int {
        switch prayerLevel {
        case ..<1: return 0
        case 1...19: return 0
        case 20...49: return 1
        case 50...79: return 2
        case 80...98: return 3
        default: return 4
        }
    }

    /// Integer floor of the sum of `u(level)` over `skills`, divided by
    /// their count -- matching `appearance._mean_u`. Agrees with Python's
    /// floor `//` for the contract's `[1, 99]` level domain, where every
    /// `u(level)` is non-negative; not checked outside it.
    private static func meanU(_ levels: [Skill: Int], _ skills: [Skill]) -> Int {
        let sum = skills.reduce(0) { $0 + u(levels[$1] ?? 1) }
        return sum / skills.count
    }
}
