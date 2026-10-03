import IronroadCore
import SwiftUI

/// Stage 5, Task 3: how one activity award was worked out, and any pending
/// "Same activity?" question — embedded either on the activity's own
/// Adventure Log entry (no Hevy record) or, per owner decision 6, directly
/// under the Hevy exercise that recorded it. Every string and figure on this
/// view comes straight from the server's `ActivityReceiptPayload`; nothing
/// here is recomputed on-device.
struct PhoneActivityReceiptView: View {
    let receipt: ActivityReceiptPayload
    let answer: (ActivityAnswer) async -> Void
    @State private var isAnswering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(receipt.title.uppercased())
                .font(IronroadStyle.gameFont(size: 17))
                .lineLimit(2)
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)

            Text(receipt.explanation)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("activity-receipt-explanation")

            Text(receipt.evidenceLabel.uppercased())
                .font(.system(size: 9, weight: .heavy))
                .tracking(0.5)
                .foregroundStyle(IronroadStyle.header)

            creditedSection

            Text(receipt.sourcesLine)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IronroadStyle.muted)
                .accessibilityIdentifier("activity-receipt-sources")

            if receipt.revisions.contains(where: { $0.reason != nil }) {
                revisionsSection
            }

            findsSection

            if let question = receipt.question {
                questionCard(question)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            IronroadStyle.well,
            border: IronroadStyle.phoneBronze.opacity(0.68),
            cornerRadius: 4,
            seed: PhoneActivityReceiptSeed.value(for: receipt.activityID)
        )
        .accessibilityElement(children: .contain)
    }

    private var creditedSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(receipt.credited) { attribution in
                HStack(spacing: 8) {
                    if let skill = Skill(rawValue: attribution.skill) {
                        SkillIcon(skill: skill)
                            .frame(width: 24, height: 24)
                    }
                    Text(attribution.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 6)
                    Text("+\(XPFormat.whole(attribution.xp)) XP")
                        .font(IronroadStyle.gameFont(size: 14))
                        .foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("activity-receipt-credited-\(attribution.skill)")
                }
            }
        }
    }

    private var revisionsSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(receipt.revisions.filter { $0.reason != nil }, id: \.revision) { revision in
                if let reason = revision.reason {
                    Text("\(reason) — \(PhoneActivityReceiptFormat.date(revision.recordedAt))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(IronroadStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var findsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !receipt.settled {
                Text(ActivityReceiptCopy.findsPending.message)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(IronroadStyle.muted)
            } else if receipt.finds.isEmpty {
                Text(ActivityReceiptCopy.noFinds.message)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(IronroadStyle.muted)
            } else {
                ForEach(receipt.finds, id: \.itemID) { find in
                    Text("\(ItemCatalog.item(ItemID(rawValue: find.itemID))?.name ?? find.itemID) × \(find.quantity)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(IronroadStyle.levelUp)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("activity-receipt-finds")
    }

    private func questionCard(_ question: ActivityQuestionPayload) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question.prompt)
                .font(IronroadStyle.gameFont(size: 15))
                .foregroundStyle(IronroadStyle.figure)
            Text(question.detail)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    respond(.same)
                } label: {
                    Text(question.sameLabel)
                        .font(IronroadStyle.gameFont(size: 14))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .stoneSurface(
                            IronroadStyle.phoneSelectedTile,
                            border: IronroadStyle.phoneBronze,
                            cornerRadius: 3,
                            seed: PhoneActivityReceiptSeed.value(for: receipt.activityID) &+ 1
                        )
                }
                .buttonStyle(.plain)
                .disabled(isAnswering)
                .accessibilityIdentifier("activity-question-same")

                Button {
                    respond(.separate)
                } label: {
                    Text(question.separateLabel)
                        .font(IronroadStyle.gameFont(size: 14))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .stoneSurface(
                            IronroadStyle.phoneSelectedTile,
                            border: IronroadStyle.phoneBronze,
                            cornerRadius: 3,
                            seed: PhoneActivityReceiptSeed.value(for: receipt.activityID) &+ 2
                        )
                }
                .buttonStyle(.plain)
                .disabled(isAnswering)
                .accessibilityIdentifier("activity-question-separate")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.progress.opacity(0.7),
            cornerRadius: 4,
            seed: PhoneActivityReceiptSeed.value(for: receipt.activityID) &+ 3
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("activity-question-card")
    }

    private func respond(_ value: ActivityAnswer) {
        guard !isAnswering else { return }
        isAnswering = true
        Task {
            await answer(value)
            isAnswering = false
        }
    }
}

private enum PhoneActivityReceiptFormat {
    static func date(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year())
    }
}

private enum PhoneActivityReceiptSeed {
    static func value(for string: String) -> UInt64 {
        string.utf8.reduce(4_700) { value, byte in
            (value ^ UInt64(byte)) &* 1_099_511_628_211
        }
    }
}
