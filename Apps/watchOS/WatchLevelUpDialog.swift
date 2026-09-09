import IronroadCore
import SwiftUI

/// A Watch layout of the same paper and skill art as the phone. The facts can
/// scroll at small sizes while Continue and Skip remain independently reachable.
struct WatchLevelUpDialog: View {
    let gain: WatchLevelUpGain
    let pageNumber: Int
    let pageCount: Int
    let recordedAt: Date
    let continueAction: () -> Void
    let skipAction: () -> Void

    private let blue = Color(red: 0.08, green: 0.08, blue: 0.62)
    private let ink = Color(red: 0.12, green: 0.10, blue: 0.08)

    var body: some View {
        VStack(spacing: 4) {
            if pageCount > 1 {
                Text("Level-up \(pageNumber) of \(pageCount)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("watch.outcome.level-up.page")
            }
            ScrollView {
                facts
                    .padding(.horizontal, 13)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background { LevelUpParchment() }
            }
            .scrollIndicators(.hidden)

            HStack(spacing: 6) {
                Button("Skip", action: skipAction)
                    .accessibilityIdentifier("watch.outcome.skip")
                Button("Continue", action: continueAction)
                    .accessibilityIdentifier("watch.outcome.level-up.continue")
            }
            .font(IronroadStyle.gameFont(size: 16))
            .buttonStyle(.bordered)
            .tint(IronroadStyle.phoneBronze)
        }
        .padding(.horizontal, 3)
        .accessibilityIdentifier("watch.outcome.level-up.dialog")
    }

    var facts: some View {
        VStack(spacing: 6) {
            SkillIcon(skill: gain.skill)
                .frame(width: 32, height: 32)
            Text(gain.congratulations)
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(blue)
                .accessibilityAddTraits(.isHeader)
            Text(gain.newLevel)
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(ink)
            Text("Recorded \(recordedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.system(size: 9))
                .foregroundStyle(ink.opacity(0.75))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
