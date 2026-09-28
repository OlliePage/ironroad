import IronroadCore
import SwiftUI

/// One frozen workout award, including only the bonus earned by this skill.
/// The tag uses the same wording and rate as the phone. Every current scoring
/// version uses MuscleMemory.Rules.default; a future per-version rate must be
/// carried on the wire before either client can display that historical rate.
struct WatchOutcomeSkillAwardRow: View {
    let award: WorkoutOutcomeSkillAward
    @ScaledMetric(relativeTo: .caption2) private var tagFontSize: CGFloat = 10

    var xpText: String {
        if award.xpAwarded.rounded() == award.xpAwarded { return String(Int(award.xpAwarded)) }
        return award.xpAwarded.formatted(.number.precision(.fractionLength(0...1)))
    }

    var bonusLabel: String? {
        award.muscleMemoryBonusXP > 0 ? "MUSCLE MEMORY ×\(Self.multiplierText)" : nil
    }

    var spokenLabel: String {
        let label = "\(award.skill.displayName), plus \(xpText) XP"
        return bonusLabel == nil ? label : "\(label), boosted by muscle memory, times \(Self.multiplierText)"
    }

    private static var multiplierText: String {
        let multiplier = MuscleMemory.Rules.default.multiplier
        if multiplier.truncatingRemainder(dividingBy: 1) == 0 { return String(Int(multiplier)) }
        return multiplier.formatted(.number.precision(.fractionLength(1)))
    }

    private var skillIcon: some View {
        WatchOutcomeSkillIcon(skill: award.skill)
            .frame(width: 24, height: 24)
    }

    private var skillName: some View {
        Text(award.skill.displayName)
            .font(IronroadStyle.gameFont(size: 13))
            .fixedSize()
    }

    private var awardedXP: some View {
        Text("+\(xpText)")
            .font(IronroadStyle.gameFont(size: 14))
            .foregroundStyle(IronroadStyle.figure)
            .fixedSize()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    skillIcon
                    skillName
                    Spacer(minLength: 2)
                    awardedXP
                }
                VStack(alignment: .leading, spacing: 3) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
                            skillIcon
                            skillName
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            skillIcon
                            skillName
                        }
                    }
                    awardedXP
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let bonusLabel {
                Text(bonusLabel)
                    .font(.system(size: tagFontSize, weight: .heavy))
                    .tracking(0.6)
                    .foregroundStyle(IronroadStyle.progress)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(IronroadStyle.inset)
                    .clipShape(Capsule())
                    .overlay {
                        Capsule().stroke(IronroadStyle.progress.opacity(0.55), lineWidth: 1)
                    }
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(IronroadStyle.well)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenLabel)
        .accessibilityIdentifier("watch.outcome.skill-award.\(award.skill.rawValue)")
    }
}

enum WatchOutcomeFeedback {
    static func haptic(for outcome: WorkoutOutcomePayload) -> WatchOutcomeHaptic {
        let hasIncrease = outcome.progression.map { !$0.levelIncreases.isEmpty }
            ?? outcome.skillAwards.contains { $0.levelAfter > $0.levelBefore }
        if hasIncrease { return .levelUp }
        return outcome.totalXP > 0 ? .success : .none
    }

    static func haptic(for item: ProgressionInboxItem) -> WatchOutcomeHaptic {
        switch item {
        case .outcome(let outcome): haptic(for: outcome)
        case .correction, .decayDigest: .none
        }
    }
}

/// Immutable receipt rows. Raw workout awards are deliberately separate from
/// current Stats deltas and all content is immediately available to scroll.
struct WatchProgressionFacts {
    let item: ProgressionInboxItem

    var workoutXP: Double? { item.workoutOutcome?.totalXP }
    var revealsWorkout: Bool { item.workoutOutcome != nil }
    var snapshotAt: Date? {
        switch item {
        case .outcome(let outcome): outcome.progression?.asOf
        case .correction(let correction): correction.finalizedAt
        case .decayDigest(let digest): digest.occurredAt
        }
    }
    var forecastAt: Date? {
        guard case .decayDigest(let digest) = item else { return nil }
        return digest.forecastAt
    }
    var stats: [WorkoutOutcomeSkillProgression] {
        switch item {
        case .outcome(let outcome):
            let awarded = Set(outcome.skillAwards.map(\.skill))
            return outcome.progression?.skills.filter { $0.xpChange != 0 || awarded.contains($0.skill) } ?? []
        case .correction(let correction): return correction.skills
        case .decayDigest(let digest): return digest.skills
        }
    }
}

struct WatchWorkoutOutcomeScreen: View {
    let presentation: WatchOutcomePresentation
    @ObservedObject var coordinator: WatchNotificationCoordinator
    let onAction: (WatchCanonicalPresentation) -> Void
    let onConnection: (WatchRecoveryIdentity) -> Void
    let onWorkouts: (WatchRecoveryIdentity) -> Void
    private let recoveryIdentity: WatchRecoveryIdentity?
    @Environment(\.dismiss) private var dismiss

    init(presentation: WatchOutcomePresentation, coordinator: WatchNotificationCoordinator,
         onAction: @escaping (WatchCanonicalPresentation) -> Void,
         onConnection: @escaping (WatchRecoveryIdentity) -> Void = { _ in },
         onWorkouts: @escaping (WatchRecoveryIdentity) -> Void = { _ in }) {
        self.presentation = presentation
        self.coordinator = coordinator
        self.onAction = onAction
        self.onConnection = onConnection
        self.onWorkouts = onWorkouts
        recoveryIdentity = coordinator.recoveryIdentity(for: presentation)
    }

    var body: some View {
        Group {
            switch presentation {
            case .canonical(let accepted):
                switch accepted.item {
                case .outcome(let outcome): canonical(outcome)
                case .correction(let correction): correctionSummary(correction)
                case .decayDigest(let digest): decayDigestSummary(digest)
                }
            case .connectionRequired(_, let envelope):
                fallback(
                    envelope: envelope,
                    title: "Connect to view result",
                    message: coordinator.fallbackFailure?.message
                        ?? "Connect this Watch to Ironroad, then retry this result."
                )
            case .unavailable(_, let envelope):
                fallback(
                    envelope: envelope,
                    title: "Outcome unavailable",
                    message: "This result was not found on the connected server."
                )
            case .routeFallback:
                fallback(
                    envelope: nil,
                    title: "Open Workouts",
                    message: "This notification could not be opened. Your workouts and results are available in Workouts."
                )
            }
        }
        .containerBackground(IronroadStyle.background.gradient, for: .navigation)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .accessibilityLabel("Close result")
            }
        }
        .task(id: presentation) {
            // Rendering acknowledges only this accepted immutable item, including
            // a same-ID update. There is no reveal timer or paging state.
            guard !Task.isCancelled, case .canonical(let accepted) = presentation,
                  coordinator.isCurrentPresentation(accepted) else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            await coordinator.didRenderCanonical(accepted)
        }
        .accessibilityIdentifier("watch.outcome.detail")
    }

    private func canonical(_ outcome: WorkoutOutcomePayload) -> some View {
        ScrollView {
            VStack(spacing: 10) {
                if let receipt = outcome.kinetics { KineticsRewardView(receipt: receipt, animate: outcome.seenAt == nil) }
                ForEach(WatchLevelUpGain.gains(in: .outcome(outcome)), id: \.subject) { gain in
                    WatchLevelUpDialog(gain: gain)
                }
                finalSummary(outcome)
                if let reveal = SealedRewardReveal(reward: outcome.reward) {
                    sealedReward(reveal)
                }
                Button(outcome.presentation.actionTitle, action: storedAction)
                    .buttonStyle(.borderedProminent)
                    .tint(IronroadStyle.phoneBronze)
                    .font(IronroadStyle.gameFont(size: 14))
                    .accessibilityIdentifier("watch.outcome.action")
            }
            .padding(.horizontal, 5)
        }
        .scrollIndicators(.hidden)
    }

    private func skillSplit(_ outcome: WorkoutOutcomePayload) -> some View {
        VStack(spacing: 5) {
            Text(outcome.schemaVersion == 2 ? "WORKOUT XP" : "SKILL XP")
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.figure)
            if outcome.skillAwards.isEmpty {
                Text("No skill XP awarded")
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
            } else {
                ForEach(outcome.skillAwards, id: \.skill) { award in
                    WatchOutcomeSkillAwardRow(award: award)
                }
            }
        }
    }

    private func finalSummary(_ outcome: WorkoutOutcomePayload) -> some View {
        VStack(spacing: 5) {
            WatchOutcomeIcon(token: outcome.presentation.iconToken)
                .frame(width: 38, height: 38)
            Text(outcome.workoutTitle)
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text("+\(xp(outcome.totalXP)) \(outcome.schemaVersion == 2 ? "workout XP" : "XP")")
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(IronroadStyle.levelUp)
            Text("Total level \(outcome.totalLevelAfter)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IronroadStyle.cream)
            Text(outcome.finalizedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 9))
                .foregroundStyle(IronroadStyle.muted)
            skillSplit(outcome)
            if outcome.progression != nil {
                currentStats(WatchProgressionFacts(item: .outcome(outcome)))
            }
            receiptStatus
        }
    }

    /// The sealed drop, one fact on its own screenful. The Watch never holds
    /// the app write key (binding decision 7), so it cannot open the drop and
    /// sends the player to the iPhone, where the same outcome opens it.
    private func sealedReward(_ reveal: SealedRewardReveal) -> some View {
        VStack(spacing: 4) {
            Image(reveal.casket == .clue ? "NavQuests" : "NavInventory")
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)
            Text(SealedRewardRevealCopy.heading(reveal.casket))
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.levelUp)
            Text(SealedRewardRevealCopy.openOnPhone)
                .font(.system(size: 11))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(7)
        .background(IronroadStyle.well)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("watch.outcome.sealed-reward")
    }

    private func correctionSummary(_ correction: CorrectionOutcomePayload) -> some View {
        ScrollView {
            VStack(spacing: 7) {
                WatchOutcomeIcon(token: correction.presentation.iconToken)
                    .frame(width: 34, height: 34)
                Text(correction.presentation.title)
                    .font(IronroadStyle.gameFont(size: 19))
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityAddTraits(.isHeader)
                Text(correction.presentation.body)
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.cream)
                currentStats(WatchProgressionFacts(item: .correction(correction)))
                receiptStatus
                Button(correction.presentation.actionTitle, action: storedAction)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("watch.correction.action")
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 5)
        }
        .accessibilityIdentifier("watch.correction.detail")
    }

    private func decayDigestSummary(_ digest: DecayDigestOutcomePayload) -> some View {
        ScrollView {
            VStack(spacing: 7) {
                WatchOutcomeIcon(token: digest.presentation.iconToken).frame(width: 34, height: 34)
                Text(digest.presentation.title)
                    .font(IronroadStyle.gameFont(size: 19))
                    .foregroundStyle(IronroadStyle.decayText)
                    .accessibilityAddTraits(.isHeader)
                Text(digest.presentation.body).font(.system(size: 11))
                Text(DecayDigestContentV1.forecastAssumption(forecastAt: digest.forecastAt)).font(.system(size: 11))
                currentStats(WatchProgressionFacts(item: .decayDigest(digest)))
                receiptStatus
                Button(digest.presentation.actionTitle, action: storedAction)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("watch.decay-digest.action")
            }
            .foregroundStyle(IronroadStyle.cream)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 5)
        }
        .accessibilityIdentifier("watch.decay-digest.detail")
    }

    func currentStats(_ facts: WatchProgressionFacts) -> some View {
        // D1: a definite deadline, not a hedged "projected".
        let forecastHeading = facts.forecastAt.map { "NOW → \(DecayDigestContentV1.deadlineText($0).uppercased())" }
        return VStack(spacing: 5) {
            Text(forecastHeading ?? "STATS AT SYNC")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.cream)
                .accessibilityAddTraits(.isHeader)
            if let date = facts.snapshotAt {
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 9))
                    .foregroundStyle(IronroadStyle.muted)
            }
            if let forecastAt = facts.forecastAt {
                Text("Forecast for " + forecastAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 9))
                    .foregroundStyle(IronroadStyle.muted)
            }
            if facts.stats.isEmpty {
                Text("No current Stats change")
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
            }
            ForEach(facts.stats, id: \.skill) { row in
                VStack(spacing: 2) {
                    HStack(spacing: 4) {
                        WatchOutcomeSkillIcon(skill: row.skill).frame(width: 22, height: 22)
                        Text(row.skill.displayName).font(IronroadStyle.gameFont(size: 13))
                        Spacer(minLength: 2)
                        Text("\(row.levelBefore) → \(row.levelAfter)")
                            .font(IronroadStyle.gameFont(size: 16))
                    }
                    Text(facts.forecastAt == nil
                        ? "\(signedXP(row.xpChange)) current XP"
                        : "XP \(xp(row.totalXPBefore)) → \(xp(row.totalXPAfter))")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(IronroadStyle.cream)
                .padding(5)
                .background(IronroadStyle.well)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(facts.forecastAt == nil
                    ? "\(row.skill.displayName), level \(row.levelBefore) to \(row.levelAfter), \(signedXP(row.xpChange)) current XP"
                    : "\(row.skill.displayName), level \(row.levelBefore) to \(row.levelAfter), XP \(xp(row.totalXPBefore)) to \(xp(row.totalXPAfter))")
            }
        }
        .accessibilityIdentifier("watch.outcome.current-stats")
    }

    @ViewBuilder
    private var receiptStatus: some View {
        if let message = coordinator.receiptSyncMessage {
            Text(message).font(.system(size: 10)).foregroundStyle(IronroadStyle.muted)
            Button("Retry sync") { Task { await coordinator.retryPendingReceipts() } }
                .font(.system(size: 11))
                .buttonStyle(.bordered)
        }
    }

    private func signedXP(_ value: Double) -> String {
        if value > 0 { return "+\(xp(value))" }
        if value < 0 { return "−\(xp(-value))" }
        return "0"
    }

    private func storedAction() {
        guard case .canonical(let captured) = presentation else { return }
        onAction(captured)
    }

    private func fallback(
        envelope: WatchNotificationEnvelope?,
        title: String,
        message: String
    ) -> some View {
        ScrollView {
            VStack(spacing: 7) {
                fallbackIcon(envelope)
                if let envelope {
                    Text(envelope.title)
                        .font(IronroadStyle.gameFont(size: 17))
                        .foregroundStyle(IronroadStyle.figure)
                    Text(envelope.body)
                        .font(.system(size: 10))
                        .foregroundStyle(IronroadStyle.cream)
                }
                Text(title)
                    .font(IronroadStyle.gameFont(size: 16))
                    .foregroundStyle(IronroadStyle.levelUp)
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(IronroadStyle.muted)
                if let recoveryIdentity, case .routeFallback = presentation {
                    Button("Workouts") { onWorkouts(recoveryIdentity) }
                        .accessibilityIdentifier("watch.outcome.workouts")
                } else if let recoveryIdentity {
                    Button("Retry result") {
                        Task { await coordinator.retry(recoveryIdentity) }
                    }
                    .accessibilityIdentifier("watch.outcome.retry")
                    Button("Connection") { onConnection(recoveryIdentity) }
                        .accessibilityIdentifier("watch.outcome.connection")
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
        }
    }

    private func xp(_ value: Double) -> String {
        if value.rounded() == value { return String(Int(value)) }
        return value.formatted(.number.precision(.fractionLength(0...1)))
    }

    func fallbackIcon(_ envelope: WatchNotificationEnvelope?) -> some View {
        WatchOutcomeIcon(token: envelope?.fallbackIconToken ?? .adventureLog)
            .frame(width: 42, height: 42)
            .accessibilityHidden(true)
    }
}

private struct WatchOutcomeIcon: View {
    let token: WorkoutOutcomeIconToken

    var body: some View {
        switch token {
        case .adventureLog:
            Image("NavLog")
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .accessibilityHidden(true)
        case .skill(let skill):
            WatchOutcomeSkillIcon(skill: skill)
        case .fitness:
            LevelUpSubjectIcon(subject: .fitness)
        }
    }
}

private struct WatchOutcomeSkillIcon: View {
    let skill: Skill

    var body: some View {
        SkillIcon(skill: skill)
    }
}
