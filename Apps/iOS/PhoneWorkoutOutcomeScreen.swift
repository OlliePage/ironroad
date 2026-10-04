import IronroadCore
import SwiftUI

enum PhoneOutcomeRevealPolicy {
    static let finalPhase = 3

    static func displayedPhase(
        storedPhase: Int,
        reduceMotion: Bool
    ) -> Int {
        reduceMotion ? finalPhase : storedPhase
    }
}

struct PhoneWorkoutOutcomeScreen: View {
    /// Opens a sealed drop by its id through the idempotent open route; nil
    /// where the screen has no connection to open with (previews, tests).
    typealias SealedRewardOpener = @MainActor (String) async throws -> OpenDropsResponse

    let detail: PhoneOutcomeDetail
    @ObservedObject var inbox: PhoneOutcomeInbox
    let performStoredAction: (ProgressionInboxItem) -> Void
    let openAdventureLog: () -> Void
    private let openSealedReward: SealedRewardOpener?
    /// Feeds the sealed reward's new-item banner (`it-collection-log`). Nil
    /// in previews/tests, where the reveal simply shows no "NEW" badges. A
    /// plain reference: authoritative first-find IDs from the open response
    /// are retained with this reveal across later item-log refreshes.
    private let itemLog: PhoneItemLogStore?
    private let historyActionLabel: String
    private let renderIdentity: PhoneOutcomePresentationIdentity
    private let reduceMotionOverride: Bool?
    /// Nil in previews/tests that construct the screen without a live
    /// connection; the counts panel (Task 14) simply has nothing to load.
    private let settings: ConnectionSettings?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var detailsExpanded: Bool
    @State private var forgeFinishedID: String?
    @State private var revealPhase = 0
    @State private var revealIdentity: PhoneOutcomeRenderTaskIdentity?
    @State private var sealedReward: (eventID: String, reveal: SealedRewardReveal)?
    @State private var newlyObtained: (eventID: String, itemIDs: Set<String>)?
    @State private var rewardScreenEventID: String?

    init(
        detail: PhoneOutcomeDetail,
        inbox: PhoneOutcomeInbox,
        performStoredAction: @escaping (ProgressionInboxItem) -> Void,
        openAdventureLog: @escaping () -> Void,
        openSealedReward: SealedRewardOpener? = nil,
        itemLog: PhoneItemLogStore? = nil,
        historyActionLabel: String = "Adventure Log",
        reduceMotionOverride: Bool? = nil,
        detailsExpandedInitially: Bool = false,
        settings: ConnectionSettings? = nil
    ) {
        self.detail = detail
        self.inbox = inbox
        self.performStoredAction = performStoredAction
        self.openAdventureLog = openAdventureLog
        self.openSealedReward = openSealedReward
        self.itemLog = itemLog
        self.historyActionLabel = historyActionLabel
        // Capture when the presentation is constructed, before its task can
        // yield to a connection change or another presentation.
        renderIdentity = inbox.presentationIdentity
        self.reduceMotionOverride = reduceMotionOverride
        _detailsExpanded = State(initialValue: detailsExpandedInitially)
        self.settings = settings
    }

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    private var renderTaskIdentity: PhoneOutcomeRenderTaskIdentity {
        let canonical = detail.item
        return .init(eventID: detail.id, presentation: renderIdentity, isCanonical: canonical != nil,
                     canonicalContent: canonical)
    }

    private var revealTaskIdentity: PhoneOutcomeRenderTaskIdentity {
        .init(eventID: detail.id, presentation: renderIdentity, isCanonical: renderTaskIdentity.isCanonical)
    }

    private var displayedPhase: Int {
        PhoneOutcomeRevealPolicy.displayedPhase(
            storedPhase: revealIdentity == revealTaskIdentity ? revealPhase : 0,
            reduceMotion: reduceMotion
        )
    }

    private var shouldForge: Bool {
        guard case .canonical(let outcome) = detail else { return false }
        return (outcome.kinetics?.eligibleUnits ?? 0) > 0 && (outcome.seenAt == nil || inbox.pendingForgeIDs.contains(outcome.id)) && forgeFinishedID != outcome.id
    }

    var body: some View {
        NavigationStack {
            ZStack {
                IronroadStyle.background.ignoresSafeArea()
                content
            }
            .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationDestination(isPresented: rewardScreenPresented) {
                if case .canonical(let outcome) = detail, let reveal = rewardReveal(for: outcome) {
                    rewardScreen(outcome: outcome, reveal: reveal)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                if shouldForge {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Skip") { finishForge() }
                            .accessibilityIdentifier("phone.forge.skip")
                    }
                } else if case .canonical = detail, !reduceMotion,
                          displayedPhase < PhoneOutcomeRevealPolicy.finalPhase {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Skip") {
                            revealIdentity = revealTaskIdentity
                            revealPhase = PhoneOutcomeRevealPolicy.finalPhase
                        }
                            .fontWeight(.bold)
                            .accessibilityIdentifier("phone.outcome.skip")
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: renderTaskIdentity) {
            guard let item = detail.item else { return }
            guard !Task.isCancelled else { return }
            if !PhoneLevelUpSequence.gains(in: item).isEmpty {
                // A same-ID upgrade may introduce the first level gain while
                // its earlier no-level reveal is still running. A raised-level
                // receipt always opens complete.
                revealIdentity = revealTaskIdentity
                revealPhase = PhoneOutcomeRevealPolicy.finalPhase
            }
            await Task.yield()
            guard !Task.isCancelled else { return }
            await inbox.didRenderCanonical(.init(item: item, identity: renderIdentity))
        }
        .task(id: revealTaskIdentity) {
            revealIdentity = revealTaskIdentity
            revealPhase = 0
            guard case .canonical(let outcome) = detail else { return }
            // A raised-level receipt opens complete: its congratulations arrive
            // as banners and notifications, and the forge already paces the
            // reward. Only a no-level result keeps the short timed reveal.
            guard !reduceMotion, PhoneLevelUpSequence.gains(in: .outcome(outcome)).isEmpty else {
                revealPhase = PhoneOutcomeRevealPolicy.finalPhase
                return
            }
            for phase in 1...PhoneOutcomeRevealPolicy.finalPhase {
                do {
                    try await Task.sleep(for: .milliseconds(650))
                } catch {
                    return
                }
                guard !Task.isCancelled, revealIdentity == revealTaskIdentity else { return }
                guard revealPhase < phase else { continue }
                withAnimation(.snappy(duration: 0.35)) {
                    revealPhase = phase
                }
            }
        }
        .onDisappear { inbox.finishForge(detail.id, identity: renderIdentity) }
        .accessibilityIdentifier("phone.outcome.detail")
    }

    private var rewardScreenPresented: Binding<Bool> {
        Binding(get: { rewardScreenEventID == detail.id },
                set: { rewardScreenEventID = $0 ? detail.id : nil })
    }

    /// The workout's drop on a screen of its own, the last step of the flow.
    private func rewardScreen(outcome: WorkoutOutcomePayload, reveal: SealedRewardReveal) -> some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer(minLength: 0)
                ScrollView {
                    PhoneSealedRewardView(
                        reveal: reveal, canOpen: openSealedReward != nil,
                        open: { openReward(of: outcome) },
                        newItemIDs: newlyObtained?.eventID == outcome.id ? (newlyObtained?.itemIDs ?? []) : [],
                        takeAll: openSealedReward != nil ? { dismiss() } : nil)
                }
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityIdentifier("phone.outcome.reward-screen")
                if openSealedReward == nil {
                    Button(SealedRewardRevealCopy.done) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .tint(IronroadStyle.phoneBronze)
                        .font(IronroadStyle.gameFont(size: 19))
                        .accessibilityIdentifier("phone.outcome.reward-done")
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func finishForge() {
        forgeFinishedID = detail.id
        inbox.finishForge(detail.id, identity: renderIdentity)
    }

    @ViewBuilder
    private var content: some View {
        switch detail {
        case .canonical(let outcome):
            if shouldForge, let receipt = outcome.kinetics {
                PhoneKineticsForgeView(awards: outcome.skillAwards, totalXP: outcome.totalXP,
                    receipt: receipt, onContinue: { finishForge() })
            } else {
                canonical(outcome)
            }
        case .correction(let correction): correctionContent(correction)
        case .decayDigest(let digest): decayDigestContent(digest)
        case .connectionRequired(_, let envelope):
            fallback(
                envelope: envelope,
                heading: "Connect to view the full result",
                detail: "Connect to your Ironroad server to see the full workout."
            )
        case .unavailable(_, let envelope):
            fallback(
                envelope: envelope,
                heading: "Outcome unavailable",
                detail: "Ironroad couldn't find this outcome on the connected server."
            )
        }
    }

    private func canonical(_ outcome: WorkoutOutcomePayload) -> some View {
        return ScrollView {
            VStack(spacing: 14) {
                // A raised-level result has no headline card: the stored
                // aggregate counts levels, which Ollie rejected as noise. Its
                // congratulations are the per-subject banners and
                // notifications; the receipt below carries every fact.
                if outcome.presentation.category != .levelUp {
                    presentationHeader(.outcome(outcome))
                }
                if let receipt = outcome.kinetics {
                    HStack(spacing: 12) {
                        KineticCoin().frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(receipt.forged > 0 ? "+\(receipt.forged.formatted()) Kinetics forged" : "Forge progress saved")
                                .font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.figure)
                            Text("\(receipt.balanceAfter.formatted()) Kinetics in your pouch")
                                .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream)
                        }
                        Spacer(minLength: 0)
                    }.padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                }

                if displayedPhase >= 1 {
                    outcomeTotals(outcome)
                        .transition(.scale.combined(with: .opacity))

                    if let settings, outcome.source == .hevy, let workoutID = outcome.workoutID {
                        PhoneLiftCountsPanel(workoutID: workoutID, settings: settings)
                            .transition(.opacity)
                    }
                }

                if displayedPhase >= 2 {
                    levelRewards(outcome)
                        .transition(.opacity)
                    skillAwards(outcome.skillAwards, hasProgression: outcome.progression != nil)
                        .transition(.opacity)
                }

                if displayedPhase >= 3 {
                    finalFacts(outcome)
                        .transition(.opacity)

                    outcomeActions(.outcome(outcome))
                }
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private func correctionContent(_ correction: CorrectionOutcomePayload) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                presentationHeader(.correction(correction))
                VStack(alignment: .leading, spacing: 12) {
                    progressionFacts(correction.skills, awardedSkills: [])
                    Text("Stats as of " + correction.finalizedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 12))
                        .foregroundStyle(IronroadStyle.muted)
                }
                .padding(14)
                .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze,
                              cornerRadius: 6, seed: 9_180)
                outcomeActions(.correction(correction))
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private func decayDigestContent(_ digest: DecayDigestOutcomePayload) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                presentationHeader(.decayDigest(digest))
                VStack(alignment: .leading, spacing: 12) {
                    Text(DecayDigestContentV1.forecastAssumption(forecastAt: digest.forecastAt))
                        .font(.system(size: 13))
                        .foregroundStyle(IronroadStyle.cream)
                    progressionFacts(digest.skills, awardedSkills: [], isForecast: true, forecastAt: digest.forecastAt)
                    Text("Recorded " + digest.occurredAt.formatted(date: .abbreviated, time: .shortened))
                    Text("Forecast for " + digest.forecastAt.formatted(date: .abbreviated, time: .shortened))
                }
                .font(.system(size: 12))
                .foregroundStyle(IronroadStyle.muted)
                .padding(14)
                .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze,
                              cornerRadius: 6, seed: 9_180)
                outcomeActions(.decayDigest(digest))
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("phone.decay-digest.detail")
    }

    private func rewardReveal(for outcome: WorkoutOutcomePayload) -> SealedRewardReveal? {
        if let sealedReward, sealedReward.eventID == outcome.id { return sealedReward.reveal }
        return SealedRewardReveal(reward: outcome.reward)
    }

    private func leadsToRewardScreen(_ item: ProgressionInboxItem) -> Bool {
        guard case .outcome(let outcome) = item, outcome.id == detail.id else { return false }
        return RewardScreenFlow.resultAction(for: rewardReveal(for: outcome)) == .continueToReward
    }

    private func openReward(of outcome: WorkoutOutcomePayload) {
        guard let openSealedReward, var reveal = rewardReveal(for: outcome), reveal.beginOpening() else { return }
        sealedReward = (outcome.id, reveal)
        newlyObtained = nil
        let requestIdentity = settings.map { ReadRequestIdentity.current($0) }
        Task { @MainActor in
            guard !Task.isCancelled,
                  requestIdentity == settings.map({ ReadRequestIdentity.current($0) }) else { return }
            var newItemIDs: Set<String> = []
            do {
                let response = try await openSealedReward(reveal.dropID)
                guard !Task.isCancelled,
                      requestIdentity == settings.map({ ReadRequestIdentity.current($0) }) else { return }
                reveal.finish(response)
                if let requestIdentity {
                    newItemIDs = itemLog?.newEntries(in: response, requestedWorkoutID: reveal.dropID,
                                                    identity: requestIdentity) ?? []
                }
            } catch {
                reveal.fail(message: WorkoutLogDropCopy.failure(error))
            }
            guard !Task.isCancelled, sealedReward?.eventID == outcome.id,
                  requestIdentity == settings.map({ ReadRequestIdentity.current($0) }) else { return }
            sealedReward = (outcome.id, reveal)
            newlyObtained = (outcome.id, newItemIDs)
            // Only an open the server just performed; an already-opened or
            // empty answer is not a new reward.
            if case .opened(let drop) = reveal.state, !drop.alreadyOpened, !drop.items.isEmpty {
                feedback.celebrate(.medium)
            }
            await itemLog?.refresh()
        }
    }

    private func outcomeActions(_ item: ProgressionInboxItem) -> some View {
        HStack(spacing: 10) {
            Button(leadsToRewardScreen(item) ? SealedRewardRevealCopy.continueToReward : item.presentation.actionTitle) {
                if leadsToRewardScreen(item) {
                    rewardScreenEventID = detail.id
                    return
                }
                performStoredAction(item)
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(IronroadStyle.phoneBronze)
            .font(IronroadStyle.gameFont(size: 19))
            .accessibilityIdentifier("phone.outcome.action")

            if let next = inbox.items.first(where: { $0.id != item.id }) {
                Button("Next") { inbox.open(next) }
                    .buttonStyle(.bordered)
                    .font(IronroadStyle.gameFont(size: 19))
                    .accessibilityLabel("Next update")
            }
        }
    }

    private func presentationHeader(_ outcome: ProgressionInboxItem) -> some View {
        HStack(spacing: 14) {
            PhoneOutcomeIcon(token: outcome.presentation.iconToken)
                .frame(width: 64, height: 64)
                .padding(8)
                .background(IronroadStyle.inset)
                .clipShape(Circle())
                .overlay {
                    Circle().stroke(
                        outcome.presentation.category == .levelUp
                            ? IronroadStyle.levelUp
                            : IronroadStyle.phoneBronze,
                        lineWidth: 2
                    )
                }

            VStack(alignment: .leading, spacing: 5) {
                Text(outcome.presentation.title)
                    .font(IronroadStyle.gameFont(size: 28))
                    .foregroundStyle(
                        outcome.presentation.category == .decayWarning
                            ? IronroadStyle.decayText
                            : outcome.presentation.category == .correction ? IronroadStyle.cream : IronroadStyle.figure
                    )
                    .minimumScaleFactor(0.68)
                Text(outcome.presentation.body)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(IronroadStyle.cream)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .stoneSurface(
            outcome.presentation.category == .levelUp
                ? IronroadStyle.phoneSelectedTile : IronroadStyle.phoneRail,
            border: outcome.presentation.category == .levelUp
                ? IronroadStyle.levelUp : IronroadStyle.phoneBronze,
            cornerRadius: 7,
            seed: 9_100,
            shadow: true
        )
        .accessibilityElement(children: .combine)
    }

    private func outcomeTotals(_ outcome: WorkoutOutcomePayload) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            factTile(label: "WORKOUT XP", value: "+\(XPFormat.whole(outcome.totalXP))")
            factTile(
                label: "TOTAL LEVEL",
                value: outcome.totalLevelAfter == outcome.totalLevelBefore
                    ? "\(outcome.totalLevelAfter)"
                    : "\(outcome.totalLevelBefore) → \(outcome.totalLevelAfter)"
            )
            // Power uses recorded snapshot levels, never today's live grid.
            if let fitness = outcome.progression?.fitnessLevelChange {
                factTile(
                    label: "POWER LEVEL",
                    value: fitness.after == fitness.before
                        ? "\(fitness.after)"
                        : "\(fitness.before) → \(fitness.after)"
                )
                .accessibilityIdentifier("phone.outcome.fitness-level")
            }
        }
    }

    private func skillAwards(_ awards: [WorkoutOutcomeSkillAward], hasProgression: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(hasProgression ? "WORKOUT XP BY SKILL" : "SKILL XP")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(IronroadStyle.header)
            if awards.isEmpty {
                Text("No skill XP was awarded.")
                    .foregroundStyle(IronroadStyle.muted)
                    .padding(.vertical, 10)
            } else {
                ForEach(awards, id: \.skill) { award in
                    HStack(spacing: 10) {
                        SkillIcon(skill: award.skill)
                            .frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(award.skill.displayName)
                                .font(IronroadStyle.gameFont(size: 18))
                                .foregroundStyle(IronroadStyle.cream)
                            if award.muscleMemoryBonusXP > 0 {
                                PhoneMuscleMemoryTag()
                            }
                        }
                        Spacer()
                        Text("+\(XPFormat.whole(award.xpAwarded)) XP")
                            .font(IronroadStyle.gameFont(size: 19))
                            .foregroundStyle(IronroadStyle.figure)
                    }
                    .padding(10)
                    .stoneSurface(
                        IronroadStyle.well,
                        border: IronroadStyle.phoneBronze.opacity(0.64),
                        cornerRadius: 4,
                        seed: UInt64(9_200 + (Skill.allCases.firstIndex(of: award.skill) ?? 0))
                    )
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(Self.skillAwardAccessibilityLabel(award))
                    .accessibilityIdentifier("phone.outcome.skill-award.\(award.skill.rawValue)")
                }
            }
        }
    }

    private func levelRewards(_ outcome: WorkoutOutcomePayload) -> some View {
        let rows = outcome.progression?.levelIncreases ?? outcome.skillAwards.compactMap { award in
            award.levelAfter > award.levelBefore ? WorkoutOutcomeSkillProgression(skill: award.skill,
                totalXPBefore: award.totalXPBefore, totalXPAfter: award.totalXPAfter,
                levelBefore: award.levelBefore, levelAfter: award.levelAfter) : nil
        }
        return VStack(alignment: .leading, spacing: 10) {
            if !rows.isEmpty {
                Text("SKILLS GROWN")
                    .font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.figure)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                         count: textSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                    ForEach(rows, id: \.skill) { row in
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(spacing: 7) {
                                SkillIcon(skill: row.skill).frame(width: 38, height: 38)
                                Text(row.skill.displayName).font(IronroadStyle.gameFont(size: 19))
                                    .foregroundStyle(IronroadStyle.cream)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text("\(row.levelBefore)").foregroundStyle(IronroadStyle.muted)
                                Text("→").font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.header)
                                Text("\(row.levelAfter)").foregroundStyle(IronroadStyle.figure)
                            }.font(IronroadStyle.gameFont(size: 34)).monospacedDigit()
                            Text("+\(row.levelChange) " + (row.levelChange == 1 ? "LEVEL" : "LEVELS"))
                                .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.levelUp)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .stoneSurface(IronroadStyle.well, border: IronroadStyle.phoneBronze,
                                      cornerRadius: 5, seed: 9_500 + UInt64(Skill.allCases.firstIndex(of: row.skill) ?? 0))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(row.skill.displayName) level \(row.levelBefore) to \(row.levelAfter), gained \(row.levelChange) levels")
                        .accessibilityIdentifier("phone.outcome.level-reward.\(row.skill.rawValue)")
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func finalFacts(_ outcome: WorkoutOutcomePayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if outcome.progression != nil || outcome.kinetics != nil {
                DisclosureGroup("Workout details", isExpanded: $detailsExpanded) {
                    if let progression = outcome.progression {
                        progressionFacts(progression.skills, awardedSkills: Set(outcome.skillAwards.map(\.skill)))
                            .padding(.top, 10)
                    }
                    if let receipt = outcome.kinetics {
                        KineticsWalletView(wallet: receipt.walletAfter).padding(.top, 10)
                    }
                }
                .font(IronroadStyle.gameFont(size: 19))
                .tint(IronroadStyle.header)
                .accessibilityIdentifier("phone.outcome.details")
            }
            Text(outcome.workoutTitle)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(IronroadStyle.header)
            Text(outcome.finalizedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 12)).foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
    }

    private func progressionFacts(_ skills: [WorkoutOutcomeSkillProgression],
                                  awardedSkills: Set<Skill>, isForecast: Bool = false,
                                  forecastAt: Date? = nil) -> some View {
        let rows = skills.filter { $0.xpChange != 0 || $0.levelChange != 0 || awardedSkills.contains($0.skill) }
        // D1: a definite deadline, not a hedged "projected" — "NOW → FRIDAY"
        // reads as a fact due by that day, not a maybe. Third review,
        // should-fix: reading the device's own calendar here (as an earlier
        // fix did) disagreed with `forecastAssumption` just above it on this
        // same screen ("Unless you practise, by Saturday:"), which calls
        // `DecayDigestContentV1.deadlineText`. Calling that same function
        // here instead means every line on the receipt — this heading, the
        // assumption line and the Watch's matching heading — always names
        // the same day, because they all share one Europe/London-anchored
        // computation instead of three independent readings.
        let forecastHeading = forecastAt.map { "NOW → \(DecayDigestContentV1.deadlineText($0).uppercased())" }
            ?? "NOW → SOON"
        return VStack(alignment: .leading, spacing: 10) {
            Text(isForecast ? forecastHeading : "RECORDED SKILL CHANGES")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(IronroadStyle.header)
            if rows.isEmpty {
                Text("Current Stats did not change.")
                    .font(.system(size: 13))
                    .foregroundStyle(IronroadStyle.muted)
            }
            ForEach(rows, id: \.skill) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.skill.displayName).fontWeight(.semibold)
                        Spacer()
                        Text("Level \(row.levelBefore) → \(row.levelAfter)")
                            .foregroundStyle(row.levelChange < 0 ? IronroadStyle.decayText : IronroadStyle.cream)
                    }
                    Text(isForecast
                        ? "XP \(XPFormat.whole(row.totalXPBefore)) → \(XPFormat.whole(row.totalXPAfter))"
                        : "Total XP \(XPFormat.whole(row.totalXPBefore)) → \(XPFormat.whole(row.totalXPAfter)) (\(signedXP(row.xpChange)))")
                        .font(.system(size: 12))
                        .foregroundStyle(IronroadStyle.muted)
                }
                .font(.system(size: 13))
                .foregroundStyle(IronroadStyle.cream)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func signedXP(_ value: Double) -> String {
        (value > 0 ? "+" : value < 0 ? "−" : "") + XPFormat.whole(abs(value))
    }

    private func factTile(label: String, value: String) -> some View {
        VStack(spacing: 5) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .tracking(1)
                .foregroundStyle(IronroadStyle.header)
            Text(value)
                .font(IronroadStyle.gameFont(size: 25))
                .foregroundStyle(IronroadStyle.figure)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .stoneSurface(
            IronroadStyle.well,
            border: IronroadStyle.phoneBronze.opacity(0.72),
            cornerRadius: 4,
            seed: UInt64(value.utf8.reduce(9_400) { ($0 &* 31) &+ UInt64($1) })
        )
        .accessibilityElement(children: .combine)
    }

    private func fallback(
        envelope: CachedNotificationEnvelope?,
        heading: String,
        detail: String
    ) -> some View {
        VStack(spacing: 16) {
            Spacer()
            PhoneOutcomeFallbackIcon(envelope: envelope)
                .frame(width: 76, height: 76)

            if let envelope {
                Text(envelope.title)
                    .font(IronroadStyle.gameFont(size: 27))
                    .foregroundStyle(IronroadStyle.figure)
                Text(envelope.body)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
            }

            Text(heading)
                .font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(IronroadStyle.levelUp)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)

            Button("Open \(historyActionLabel)") {
                openAdventureLog()
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(IronroadStyle.phoneBronze)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }

    /// The VoiceOver label for one skill-award row: a pure function so a
    /// plain in-process unit test can check it directly (as
    /// `PhoneBagItemMenuTests` does for menu rows), independent of whether
    /// this XCTest process ever gets a real accessibility tree for the
    /// SwiftUI hierarchy it hosts (it does not — see
    /// `PhoneOutcomePresentationTests.testMuscleMemoryBonusTagsOnlyTheBoostedSkill`'s
    /// own comment). This is the single source both the row and its test
    /// read, so the two can't drift apart.
    static func skillAwardAccessibilityLabel(_ award: WorkoutOutcomeSkillAward) -> String {
        award.muscleMemoryBonusXP > 0
            ? "\(award.skill.displayName), plus \(XPFormat.whole(award.xpAwarded)) XP, boosted by muscle memory, times \(PhoneMuscleMemoryTag.multiplierText)"
            : "\(award.skill.displayName), plus \(XPFormat.whole(award.xpAwarded)) XP"
    }
}

/// A skill's own row in `skillAwards(_:hasProgression:)` carries this when
/// that skill's XP this session was priced above 1× under `MuscleMemory`
/// (`WorkoutOutcomeSkillAward.muscleMemoryBonusXP > 0`) — the level once held
/// and lost is being regained faster than it was first earned. The
/// multiplier shown reads `MuscleMemory.Rules.default`, which every current
/// `ScoringVersion` uses as its own `muscleMemory` rate — the payload itself
/// does not carry the rate, so a future per-version change would need to put
/// it on the wire for this to keep matching what actually scored.
private struct PhoneMuscleMemoryTag: View {
    var body: some View {
        Text("MUSCLE MEMORY ×\(Self.multiplierText)")
            .font(.system(size: 8, weight: .heavy))
            .tracking(0.6)
            .foregroundStyle(IronroadStyle.progress)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(IronroadStyle.inset)
            .clipShape(Capsule())
            .overlay {
                Capsule().stroke(IronroadStyle.progress.opacity(0.55), lineWidth: 1)
            }
            .accessibilityHidden(true) // the row's own accessibilityLabel already says this
    }

    static var multiplierText: String {
        let multiplier = MuscleMemory.Rules.default.multiplier
        guard multiplier.truncatingRemainder(dividingBy: 1) != 0 else {
            return String(Int(multiplier))
        }
        return multiplier.formatted(.number.precision(.fractionLength(1)))
    }
}
