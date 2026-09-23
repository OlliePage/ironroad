import SwiftUI

extension IronroadStyle {
    /// The one place a `CueTone` becomes a colour, so a view paints exactly the
    /// tone its model was checked with (rule C,
    /// docs/superpowers/specs/2026-09-23-accessibility-design.md).
    static func colour(for tone: CueTone) -> Color {
        switch tone {
        case .progress: progress
        case .levelUp: levelUp
        case .lagging: lagging
        case .decay: decay
        case .decayText: decayText
        case .cream: cream
        case .muted: muted
        case .subdued: subdued
        case .fightStamina: fightStamina
        case .fightChi: fightChi
        case .fightGuard: fightGuard
        }
    }

    /// The outline drawn for a `CuePattern` that is an outline style.
    static func outline(_ pattern: CuePattern?, lineWidth: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: lineWidth, dash: pattern == .dashedOutline ? cueDash : [])
    }

    /// Shared by the map's nodes ahead and the fight's unlit seals: one
    /// convention for "not yet".
    static let cueDash: [CGFloat] = [3, 3]
}
