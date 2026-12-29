import IronroadCore

/// What a skill tile's bar shows: progress through the current level in
/// green, then the lamp's contribution in gold, clipped at the bar's end. A
/// crossing fills the bar; the result card shows the new level's progress
/// from a fresh read rather than from this preview.
public struct LampRitualBar: Equatable, Sendable {
    public let current: Double
    public let gain: Double
    public let crossesLevel: Bool
    /// The lost level the lamp would win back, where it reaches no new one.
    public let regained: Int?

    public init(current: Double, gain: Double, crossesLevel: Bool, regained: Int? = nil) {
        self.regained = regained
        self.current = current
        self.gain = gain
        self.crossesLevel = crossesLevel
    }

    public static func preview(totalXP: Double, outcome: LampSpend.Outcome?, best: Int? = nil) -> LampRitualBar {
        let current = LevelCurve.progressThroughLevel(fromXP: Int(totalXP.rounded(.down)))
        guard let outcome else { return .init(current: current, gain: 0, crossesLevel: false) }
        if outcome.levelAfter > outcome.levelBefore {
            return .init(current: current, gain: 1 - current, crossesLevel: true,
                         regained: outcome.levelAfter <= (best ?? outcome.levelBefore) ? outcome.levelAfter : nil)
        }
        let after = LevelCurve.progressThroughLevel(fromXP: Int(outcome.totalXPAfter.rounded(.down)))
        return .init(current: current, gain: max(0, after - current), crossesLevel: false)
    }
}
