import IronroadCore
import SwiftUI

/// Stage 5, Task 3: how one activity award was worked out, and any pending
/// "Same activity?" question — embedded either on the activity's own
/// Adventure Log entry (no Hevy record) or, per owner decision 6, directly
/// under the Hevy exercise that recorded it. Every figure on this view comes
/// from the server's `ActivityReceiptPayload`: Core only words what was
/// measured and lays the sum out, and shows no sum that does not come to the
/// XP above it.
struct PhoneActivityReceiptView: View {
    let receipt: ActivityReceiptPayload
    /// The muscle memory in the tiles above the receipt. Nil under a Hevy
    /// exercise, whose tiles leave it out.
    private let bonus: [WorkoutXPAttributionPayload]?
    private let answer: (ActivityAnswer) async -> Void
    /// An answer sent from this receipt before it was laid out afresh.
    private let isAnswered: Bool
    @State private var isSending = false
    @State private var isWorkingOpen: Bool
    @Environment(\.logLook) private var look

    private var isAnswering: Bool { isSending || isAnswered }

    init(
        receipt: ActivityReceiptPayload, bonus: [WorkoutXPAttributionPayload]? = nil, workingOpen: Bool = false,
        isAnswered: Bool = false, answer: @escaping (ActivityAnswer) async -> Void
    ) {
        self.receipt = receipt
        self.bonus = bonus
        self.isAnswered = isAnswered
        self.answer = answer
        _isWorkingOpen = State(initialValue: workingOpen)
    }

    var body: some View {
        if look.isPad {
            padBody
        } else {
            VStack(alignment: .leading, spacing: 9) {
                heading
                credits
                if let working = receipt.working(bonus: bonus) { workingSection(working) }
                closing
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stoneSurface(
                IronroadStyle.well,
                border: IronroadStyle.phoneBronze.opacity(0.68),
                cornerRadius: 4,
                seed: PhoneActivityReceiptSeed.value(for: receipt.activityID)
            )
        }
    }

    /// The sum stands beside the facts where there is room for both.
    @ViewBuilder
    private var padBody: some View {
        let working = receipt.working(bonus: bonus)
        if look.width >= 540, let working {
            HStack(alignment: .top, spacing: 16) {
                padCard { credits; rule; closing }.frame(width: ((look.width - 16) * 0.45).rounded())
                workingSection(working)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            padCard {
                credits
                if let working { workingSection(working) } else { rule }
                closing
            }
        }
    }

    private func padCard(@ViewBuilder _ rest: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            heading
            rest()
        }
        .padding(look.isCompact ? 12 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 7,
                      seed: PhoneActivityReceiptSeed.value(for: receipt.activityID))
    }

    @ViewBuilder
    private var rule: some View {
        if look.isPad { Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.35)).frame(height: 1) }
    }

    @ViewBuilder
    private var heading: some View {
        Text(receipt.title.uppercased())
            .padLogFont(20)
            .font(IronroadStyle.gameFont(size: 17))
            .lineLimit(2)
            .foregroundStyle(IronroadStyle.figure)
            .shadow(color: .black, radius: 0, x: 1, y: 1)

        if !receipt.facts.isEmpty { factsSection; rule }

        Text(receipt.explanation)
            .padLogFont(17)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(IronroadStyle.cream)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("activity-receipt-explanation")

        Text(receipt.evidenceLabel.uppercased())
            .padLogFont(15)
            .font(.system(size: 9, weight: .heavy))
            .tracking(0.5)
            .foregroundStyle(IronroadStyle.header)

        ForEach(receipt.bonuses) { PhoneBonusWeekendReceiptLine(bonus: $0) }
        rule
    }

    private var credits: some View { creditedSection }

    @ViewBuilder
    private var closing: some View {
        Text(receipt.sourcesLine)
            .padLogFont(16)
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

    private var factsSection: some View {
        VStack(alignment: .leading, spacing: look.size(4, 9)) {
            ForEach(receipt.facts) { fact in
                HStack(spacing: 8) {
                    Text(fact.label)
                        .padLogFont(17)
                        .ironroadText(.body)
                        .foregroundStyle(IronroadStyle.muted)
                    Spacer(minLength: 6)
                    IronroadStyle.numberText(fact.value, size: look.size(15, 17))
                        .foregroundStyle(IronroadStyle.cream)
                        .accessibilityIdentifier("activity-receipt-fact-\(fact.kind.rawValue)")
                }
            }
        }
    }

    private var creditedSection: some View {
        VStack(alignment: .leading, spacing: look.size(5, 12)) {
            ForEach(receipt.credits(bonus: bonus)) { credit in
                HStack(spacing: 8) {
                    if let skill = Skill(rawValue: credit.skill) {
                        SkillIcon(skill: skill)
                            .frame(width: look.size(24, 32), height: look.size(24, 32))
                    }
                    VStack(alignment: .leading, spacing: look.size(1, 3)) {
                        Text(credit.displayName)
                            .padLogFont(17)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(IronroadStyle.cream)
                        if credit.muscleMemoryXP > 0 {
                            IronroadStyle.numberText(
                                ActivityReceiptCopy.includesMuscleMemory(xp: XPFormat.whole(credit.muscleMemoryXP)), size: look.size(14, 15))
                                .foregroundStyle(IronroadStyle.muted)
                        }
                    }
                    Spacer(minLength: 6)
                    IronroadStyle.numberText("+\(XPFormat.whole(credit.xp)) XP", size: look.size(14, 17))
                        .foregroundStyle(look.isPad ? IronroadStyle.progress : IronroadStyle.figure)
                        .accessibilityIdentifier("activity-receipt-credited-\(credit.skill)")
                }
            }
        }
    }

    private func workingSection(_ working: ActivityXPWorking) -> some View {
        PhoneFoldSection(
            title: ActivityReceiptCopy.workingTitle.message.uppercased(), isExpanded: $isWorkingOpen,
            seed: PhoneActivityReceiptSeed.value(for: receipt.activityID) &+ 4,
            toggleIdentifier: "activity-receipt-working"
        ) {
            VStack(alignment: .leading, spacing: look.size(8, 14)) {
                rule
                ForEach(Array((working.steps + working.credits).enumerated()), id: \.offset) { index, line in
                    if index == working.steps.count { rule }
                    workingRow(line)
                }
                Divider().overlay(IronroadStyle.phoneBronze.opacity(0.5))
                HStack(spacing: 8) {
                    Text(ActivityReceiptCopy.workingTotal.message)
                        .padLogFont(18)
                        .ironroadText(.body)
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 6)
                    IronroadStyle.numberText("\(XPFormat.whole(working.total)) XP", size: look.size(18, 20))
                        .foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("activity-receipt-working-total")
                }
                ForEach(working.notes, id: \.self) { note in
                    Text(note)
                        .ironroadText(.body, size: look.size(14, 16))
                        .foregroundStyle(IronroadStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func workingRow(_ line: ActivityXPWorking.Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            IronroadStyle.numberText(line.text, size: look.size(15, 17))
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            if let amount = line.xp {
                IronroadStyle.numberText("\(XPFormat.whole(amount)) XP", size: look.size(15, 17))
                    .foregroundStyle(IronroadStyle.figure)
            }
        }
    }

    private var revisionsSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(receipt.revisions.filter { $0.reason != nil }, id: \.revision) { revision in
                if let reason = revision.reason, look.isPad {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(reason).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 6)
                        Text(PhoneActivityReceiptFormat.date(revision.recordedAt))
                    }
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(IronroadStyle.muted)
                } else if let reason = revision.reason {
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
            if let words = findsWords {
                Text(words.message)
                    .padLogFont(17)
                    .ironroadText(.body)
                    .foregroundStyle(IronroadStyle.muted)
            } else {
                ForEach(receipt.finds, id: \.itemID) { find in
                    Text("\(ItemCatalog.name(of: ItemID(rawValue: find.itemID))) × \(find.quantity)")
                        .padLogFont(17)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(IronroadStyle.levelUp)
                }
            }
        }
        .accessibilityIdentifier("activity-receipt-finds")
    }

    /// What stands in for the finds while there are none to name.
    private var findsWords: ActivityReceiptCopy? {
        if !receipt.settled { return .findsPending }
        if receipt.findsSealed == true { return .findsSealed }
        return receipt.finds.isEmpty ? .noFinds : nil
    }

    private func questionCard(_ question: ActivityQuestionPayload) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question.prompt)
                .font(IronroadStyle.gameFont(size: look.size(15, 18)))
                .foregroundStyle(IronroadStyle.figure)
            Text(question.detail)
                .padLogFont(16)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    respond(.same)
                } label: {
                    Text(question.sameLabel)
                        .font(IronroadStyle.gameFont(size: look.size(14, 18)))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, look.size(14, 20))
                        .frame(minHeight: look.size(40, 44))
                        .stoneSurface(
                            IronroadStyle.phoneSelectedTile,
                            border: IronroadStyle.phoneBronze,
                            cornerRadius: 3,
                            seed: PhoneActivityReceiptSeed.value(for: receipt.activityID) &+ 1
                        )
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 3)
                .disabled(isAnswering)
                .accessibilityIdentifier("activity-question-same")

                Button {
                    respond(.separate)
                } label: {
                    Text(question.separateLabel)
                        .font(IronroadStyle.gameFont(size: look.size(14, 18)))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, look.size(14, 20))
                        .frame(minHeight: look.size(40, 44))
                        .stoneSurface(
                            IronroadStyle.phoneSelectedTile,
                            border: IronroadStyle.phoneBronze,
                            cornerRadius: 3,
                            seed: PhoneActivityReceiptSeed.value(for: receipt.activityID) &+ 2
                        )
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 3)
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
        .containerIdentifier("activity-question-card")
    }

    private func respond(_ value: ActivityAnswer) {
        guard !isAnswering else { return }
        isSending = true
        Task {
            await answer(value)
            isSending = false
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
