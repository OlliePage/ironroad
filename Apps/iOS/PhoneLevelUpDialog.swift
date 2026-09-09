import IronroadCore
import SwiftUI

/// A native, compact parchment dialog. Existing pixel skill art and the bundled
/// typeface carry the game identity; the border and paper are drawn at runtime.
struct PhoneLevelUpDialog: View {
    let page: PhoneLevelUpSequence.Page
    let recordedAt: Date
    let continueAction: () -> Void

    private let ink = Color(red: 0.12, green: 0.10, blue: 0.08)
    private let blue = Color(red: 0.08, green: 0.08, blue: 0.62)

    var body: some View {
        VStack(spacing: 14) {
            if page.count > 1 {
                Text("Level-up \(page.number) of \(page.count)")
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("phone.outcome.level-up.page")
            }

            HStack(spacing: 12) {
                SkillIcon(skill: page.gain.skill)
                    .frame(width: 58, height: 68)

                VStack(spacing: 14) {
                    VStack(spacing: 14) {
                        Text(page.gain.congratulations)
                            .foregroundStyle(blue)
                        Text(page.gain.newLevel)
                            .foregroundStyle(ink)
                    }
                    .font(IronroadStyle.gameFont(size: 22))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)

                    Button(action: continueAction) {
                        Text("Tap here to continue")
                            .font(IronroadStyle.gameFont(size: 22))
                            .foregroundStyle(blue)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Continue")
                    .accessibilityIdentifier("phone.outcome.level-up.continue")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 24)
            .background { LevelUpParchment() }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("phone.outcome.level-up.dialog")

            VStack(spacing: 3) {
                Text("Stats at recorded update")
                Text(recordedAt, format: .dateTime.day().month(.abbreviated).year().hour().minute())
            }
            .font(.system(size: 12))
            .foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: 620)
        .padding(.horizontal, 14)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
    }
}
