import IronroadCore
import SwiftUI

enum PhoneOutcomeRevealPolicy {
    static let finalPhase = 3

    static func displayedPhase(
        storedPhase: Int,
        revealImmediately: Bool
    ) -> Int {
        revealImmediately ? finalPhase : storedPhase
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
    private let revealImmediately: Bool
    /// Nil in previews/tests that construct the screen without a live
    /// connection; the sealed reward then simply opens nothing.
    private let settings: ConnectionSettings?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.scenePhase) private var scenePhase
    @State private var detailsExpanded: Bool
    @State private var xpBySkillExpanded: Bool
    @State private var forgeFinishedID: String?
    @State private var revealPhase = 0
    @State private var revealIdentity: PhoneOutcomeRenderTaskIdentity?
    @State private var sealedReward: (eventID: String, reveal: SealedRewardReveal)?
    @State private var newlyObtained: (eventID: String, itemIDs: Set<String>)?
    @State private var rewardScreenEventID: String?
    @State private var freshRewardEventID: String?
    @State private var isScreenVisible = false
    @State private var rewardPresentationGeneration = 0

    init(
        detail: PhoneOutcomeDetail,
        inbox: PhoneOutcomeInbox,
        performStoredAction: @escaping (ProgressionInboxItem) -> Void,
        openAdventureLog: @escaping () -> Void,
        openSealedReward: SealedRewardOpener? = nil,
        itemLog: PhoneItemLogStore? = nil,
        historyActionLabel: String = "Adventure Log",
        revealImmediately: Bool = false,
        detailsExpandedInitially: Bool = false,
        xpBySkillExpandedInitially: Bool? = nil,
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
        self.revealImmediately = revealImmediately
        _detailsExpanded = State(initialValue: detailsExpandedInitially)
        // Ollie, 10 Oct 2026: with level-ups the cards lead and the XP list
        // starts folded; with none, the list is the result, so it starts open.
        let raisedLevels: Bool
        if case .canonical(let outcome) = detail {
            raisedLevels = !Self.levelIncreases(in: outcome).isEmpty
        } else {
            raisedLevels = false
        }
        _xpBySkillExpanded = State(initialValue: xpBySkillExpandedInitially ?? !raisedLevels)
        self.settings = settings
    }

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
            revealImmediately: revealImmediately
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
                } else if case .canonical = detail, !revealImmediately,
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
            guard !revealImmediately, PhoneLevelUpSequence.gains(in: .outcome(outcome)).isEmpty else {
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
        .onAppear { isScreenVisible = true }
        .onDisappear {
            isScreenVisible = false
            rewardPresentationGeneration &+= 1
            freshRewardEventID = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                rewardPresentationGeneration &+= 1
                freshRewardEventID = nil
            }
        }
        .onChange(of: settings?.configurationVersion) { _, _ in
            rewardPresentationGeneration &+= 1
            freshRewardEventID = nil
            sealedReward = nil
            newlyObtained = nil
            dismiss()
        }
        .accessibilityIdentifier("phone.outcome.detail")
    }

    private var rewardScreenPresented: Binding<Bool> {
        Binding(get: { rewardScreenEventID == detail.id },
                set: {
                    if !$0 {
                        rewardPresentationGeneration &+= 1
                        freshRewardEventID = nil
                    }
                    rewardScreenEventID = $0 ? detail.id : nil
                })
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
                        takeAll: openSealedReward != nil ? { dismiss() } : nil,
                        freshOpenID: freshRewardEventID == outcome.id ? reveal.dropID : nil,
                        configurationVersion: settings?.configurationVersion ?? 0)
                        .id(outcome.id)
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
        .modifier(PhoneRewardToastRail())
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
                // Ollie, 10 Oct 2026: nothing above the level-up cards. The
                // Kinetics line, the WORKOUT XP / TOTAL LEVEL / POWER LEVEL
                // tiles and the lift counts box are gone; the forge already
                // shows the Kinetics, and Workout details keeps the wallet.
                if displayedPhase >= 1 {
                    levelRewards(outcome)
                        .transition(.opacity)
                }

                if displayedPhase >= 2 {
                    xpBySkillFold(outcome)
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
        freshRewardEventID = nil
        let requestIdentity = settings.map { ReadRequestIdentity.current($0) }
        let presentationGeneration = rewardPresentationGeneration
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
            if isScreenVisible, scenePhase == .active,
               rewardScreenEventID == outcome.id,
               presentationGeneration == rewardPresentationGeneration,
               inbox.presentationIdentity == renderIdentity,
               let event = OpenedDropCelebration.event(for: reveal) {
                freshRewardEventID = outcome.id
                feedback.celebrate(event.size)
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
                    .accessibilityIdentifier("phone.outcome.next")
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
    }

    private func xpBySkillFold(_ outcome: WorkoutOutcomePayload) -> some View {
        PhoneFoldSection(title: outcome.progression != nil ? "WORKOUT XP BY SKILL" : "SKILL XP",
                         isExpanded: $xpBySkillExpanded, seed: 9_300,
                         toggleIdentifier: "phone.outcome.xp-by-skill") {
            skillAwards(outcome.skillAwards)
        }
    }

    private func skillAwards(_ awards: [WorkoutOutcomeSkillAward]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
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
                        }
                        Spacer()
                        IronroadStyle.numberText("+\(XPFormat.whole(award.xpAwarded)) XP", size: 19)
                            .foregroundStyle(IronroadStyle.figure)
                    }
                    .padding(10)
                    .stoneSurface(
                        IronroadStyle.well,
                        border: IronroadStyle.phoneBronze.opacity(0.64),
                        cornerRadius: 4,
                        seed: UInt64(9_200 + (Skill.allCases.firstIndex(of: award.skill) ?? 0))
                    )
                    .muscleMemoryEdge(award.muscleMemoryBonusXP > 0, cornerCut: 4)
                    .accessibilityIdentifier("phone.outcome.skill-award.\(award.skill.rawValue)")
                }
            }
        }
    }

    private static func levelIncreases(in outcome: WorkoutOutcomePayload) -> [WorkoutOutcomeSkillProgression] {
        outcome.progression?.levelIncreases ?? outcome.skillAwards.compactMap { award in
            award.levelAfter > award.levelBefore ? WorkoutOutcomeSkillProgression(skill: award.skill,
                totalXPBefore: award.totalXPBefore, totalXPAfter: award.totalXPAfter,
                levelBefore: award.levelBefore, levelAfter: award.levelAfter) : nil
        }
    }

    private func levelRewards(_ outcome: WorkoutOutcomePayload) -> some View {
        let rows = Self.levelIncreases(in: outcome)
        // Ollie, 10 Oct 2026: a muscle-memory boost is marked on the card of
        // the skill it applied to, with the same green edge as the Log tiles.
        let boosted = Set(outcome.skillAwards.filter { $0.muscleMemoryBonusXP > 0 }.map(\.skill))
        return VStack(alignment: .leading, spacing: 10) {
            if !rows.isEmpty {
                Text("SKILLS GROWN")
                    .font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.figure)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                         count: 2), spacing: 10) {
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
                        .muscleMemoryEdge(boosted.contains(row.skill), cornerCut: 5)
                        .accessibilityIdentifier("phone.outcome.level-reward.\(row.skill.rawValue)")
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func finalFacts(_ outcome: WorkoutOutcomePayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if outcome.bonusWeekend != nil { PhoneBonusWeekendReceiptLine() }
            if outcome.progression != nil || outcome.kinetics != nil {
                PhoneFoldSection(title: "WORKOUT DETAILS", isExpanded: $detailsExpanded, seed: 9_310,
                                 toggleIdentifier: "phone.outcome.details") {
                    if let progression = outcome.progression {
                        progressionFacts(progression.skills, awardedSkills: Set(outcome.skillAwards.map(\.skill)))
                    }
                    if let receipt = outcome.kinetics {
                        KineticsWalletView(wallet: receipt.walletAfter)
                    }
                }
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
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func signedXP(_ value: Double) -> String {
        (value > 0 ? "+" : value < 0 ? "−" : "") + XPFormat.whole(abs(value))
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
    }
}
