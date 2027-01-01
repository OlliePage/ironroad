import IronroadCore
import SwiftUI

/// The strip across the foot of a tile that names the day its level drops.
struct FadingDayStrip: View {
    let day: Date
    let size: CGFloat
    var arrow: CGFloat = 10

    var body: some View {
        HStack(spacing: arrow * 0.6) {
            FadingArrow(size: arrow)
            Text(Calendar.current.isDateInToday(day) ? "TODAY" : day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(IronroadStyle.gameFont(size: size))
                .foregroundStyle(IronroadStyle.rustDay)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: size + 3)
        .background(IronroadStyle.rustTrack)
    }
}

extension SkillSnapshot {
    /// Pale red while the skill is fading below its best.
    var fadedLevelColour: Color? { fading != nil && levelsLost > 0 && currentLevel == nil ? IronroadStyle.fadedLevel : nil }
}

extension View {
    /// A skill tile's ground: rust while it fades, and `resting` otherwise.
    @ViewBuilder
    func skillGround<Resting: ViewModifier>(_ snapshot: SkillSnapshot, cornerRadius: CGFloat = 3,
                                             showsDeadline: Bool = false, resting: Resting) -> some View {
        if let fading = snapshot.fading {
            let stone = FadingStone(skill: snapshot.skill, wear: fading.wear)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            if showsDeadline, let drop = fading.dropsAt {
                background {
                    TimelineView(.explicit([Date(), Calendar.current.startOfDay(for: drop), drop].sorted())) { _ in
                        if fading.isDueToday(at: Date()) {
                            Image("CrumblingStone").resizable()
                        } else {
                            stone
                        }
                    }
                }
            } else {
                background { stone }
            }
        } else {
            modifier(resting)
        }
    }
}
