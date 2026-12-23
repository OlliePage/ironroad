import IronroadCore

/// The skill page's "Next to wear" row: the gear the skill's next requirement
/// opens, or a plain line when there is none.
///
/// Gear still has to be found, so the words say when a piece can be worn and
/// never that it is on its way.
public struct NextWearablePresentation: Sendable, Equatable {
    public static let title = "Next to wear"

    /// Every piece at the next level, in catalogue order; empty when nothing
    /// is left.
    public let items: [ItemDefinition]
    public let text: String

    /// Nil when the best-ever level is unknown (an older server, or a read
    /// saved before it was sent), so the page leaves the row out. Today's
    /// level is no stand-in: after decay it would put gear the player has
    /// already earned back ahead of them.
    public init?(skill: Skill, peakLevel: Int?, bestLiftingLevel: Int? = nil) {
        guard let peakLevel else { return nil }
        self.init(NextWearable.lookup(skill: skill, peakLevel: peakLevel, bestLiftingLevel: bestLiftingLevel), skill: skill)
    }

    init(_ next: NextWearable?, skill: Skill) {
        items = next?.items ?? []
        text = next.map { Self.canWear(atLevel: $0.level) } ?? Self.nothingLeft(skill)
    }

    private static func canWear(atLevel level: Int) -> String { "Can wear at level \(level)." }

    /// Names the skill: gear for other skills may still be ahead.
    static func nothingLeft(_ skill: Skill) -> String {
        "No gear you can find needs a higher \(skill.displayName) level."
    }

    /// Registers the row's words under `nextWearable`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines. Item
    /// names are already registered by Core.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "nextWearable") {
            [title, canWear(atLevel: LevelCurve.maximumLevel)] + Skill.allCases.map(nothingLeft)
        }
    }
}
