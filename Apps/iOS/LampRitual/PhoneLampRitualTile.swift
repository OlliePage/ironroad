import IronroadCore
import SwiftUI

/// Green progress, then the lamp's gold contribution ending in a glowing
/// marker, drawn in the approved render's bar style.
struct PhoneLampRitualBarView: View {
    let bar: LampRitualBar
    var height: CGFloat = 6

    var body: some View {
        PhoneLampRitualBarStyle(current: bar.current, gain: bar.gain, height: height)
    }
}

/// A skill tile laid out as the render's `tile`: name centred at the top, the
/// pixel icon on the left, the level in gold on the right and the bar along
/// the bottom, on the framed panel. Tiles not chosen fade to 34% while one is.
struct PhoneLampRitualTile: View {
    static let height: CGFloat = 104

    let option: LampSpendPresentation.SkillOption
    let bar: LampRitualBar
    let isSelected: Bool
    let isDimmed: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 0) {
                Text(option.skill.displayName).font(IronroadStyle.gameFont(size: 16)).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(IronroadStyle.cream)
                    .frame(height: 18).padding(.top, 8).padding(.horizontal, 6)
                HStack(spacing: 2) {
                    SkillIcon(skill: option.skill).frame(width: 50, height: 43)
                    Spacer(minLength: 0)
                    Text(option.level.map(String.init) ?? "–").font(IronroadStyle.gameFont(size: 24))
                        .foregroundStyle(IronroadStyle.figure)
                }
                .padding(.horizontal, 12).padding(.top, 5)
                Spacer(minLength: 0)
                PhoneLampRitualBarView(bar: bar, height: 5).padding(.horizontal, 10).padding(.bottom, 10)
            }
            .frame(maxWidth: .infinity).frame(height: Self.height)
            .contentShape(Rectangle())
            .lampRitualPanel(selected: isSelected)
            .overlay(alignment: .topTrailing) {
                if bar.crossesLevel { PhoneLampRitualLevelUpPlate(regained: bar.regained).offset(x: -4, y: -6) }
            }
            .opacity(isDimmed ? 0.34 : (option.isAvailable ? 1 : 0.5))
        }
        .buttonStyle(.plain)
        .disabled(!option.takesSome)
        .accessibilityIdentifier("phone.lamp.ritual.skill.\(option.skill.rawValue)")
    }
}
