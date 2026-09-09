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
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("watch.outcome.skip")
                Button("Continue", action: continueAction)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(blue)
                    .background { LevelUpParchment() }
                    .accessibilityIdentifier("watch.outcome.level-up.continue")
            }
            .font(IronroadStyle.gameFont(size: 16))
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 3)
        .accessibilityIdentifier("watch.outcome.level-up.dialog")
    }

    var facts: some View {
        VStack(spacing: 4) {
            Text("Congratulations!")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(blue)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                SkillIcon(skill: gain.skill)
                    .frame(width: 28, height: 28)
                Text("\(gain.skill.displayName) level \(gain.after)")
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("\(gain.after - gain.before) \(gain.after - gain.before == 1 ? "level" : "levels") gained")
                .font(IronroadStyle.gameFont(size: 15))
                .foregroundStyle(blue)
            if pageCount > 1 {
                Text("Level-up \(pageNumber) of \(pageCount)")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(ink)
                    .accessibilityIdentifier("watch.outcome.level-up.page")
            }
            Text("Recorded \(recordedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.system(size: 9))
                .foregroundStyle(ink.opacity(0.75))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(gain.congratulations) \(gain.newLevel) Level-up \(pageNumber) of \(pageCount). Recorded \(recordedAt.formatted(date: .abbreviated, time: .shortened)).")
    }
}
