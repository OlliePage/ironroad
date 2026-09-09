import IronroadCore
import SwiftUI

/// One static final-level message. The containing screen owns normal scrolling
/// and native dismissal; the paper has no action or pagination chrome.
struct WatchLevelUpDialog: View {
    let gain: WatchLevelUpGain

    private let blue = Color(red: 0.08, green: 0.08, blue: 0.62)
    private let ink = Color(red: 0.12, green: 0.10, blue: 0.08)

    var body: some View {
        facts
            .padding(.horizontal, 13)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity)
            .background { LevelUpParchment() }
            .accessibilityIdentifier("watch.outcome.level-up.\(gain.skill.rawValue)")
    }

    var facts: some View {
        VStack(spacing: 4) {
            Text(gain.congratulations)
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(blue)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                SkillIcon(skill: gain.skill)
                    .frame(width: 28, height: 28)
                Text(gain.newLevel)
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(gain.congratulations) \(gain.newLevel)")
    }
}
