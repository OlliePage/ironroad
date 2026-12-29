import Foundation

/// The one way XP is written for a player: whole numbers, thousands grouped.
/// Every app screen goes through this so the same XP can never read two ways.
public enum XPFormat {
    // A fixed locale keeps "16,435" the same on every device and in tests; the
    // game copy is UK English throughout.
    private static let style = IntegerFormatStyle<Int>.number
        .grouping(.automatic)
        .locale(Locale(identifier: "en_GB"))

    /// Rounds half to even. Negative input is written as its magnitude; where
    /// the sign matters, use `signed`.
    public static func whole(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        let rounded = abs(value).rounded(.toNearestOrEven)
        guard rounded < Double(Int.max) else { return "—" }
        return whole(Int(rounded))
    }

    public static func whole(_ value: Int) -> String {
        value.magnitude > UInt(Int.max) ? "—" : abs(value).formatted(style)
    }

    /// A change in XP: "+1,234", "−16" or "0". The sign comes from the rounded
    /// figure, so a skill that faded by a fraction of an XP never reads "−0".
    public static func signed(_ value: Double) -> String {
        let rounded = value.rounded(.toNearestOrEven)
        let figure = whole(rounded)
        guard rounded != 0, figure != "—" else { return figure }
        return (rounded > 0 ? "+" : "−") + figure
    }
}

/// Whole counts a player reads beside XP (Hitpoints, Power level, Energy,
/// Kinetics), grouped the same way so "2,547" never reads as "2547" on one
/// screen and "2,547" on the next.
public enum CountFormat {
    public static func whole(_ value: Int) -> String { XPFormat.whole(value) }
    public static func whole(_ value: Int64) -> String {
        value > Int64(Int.max) || value < -Int64(Int.max) ? "—" : XPFormat.whole(Int(value))
    }
}
