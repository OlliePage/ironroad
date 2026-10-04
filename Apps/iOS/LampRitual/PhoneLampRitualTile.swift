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

struct PhoneLampRitualTile: View {
    let option: LampSpendPresentation.SkillOption
    let bar: LampRitualBar
    let isSelected: Bool
    let isDimmed: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 4) {
                Text(option.skill.displayName).font(IronroadStyle.gameFont(size: 15)).lineLimit(1).minimumScaleFactor(0.7)
                HStack {
                    SkillIcon(skill: option.skill).frame(width: 30, height: 30)
                    Spacer(minLength: 2)
                    Text(option.level.map(String.init) ?? "–").font(IronroadStyle.gameFont(size: 22))
                        .foregroundStyle(IronroadStyle.figure)
                }
                PhoneLampRitualBarView(bar: bar)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(RoundedRectangle(cornerRadius: 8).fill(LinearGradient(
                colors: [Color(red: 0.16, green: 0.14, blue: 0.09), IronroadStyle.phoneBevelDark],
                startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? IronroadStyle.figure : IronroadStyle.phoneBronze,
                                                              lineWidth: isSelected ? 2 : 1))
            .overlay(alignment: .top) {
                if bar.crossesLevel {
                    Text(LampRitualCopy.levelUpBadge).font(IronroadStyle.gameFont(size: 11))
                        .padding(.horizontal, 5).background(IronroadStyle.figure, in: RoundedRectangle(cornerRadius: 3))
                        .foregroundStyle(IronroadStyle.background).offset(y: -7)
                }
            }
            .opacity(isDimmed ? 0.4 : (option.isAvailable ? 1 : 0.5))
        }
        .buttonStyle(.plain)
        .disabled(!option.isAvailable)
        .accessibilityLabel("\(option.skill.displayName), level \(option.level.map(String.init) ?? "unknown")")
        .accessibilityValue(option.preview.map { LampRitualCopy.gain($0.xp) + ($0.levelAfter > $0.levelBefore ? ", reaches level \($0.levelAfter)" : "") } ?? option.detail)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("phone.lamp.ritual.skill.\(option.skill.rawValue)")
    }
}
