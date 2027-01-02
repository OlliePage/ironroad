import IronroadCore
import SwiftUI

/// One frozen workout award, including only the bonus earned by this skill.
/// The tag uses the same wording and rate as the phone. Every current scoring
/// version uses MuscleMemory.Rules.default; a future per-version rate must be
/// carried on the wire before either client can display that historical rate.
struct WatchOutcomeSkillAwardRow: View {
    let award: WorkoutOutcomeSkillAward
    private let tagFontSize: CGFloat = 10

    var xpText: String {
        XPFormat.whole(award.xpAwarded)
    }

    var bonusLabel: String? {
        award.muscleMemoryBonusXP > 0 ? "MUSCLE MEMORY ×\(Self.multiplierText)" : nil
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
        IronroadStyle.numberText("+\(xpText)", size: 14)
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
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(IronroadStyle.well)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityIdentifier("watch.outcome.skill-award.\(award.skill.rawValue)")
    }
}

enum WatchOutcomeFeedback {
    static func haptic(for outcome: WorkoutOutcomePayload) -> WatchOutcomeHaptic {
        // A won pet is as large as level 99, whatever else the workout raised.
        if !outcome.petWins.isEmpty { return WatchOutcomeHaptic(.large) }
        // A level climbed back to is felt as any workout is.
        let levels = outcome.progression?.levelIncreases.filter { $0.levelAfter > outcome.bestBefore($0.skill) ?? $0.levelBefore }.map(\.levelAfter)
            ?? outcome.skillAwards.filter { $0.levelAfter > $0.levelBefore && !$0.isRegained }.map(\.levelAfter)
        guard let highest = levels.max() else { return outcome.earnedXP ? .success : .none }
        return CelebrationSize.forLevel(highest) == .large ? WatchOutcomeHaptic(.large) : .levelUp
    }

    static func haptic(for item: ProgressionInboxItem) -> WatchOutcomeHaptic {
        switch item {
        case .outcome(let outcome): haptic(for: outcome)
        case .correction, .decayDigest: .none
        }
    }

    /// A rubbed lamp. One that Check result finds had landed already is not a new reward.
    static func haptic(for rub: LampSpendResponse, isCheck: Bool) -> WatchOutcomeHaptic {
        guard !(isCheck && rub.duplicate), let size = CelebrationSize.forRub(rub) else { return .none }
        return WatchOutcomeHaptic(size)
    }
}

/// Immutable receipt rows. Raw workout awards are deliberately separate from
/// current Stats deltas and all content is immediately available to scroll.
struct WatchProgressionFacts {
    let item: ProgressionInboxItem

    /// The workout's own. Nil when it earned none itself, as with a workout of one row,
    /// which is paid under an id of its own.
    var workoutXP: Double? { item.workoutOutcome.flatMap { $0.skillAwards.isEmpty ? nil : $0.totalXP } }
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
            return outcome.progression?.skills.filter { $0.isVisibleChange || awarded.contains($0.skill) } ?? []
        case .correction(let correction): return correction.skills
        case .decayDigest(let digest): return digest.skills
        }
    }
}

/// What came out of a result's box.
struct WatchResultBoxPlate: View {
    let casket: SealedRewardReveal.Casket
    let opened: OpenedWorkoutDrop

    var body: some View {
        VStack(spacing: 4) {
            Image(ironroad: casket == .clue ? "NavQuests" : "NavInventory")
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .frame(width: 34, height: 34)
            Text(SealedRewardRevealCopy.heading(casket))
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.levelUp)
            ForEach(Array(opened.items.enumerated()), id: \.offset) { _, stack in row(stack) }
            line(SealedRewardRevealCopy.result(for: opened))
        }
        .frame(maxWidth: .infinity)
        .padding(7)
        .background(IronroadStyle.well)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityIdentifier("watch.outcome.sealed-reward")
    }

    private func row(_ stack: ItemStack) -> some View {
        let name = ItemCatalog.name(of: stack.itemID)
        return HStack(spacing: 6) {
            WatchBagItemArt(entry: WatchBagArt.entry(for: stack.itemID)).frame(width: 22, height: 22)
            line(stack.quantity > 1 ? "\(name) ×\(stack.quantity)" : name)
        }
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .ironroadText(.body, size: 13)
            .foregroundStyle(IronroadStyle.cream)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct WatchWorkoutOutcomeScreen: View {
    let presentation: WatchOutcomePresentation
    @ObservedObject var coordinator: WatchNotificationCoordinator
    let onAction: (WatchCanonicalPresentation) -> Void
    let onInventory: (WatchCanonicalPresentation) -> Void
    let onConnection: (WatchRecoveryIdentity) -> Void
    let onWorkouts: (WatchRecoveryIdentity) -> Void
    /// Its boxes are where this result's is opened.
    private let hub: WatchWorkoutHub?
    private let recoveryIdentity: WatchRecoveryIdentity?
    private enum Page: Hashable { case box }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(presentation: WatchOutcomePresentation, coordinator: WatchNotificationCoordinator,
         onAction: @escaping (WatchCanonicalPresentation) -> Void,
         onInventory: @escaping (WatchCanonicalPresentation) -> Void = { _ in },
         onConnection: @escaping (WatchRecoveryIdentity) -> Void = { _ in },
         onWorkouts: @escaping (WatchRecoveryIdentity) -> Void = { _ in },
         hub: WatchWorkoutHub? = nil) {
        self.presentation = presentation
        self.coordinator = coordinator
        self.onAction = onAction
        self.onInventory = onInventory
        self.hub = hub
        self.onConnection = onConnection
        self.onWorkouts = onWorkouts
        recoveryIdentity = coordinator.recoveryIdentity(for: presentation)
    }

    var body: some View {
        Group {
            switch presentation {
            case .canonical(let accepted):
                switch accepted.item {
                case .outcome(let outcome): canonical(outcome, match: accepted.match)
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
        // What broke is off the body, so the character and the bag are read again.
        .task(id: presentation) {
            guard presentation.canonical?.item.workoutOutcome?.brokenGear.isEmpty == false else { return }
            await hub?.reread([.equipment, .bag])
        }
        // The player may open the box on the iPhone with this page still open, so each raise of the wrist asks again.
        .task(id: scenePhase) {
            guard scenePhase == .active, sealedBox != nil else { return }
            await hub?.boxes.refresh()
        }
        // By value, not `isPresented`: from a sheet, on a busy Watch, that lays out the bar and the new page over
        // and over, and the app stands still (seen at 40 mm, 27 December 2026).
        .navigationDestination(for: Page.self) { _ in
            if let hub, let sealedBox { WatchBoxScreen(hub: hub, box: sealedBox, onInventory: showInventory) }
        }
        .accessibilityIdentifier("watch.outcome.detail")
    }

    /// The box as the result was stored with it: always shut.
    private var sealedBox: SealedRewardReveal? {
        SealedRewardReveal(reward: presentation.canonical?.item.workoutOutcome?.reward)
    }

    private func box(for outcome: WorkoutOutcomePayload) -> WatchResultBox {
        hub?.boxes.box(for: outcome) ?? WatchResultBox(outcome: outcome, drops: .none)
    }

    private func canonical(_ outcome: WorkoutOutcomePayload, match: RookResult?) -> some View {
        let result = box(for: outcome)
        return ScrollView {
            VStack(spacing: 10) {
                if match == nil, let receipt = outcome.kinetics {
                    KineticsRewardView(receipt: receipt, animate: outcome.seenAt == nil)
                }
                ForEach(WatchLevelUpGain.gains(in: .outcome(outcome)), id: \.subject) { gain in
                    WatchLevelUpDialog(gain: gain)
                }
                BrokenGearPanel(items: outcome.brokenGear, picture: 40, size: 16)
                finalSummary(outcome)
                if let match {
                    if let receipt = outcome.kinetics, receipt.eligibleUnits > 0 {
                        KineticsRewardView(receipt: receipt, animate: outcome.seenAt == nil)
                    }
                    VStack(spacing: 5) {
                        Text(WorkoutLogCopy.matchXP)
                            .font(IronroadStyle.gameFont(size: 16))
                            .foregroundStyle(IronroadStyle.cream)
                        WatchRookScore(result: match, unit: 0.85)
                    }
                    .containerIdentifier("watch.outcome.rook")
                }
                if let opened = result.opened, let casket = result.reveal?.casket {
                    WatchResultBoxPlate(casket: casket, opened: opened)
                }
                Group {
                    switch result.button {
                    case .openBox: NavigationLink(result.buttonTitle, value: Page.box)
                    case .inventory: Button(result.buttonTitle, action: showInventory)
                    case .stored: Button(result.buttonTitle, action: storedAction)
                    }
                }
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
            ForEach(outcome.skillAwards, id: \.skill) { award in
                WatchOutcomeSkillAwardRow(award: award)
            }
        }
    }

    func finalSummary(_ outcome: WorkoutOutcomePayload) -> some View {
        let workoutXP = WatchProgressionFacts(item: .outcome(outcome)).workoutXP
        return VStack(spacing: 5) {
            WatchOutcomeIcon(token: outcome.presentation.iconToken)
                .frame(width: 38, height: 38)
            IronroadStyle.wordsText(outcome.workoutTitle, size: 17)
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if let workoutXP {
                IronroadStyle.numberText("+\(XPFormat.whole(workoutXP)) \(outcome.schemaVersion == 2 ? "workout XP" : "XP")", size: 21)
                    .foregroundStyle(IronroadStyle.levelUp)
            } else {
                IronroadStyle.numberText(box(for: outcome).words.body, size: IronroadStyle.TypeStyle.body.size)
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
            }
            ForEach(outcome.petWins, id: \.self) { pet in
                Text(PetWinPresentation.title(pet))
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.figure)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("watch.outcome.pet")
            }
            WatchSessionBonusLines(bonuses: outcome.bonuses)
            Text("Total level \(outcome.totalLevelAfter)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IronroadStyle.cream)
            Text(outcome.occurredAt.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 9))
                .foregroundStyle(IronroadStyle.muted)
            if workoutXP != nil { skillSplit(outcome) }
            if outcome.progression != nil {
                currentStats(WatchProgressionFacts(item: .outcome(outcome)))
            }
            receiptStatus
        }
    }

    private func correctionSummary(_ correction: CorrectionOutcomePayload) -> some View {
        ScrollView {
            VStack(spacing: 7) {
                WatchOutcomeIcon(token: correction.presentation.iconToken)
                    .frame(width: 34, height: 34)
                Text(correction.presentation.title)
                    .font(IronroadStyle.gameFont(size: 19))
                    .foregroundStyle(IronroadStyle.cream)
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
                        ? "\(XPFormat.signed(row.xpChange)) current XP"
                        : "XP \(XPFormat.whole(row.totalXPBefore)) → \(XPFormat.whole(row.totalXPAfter))")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(IronroadStyle.cream)
                .padding(5)
                .background(IronroadStyle.well)
                .clipShape(RoundedRectangle(cornerRadius: 4))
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

    private func storedAction() {
        guard case .canonical(let captured) = presentation else { return }
        onAction(captured)
    }

    private func showInventory() {
        guard case .canonical(let captured) = presentation else { return }
        onInventory(captured)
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

    func fallbackIcon(_ envelope: WatchNotificationEnvelope?) -> some View {
        WatchOutcomeIcon(token: envelope?.fallbackIconToken ?? .adventureLog)
            .frame(width: 42, height: 42)
    }
}

private struct WatchOutcomeIcon: View {
    let token: WorkoutOutcomeIconToken

    var body: some View {
        switch token {
        case .adventureLog:
            Image(ironroad: "NavLog")
                .resizable()
                .interpolation(.none)
                .scaledToFit()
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
