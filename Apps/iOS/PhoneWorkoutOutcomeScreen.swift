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
    let detail: PhoneOutcomeDetail
    @ObservedObject var inbox: PhoneOutcomeInbox
    let performStoredAction: (ProgressionInboxItem) -> Void
    let openAdventureLog: () -> Void
    private let historyActionLabel: String
    private let renderIdentity: PhoneOutcomePresentationIdentity
    private let reduceMotionOverride: Bool?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var forgeFinishedID: String?
    @State private var revealPhase = 0
    @State private var revealIdentity: PhoneOutcomeRenderTaskIdentity?

    init(
        detail: PhoneOutcomeDetail,
        inbox: PhoneOutcomeInbox,
        performStoredAction: @escaping (ProgressionInboxItem) -> Void,
        openAdventureLog: @escaping () -> Void,
        historyActionLabel: String = "Adventure Log",
        reduceMotionOverride: Bool? = nil
    ) {
        self.detail = detail
        self.inbox = inbox
        self.performStoredAction = performStoredAction
        self.openAdventureLog = openAdventureLog
        self.historyActionLabel = historyActionLabel
        // Capture when the presentation is constructed, before its task can
        // yield to a connection change or another presentation.
        renderIdentity = inbox.presentationIdentity
        self.reduceMotionOverride = reduceMotionOverride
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
                    KineticsRewardView(receipt: receipt)
                }

                if displayedPhase >= 1 {
                    outcomeTotals(outcome)
                        .transition(.scale.combined(with: .opacity))
                }

                if displayedPhase >= 2 {
                    skillAwards(outcome.skillAwards, hasProgression: outcome.progression != nil)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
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
                    Text(DecayDigestContentV1.forecastAssumption)
                        .font(.system(size: 13))
                        .foregroundStyle(IronroadStyle.cream)
                    progressionFacts(digest.skills, awardedSkills: [], isForecast: true)
                    Text("Snapshot " + digest.occurredAt.formatted(date: .abbreviated, time: .shortened))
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

    private func outcomeActions(_ item: ProgressionInboxItem) -> some View {
        HStack(spacing: 10) {
            Button(item.presentation.actionTitle) {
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
        HStack(spacing: 8) {
            factTile(label: "WORKOUT XP", value: "+\(xp(outcome.totalXP))")
            factTile(
                label: "TOTAL LEVEL",
                value: outcome.totalLevelAfter == outcome.totalLevelBefore
                    ? "\(outcome.totalLevelAfter)"
                    : "\(outcome.totalLevelBefore) → \(outcome.totalLevelAfter)"
            )
            // The combat-level analogue, read from the recorded current
            // Stats snapshot with the grids' own formula (schema 2 only).
            if let fitness = outcome.progression?.fitnessLevelChange {
                factTile(
                    label: "FITNESS LEVEL",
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
                        Text(award.skill.displayName)
                            .font(IronroadStyle.gameFont(size: 18))
                            .foregroundStyle(IronroadStyle.cream)
                        Spacer()
                        Text("+\(xp(award.xpAwarded)) XP")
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
                }
            }
        }
    }

    private func finalFacts(_ outcome: WorkoutOutcomePayload) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if let progression = outcome.progression {
                progressionFacts(progression.skills, awardedSkills: Set(outcome.skillAwards.map(\.skill)))
            } else {
                ForEach(outcome.skillAwards.filter { $0.levelAfter > $0.levelBefore }, id: \.skill) {
                    award in
                    HStack {
                        Text("\(award.skill.displayName) level")
                        Spacer()
                        Text("\(award.levelBefore) → \(award.levelAfter)")
                            .foregroundStyle(IronroadStyle.levelUp)
                    }
                    .font(IronroadStyle.gameFont(size: 19))
                }
            }

            Text(outcome.workoutTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(IronroadStyle.header)
            Text((outcome.progression == nil ? "" : "Stats as of ")
                 + outcome.finalizedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 12))
                .foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 5,
            seed: 9_300
        )
    }

    private func progressionFacts(_ skills: [WorkoutOutcomeSkillProgression],
                                  awardedSkills: Set<Skill>, isForecast: Bool = false) -> some View {
        let rows = skills.filter { $0.xpChange != 0 || $0.levelChange != 0 || awardedSkills.contains($0.skill) }
        return VStack(alignment: .leading, spacing: 10) {
            Text(isForecast ? "CURRENT → PROJECTED" : "STATS AT THIS UPDATE")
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
                        Text(isForecast ? "Level \(row.levelBefore) → projected \(row.levelAfter)" : "Level \(row.levelBefore) → \(row.levelAfter)")
                            .foregroundStyle(row.levelChange < 0 ? IronroadStyle.decayText : IronroadStyle.cream)
                    }
                    Text(isForecast
                        ? "XP \(xp(row.totalXPBefore)) → projected \(xp(row.totalXPAfter))"
                        : "Total XP \(xp(row.totalXPBefore)) → \(xp(row.totalXPAfter)) (\(signedXP(row.xpChange)))")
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
        (value > 0 ? "+" : value < 0 ? "−" : "") + xp(abs(value))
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

    private func xp(_ value: Double) -> String {
        if value.rounded() == value { return String(Int(value)) }
        return value.formatted(.number.precision(.fractionLength(0...2)))
    }
}
