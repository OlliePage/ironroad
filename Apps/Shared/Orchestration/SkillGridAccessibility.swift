import Foundation
import IronroadCore

/// What a skill tile shows and says, on the iPhone grid and the Watch grid
/// alike (rules S and C, docs/superpowers/specs/2026-09-23-accessibility-design.md).
public struct SkillTileAccessibility: Sendable, Equatable {
    public let skill: Skill
    /// The earned level, which only training moves.
    public let level: Int
    /// The level a fight has lowered or raised it to; equal to `level` elsewhere.
    public let currentLevel: Int
    public let progress: Double
    public let decayDaysRemaining: Int?
    public let hasPet: Bool
    public let hasDecayWarning: Bool

    public init(
        skill: Skill, level: Int, currentLevel: Int, progress: Double,
        decayDaysRemaining: Int?, hasPet: Bool, hasDecayWarning: Bool
    ) {
        self.skill = skill
        self.level = level
        self.currentLevel = currentLevel
        self.progress = progress
        self.decayDaysRemaining = decayDaysRemaining
        self.hasPet = hasPet
        self.hasDecayWarning = hasDecayWarning
    }

    /// A forecast that the level may fall.
    public static let decayWarningGlyph = "arrow.down"
    /// The level is decaying now. [ASSUMPTION] A1: until decay-warning-ux
    /// designs decay on the grid.
    public static let decayingGlyph = "hourglass"

    public var isDecaying: Bool { decayDaysRemaining != nil }

    public var label: String {
        let name = skill.displayName
        if currentLevel < level { return "\(name), level \(currentLevel), lowered from \(level)" }
        if currentLevel > level { return "\(name), level \(currentLevel), raised from \(level)" }
        return "\(name), level \(level)"
    }

    public var value: String {
        var parts = [level >= LevelCurve.maximumLevel
            ? "maximum level"
            : "\(percentToNextLevel) per cent to next level"]
        if let days = decayDaysRemaining { parts.append("decaying in \(days) \(days == 1 ? "day" : "days")") }
        if hasPet { parts.append("pet obtained") }
        if hasDecayWarning { parts.append(SkillDecayForecastContent.warning) }
        return parts.joined(separator: ", ")
    }

    /// Rounded, because 0.58 × 100 is 57.99… in binary and truncating it said
    /// 57; capped below 100, because a skill at 100 per cent has levelled.
    public var percentToNextLevel: Int {
        min(99, max(0, Int((progress * 100).rounded())))
    }

    /// The glyph in the tile's corner: decay now outranks a forecast of it.
    public var cornerGlyph: String? {
        if isDecaying { return Self.decayingGlyph }
        if hasDecayWarning { return Self.decayWarningGlyph }
        return nil
    }

    /// The thin progress bar, red while decaying. The corner glyph is drawn on
    /// the same tile, so it is what separates the two without colour.
    public var progressBar: StateCue {
        StateCue(tone: isDecaying ? .decay : .progress, glyph: cornerGlyph)
    }
}
