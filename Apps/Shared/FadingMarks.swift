import IronroadCore
import SwiftUI

/// The pixel arrow that means a level is about to go.
struct FadingArrow: View {
    let size: CGFloat

    var body: some View {
        Canvas { context, _ in
            let pixel = size / 6
            for (x, y, width) in [(2, 0, 2), (2, 1, 2), (2, 2, 2), (0, 3, 6), (1, 4, 4), (2, 5, 2)] {
                context.fill(Path(CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: CGFloat(width) * pixel, height: pixel)),
                             with: .color(IronroadStyle.rustBar))
            }
        }
        .frame(width: size, height: size)
    }
}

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
    func skillGround<Resting: ViewModifier>(_ snapshot: SkillSnapshot, cornerRadius: CGFloat = 3, resting: Resting) -> some View {
        if let fading = snapshot.fading {
            background { FadingStone(skill: snapshot.skill, wear: fading.wear).clipShape(RoundedRectangle(cornerRadius: cornerRadius)) }
        } else {
            modifier(resting)
        }
    }
}
