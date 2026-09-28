import Foundation

/// The shared "reward light" reveal (nt-diary-celebration, owner request
/// 28 Sep 2026): every reward container — the Roadwarden casket, the
/// workout's sealed casket, and the diary tier Claim moment — reads as full
/// of light the instant it opens, never empty. Pure timing/state only; the
/// view layer (`RewardLightView`) reads this to decide what to draw.
public enum RewardLightStage: Sendable, Equatable {
    /// Not open yet: no light at all.
    case sealed
    /// The lid is opening: the gold glow floods the interior and the light
    /// column rises, but the contents have not risen out of it yet.
    case opening
    /// Fully open: glow, column and motes all showing, contents visible.
    case lit
    /// Settled: the column and motes have faded, contents remain.
    case settled
}

public enum RewardLightTiming {
    /// The interior glow and rising column both start the instant the lid
    /// begins opening.
    public static let glowStartMS = 0
    /// Contents begin rising out of the light.
    public static let contentsRiseStartMS = 220
    /// The column and motes have fully faded; the glow settles to a quiet
    /// ambient level around the contents.
    public static let settledAtMS = 900
}

public enum RewardLightState {
    /// `elapsedMS` is time since the container started opening (`isOpen`
    /// became true), never since the celebration or screen began.
    public static func stage(isOpen: Bool, elapsedMS: Int, reduceMotion: Bool) -> RewardLightStage {
        guard isOpen else { return .sealed }
        guard !reduceMotion else { return .settled } // a static gold glow, no rise or motes
        if elapsedMS < RewardLightTiming.settledAtMS { return .lit }
        return .settled
    }

    public static func contentsHaveRisen(elapsedMS: Int, reduceMotion: Bool) -> Bool {
        reduceMotion || elapsedMS >= RewardLightTiming.contentsRiseStartMS
    }
}
