import IronroadCore
import SwiftUI

/// Stage 5, Task 4: the Watch's own activity receipt — the same figures the
/// phone shows (`watchCreditsMatchThePhone`), read straight off the server's
/// `ActivityReceiptPayload`, nothing recomputed on device. Only the phone has
/// room for how the XP was worked out. A pending question is shown quietly
/// (`ActivityReceiptCopy.questionWaitingOnWatch`) with no answer buttons: the
/// small screen answers nothing, the phone does (Task 3's review-focus item 3).
struct WatchActivityReceiptView: View {
    let receipt: ActivityReceiptPayload
    /// The muscle memory in the figures above the receipt. Nil in a Hevy
    /// workout, where the receipt sits after the exercises.
    var bonus: [WorkoutXPAttributionPayload]? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(receipt.title.uppercased())
                .font(IronroadStyle.gameFont(size: 12))
                .fontWeight(.bold)
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(2)

            if let facts = receipt.factsLine {
                IronroadStyle.numberText(facts, size: 11)
                    .foregroundStyle(IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("watch-activity-receipt-facts")
            }

            Text(receipt.explanation)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("watch-activity-receipt-explanation")

            Text(receipt.evidenceLabel.uppercased())
                .font(.system(size: 7, weight: .heavy))
                .tracking(0.4)
                .foregroundStyle(IronroadStyle.header)

            WatchSessionBonusLines(bonuses: receipt.bonuses)
            ForEach(receipt.credits(bonus: bonus)) { credit in
                HStack(spacing: 5) {
                    if let skill = Skill(rawValue: credit.skill) {
                        SkillIcon(skill: skill)
                            .frame(width: 16, height: 16)
                    }
                    Text(credit.displayName.uppercased())
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 4)
                    IronroadStyle.numberText("+\(XPFormat.whole(credit.xp))", size: 10)
                        .foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("watch-activity-receipt-credited-\(credit.skill)")
                }
            }

            Text(receipt.sourcesLine)
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("watch-activity-receipt-sources")

            if receipt.question != nil {
                Text(ActivityReceiptCopy.questionWaitingOnWatch.message)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(IronroadStyle.header)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("watch-activity-receipt-question-waiting")
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            WatchOSRSStyle.darkWell,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 2,
            seed: WatchActivityReceiptSeed.value(for: receipt.activityID)
        )
        .containerIdentifier("watch-activity-receipt")
    }
}

/// Why a session paid more XP than its own, under the XP itself.
struct WatchSessionBonusLines: View {
    let bonuses: [SessionBonus]

    var body: some View {
        ForEach(bonuses) { bonus in
            Text("\(bonus.name.uppercased()) · \(bonus.figure)")
                .font(IronroadStyle.gameFont(size: 10))
                .lineLimit(2)
                .foregroundStyle(IronroadStyle.header)
        }
    }
}

private enum WatchActivityReceiptSeed {
    static func value(for string: String) -> UInt64 {
        string.utf8.reduce(6_100) { value, byte in
            (value ^ UInt64(byte)) &* 1_099_511_628_211
        }
    }
}
