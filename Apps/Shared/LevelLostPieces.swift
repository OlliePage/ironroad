import IronroadCore
import SwiftUI

/// The skill's picture on its rusted stone, which cracks as the level goes.
struct LevelLostStone: View {
    let row: LevelsLost.Row
    let hasFallen: Bool
    let height: CGFloat

    var body: some View {
        // The stones are drawn 57 by 44.
        FadingStone(skill: row.skill, wear: .init(levelsLost: row.best - (hasFallen ? row.to : row.from)))
            .frame(width: height * 57 / 44, height: height)
            .overlay { SkillIcon(skill: row.skill).frame(width: height * 0.8, height: height * 0.8) }
            .clipShape(RoundedRectangle(cornerRadius: height * 0.04))
            .overlay { RoundedRectangle(cornerRadius: height * 0.04).strokeBorder(IronroadStyle.rustEdge, lineWidth: max(1, height / 88)) }
    }
}

/// "69 → 68": the old number moves over as the new one drops in beside it.
struct LevelLostFigures: View {
    let row: LevelsLost.Row
    let hasFallen: Bool
    let size: CGFloat

    var body: some View {
        HStack(spacing: size * 0.2) {
            Text("\(row.from)").foregroundStyle(hasFallen ? IronroadStyle.muted : IronroadStyle.figure)
            if hasFallen {
                LevelLostArrow(size: size * 0.4).transition(.opacity)
                Text("\(row.to)").foregroundStyle(IronroadStyle.fadedLevel)
                    .transition(.offset(y: size * -0.8).combined(with: .opacity))
            }
        }
        .font(IronroadStyle.gameFont(size: size)).monospacedDigit()
        .fixedSize()
    }
}

/// "812 → 809" beside its name.
struct LevelLostTotal: View {
    let lost: LevelsLost
    let size: CGFloat

    var body: some View {
        // Won back already, the total has nothing missing.
        if lost.totalLevelBefore > lost.totalLevel {
            HStack(spacing: size * 0.4) {
                Text(LevelsLostCopy.totalLevel).font(IronroadStyle.gameFont(size: size * 0.72)).foregroundStyle(IronroadStyle.muted)
                Spacer(minLength: 0)
                Text("\(lost.totalLevelBefore)").foregroundStyle(IronroadStyle.muted)
                LevelLostArrow(size: size * 0.4)
                Text("\(lost.totalLevel)").foregroundStyle(IronroadStyle.fadedLevel)
            }
            .font(IronroadStyle.gameFont(size: size)).monospacedDigit()
            .lineLimit(1)
        }
    }
}

/// The falling arrow of a skill's tile, laid on its side: the house face has none.
private struct LevelLostArrow: View {
    let size: CGFloat
    var body: some View { FadingArrow(size: size).rotationEffect(.degrees(-90)) }
}

/// The blow, felt sideways.
struct LevelLostJolt: GeometryEffect {
    var animatableData: CGFloat
    let reach: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: sin(animatableData * .pi * 5) * reach * (1 - animatableData), y: 0))
    }
}

extension IronroadStyle {
    static let rustEdge = Color(hex: 0xA4553F)
    static let rustPanel = Color(hex: 0x251410)
}

#if DEBUG
extension LevelsLost {
    /// `one` skill, or `many` after weeks away, for a photograph.
    static func review(_ name: String) -> LevelsLost {
        func row(_ skill: Skill, _ from: Int, _ to: Int, days: Int, sessions: Int, now: Int? = nil) -> Row {
            Row(skill: skill, from: from, to: to, now: now ?? to, best: from, daysUntrained: days, sessionsToWinBack: sessions)
        }
        if name == "one" { return LevelsLost(rows: [row(.chest, 69, 68, days: 24, sessions: 2)], fallIDs: ["one"], totalLevel: 809) }
        return LevelsLost(rows: [
            row(.endurance, 61, 55, days: 38, sessions: 19), row(.chest, 69, 65, days: 38, sessions: 14), row(.back, 71, 68, days: 36, sessions: 11),
            row(.quads, 66, 63, days: 40, sessions: 9), row(.shoulders, 62, 60, days: 38, sessions: 6), row(.flexibility, 34, 33, days: 41, sessions: 1),
        ], fallIDs: ["many"], totalLevel: 768)
    }
}
#endif
