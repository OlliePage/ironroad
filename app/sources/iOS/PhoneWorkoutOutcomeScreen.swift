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

    typealias SavedReader = @MainActor (String) async throws -> WorkoutSavedPayload

    let detail: PhoneOutcomeDetail
    @ObservedObject var inbox: PhoneOutcomeInbox
    let performStoredAction: (ProgressionInboxItem) -> Void
    let openAdventureLog: () -> Void
    let openSealedReward: SealedRewardOpener?
    /// Reads what a workout did about fading; nil where there is no server to ask.
    let readSaved: SavedReader?
    /// What became of each workout's box. The result itself only ever says "sealed".
    private let drops: WorkoutLogDrops
    /// Feeds the sealed reward's new-item banner (`it-collection-log`). Nil
    /// in previews/tests, where the reveal simply shows no "NEW" badges. A
    /// plain reference: authoritative first-find IDs from the open response
    /// are retained with this reveal across later item-log refreshes.
    private let itemLog: PhoneItemLogStore?
    let historyActionLabel: String
    @State private var renderIdentity: PhoneOutcomePresentationIdentity
    let revealImmediately: Bool
    /// Nil in previews/tests that construct the screen without a live
    /// connection; the sealed reward then simply opens nothing.
    private let settings: ConnectionSettings?
    private let readWorkout: ((String) async throws -> WorkoutDetailPayload)?

    @Environment(\.dismiss) var dismiss
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.scenePhase) private var scenePhase
    @State private var detailsExpanded: Bool
    @State private var xpBySkillExpanded: Bool
    @State private var forgeFinishedID: String?
    /// The player asked to watch this workout's forge again. It pays nothing.
    @State private var forgesAgain = false
    /// A workout logged here whose XP has not poured on this device yet.
    @State private var pour: WorkoutPourModel?
    @State private var revealPhase = 0
    @State private var revealIdentity: PhoneOutcomeRenderTaskIdentity?
    @State private var sealedReward: (eventID: String, opening: SealedRewardOpening)?
    @State private var rewardScreenEventID: String?
    @State private var isScreenVisible = false
    @State private var saved: (eventID: String, payload: WorkoutSavedPayload)?
    /// Two columns, with the drop beside the result, or the iPhone's one. A
    /// cover is laid over the shell and takes no measurements from it, so it
    /// goes by its own width and the shell's rule. A window turned or resized
    /// changes this and nothing else: what the screen has already played, and
    /// what it is waiting for, stay where they are.
    @State private var style: ShellLayout.Style = UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
    var isWide: Bool { style == .pad }

    init(
        detail: PhoneOutcomeDetail,
        inbox: PhoneOutcomeInbox,
        performStoredAction: @escaping (ProgressionInboxItem) -> Void,
        openAdventureLog: @escaping () -> Void,
        openSealedReward: SealedRewardOpener? = nil,
        readSaved: SavedReader? = nil,
        drops: WorkoutLogDrops = .none,
        itemLog: PhoneItemLogStore? = nil,
        historyActionLabel: String = "Adventure Log",
        revealImmediately: Bool = false,
        detailsExpandedInitially: Bool = false,
        xpBySkillExpandedInitially: Bool? = nil,
        settings: ConnectionSettings? = nil,
        readWorkout: ((String) async throws -> WorkoutDetailPayload)? = nil
    ) {
        self.detail = detail
        self.inbox = inbox
        self.performStoredAction = performStoredAction
        self.openAdventureLog = openAdventureLog
        self.openSealedReward = openSealedReward
        self.readSaved = readSaved
        self.drops = drops
        self.itemLog = itemLog
        self.historyActionLabel = historyActionLabel
        // Capture when the presentation is constructed, before its task can
        // yield to a connection change or another presentation.
        _renderIdentity = State(initialValue: inbox.presentationIdentity)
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
        self.readWorkout = readWorkout
        // Decided once, or the page would change as its own pour ends.
        _pour = State(initialValue: revealImmediately ? nil : Self.pourOwed(detail, in: inbox))
    }

    /// The pour takes the place of a forge, and only for a workout logged here.
    static func pourOwed(_ detail: PhoneOutcomeDetail, in inbox: PhoneOutcomeInbox) -> WorkoutPourModel? {
        guard case .canonical(let outcome) = detail, inbox.owesPour(outcome) else { return nil }
        let summary = LiveWorkoutFiles().rookSummary(for: outcome.workoutID, scope: inbox.presentationIdentity.readScope)
        return WorkoutPourModel(outcome: outcome, summary: summary, pours: true)
    }

    private var renderTaskIdentity: PhoneOutcomeRenderTaskIdentity {
        let canonical = detail.item
        return .init(eventID: detail.id, presentation: renderIdentity, isCanonical: canonical != nil,
                     canonicalContent: canonical)
    }

    var revealTaskIdentity: PhoneOutcomeRenderTaskIdentity {
        .init(eventID: detail.id, presentation: renderIdentity, isCanonical: renderTaskIdentity.isCanonical)
    }

    var displayedPhase: Int {
        PhoneOutcomeRevealPolicy.displayedPhase(
            storedPhase: revealIdentity == revealTaskIdentity ? revealPhase : 0,
            revealImmediately: revealImmediately
        )
    }

    /// The timed parts are still arriving, and Skip would bring them all.
    var canSkipReveal: Bool {
        guard case .canonical = detail, !revealImmediately, pour == nil else { return false }
        return displayedPhase < PhoneOutcomeRevealPolicy.finalPhase
    }

    func skipReveal() {
        revealIdentity = revealTaskIdentity
        revealPhase = PhoneOutcomeRevealPolicy.finalPhase
    }

    private var forging: (outcome: WorkoutOutcomePayload, receipt: KineticsForgeReceipt)? {
        switch detail {
        case .forgeAgain(let outcome):
            return outcome.kinetics.map { (outcome, $0) }
        case .canonical(let outcome):
            guard pour == nil, let receipt = outcome.kinetics, receipt.eligibleUnits > 0,
                  forgesAgain || (inbox.pendingForgeIDs.contains(outcome.id) && forgeFinishedID != outcome.id) else { return nil }
            return (outcome, receipt)
        default: return nil
        }
    }

    /// From the Log the forge is all there is to see, and it ends back there.
    private var isForgeAlone: Bool {
        if case .forgeAgain = detail { true } else { false }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                if isWide {
                    PadGateBackdrop(isDimmed: true).ignoresSafeArea()
                } else {
                    IronroadStyle.background.ignoresSafeArea()
                }
                // One forge for every window, so that its clock and the strikes
                // it has already struck outlive a change of width.
                if let pour {
                    WorkoutPourScreen(model: pour, services: .init(readWorkout: readWorkout, openSealedReward: openSealedReward, drops: drops,
                                                                   itemLog: itemLog, settings: settings).withRook(files: LiveWorkoutFiles(), scope: renderIdentity.readScope),
                                      isPad: isWide, contentPadding: 24, words: pour.outcome.workoutTitle,
                                      wagerSource: .init(inbox: inbox, identity: renderIdentity, files: LiveWorkoutFiles(),
                                                         scope: { settings?.accountScope ?? "" }, client: {
                                          guard let read = settings?.configuration else { return nil }
                                          return SkillsAPIClient(baseURL: read.url, readKey: read.key)
                                      }),
                                      ended: { inbox.finishPour(pour.outcome.id, identity: renderIdentity) }, close: { dismiss() }) { _ in EmptyView() }
                        .padding(.top, isWide ? 24 : 0)
                } else if let (outcome, receipt) = forging {
                    PhoneKineticsForgeView(awards: outcome.skillAwards, totalXP: outcome.totalXP,
                        receipt: receipt, onContinue: { finishForge() }, doneTitle: isForgeAlone ? "Done" : "View rewards",
                        isWide: isWide, close: { dismiss() }, skip: { finishForge() })
                } else if isWide {
                    padContent
                } else {
                    content
                }
            }
            // Without it the forge's title leaves the bar tall enough to cover
            // the result's first heading.
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar(isWide ? .hidden : .automatic, for: .navigationBar)
            .navigationDestination(isPresented: rewardScreenPresented) {
                if case .canonical(let outcome) = detail, let reveal = rewardReveal(for: outcome) {
                    rewardScreen(outcome: outcome, reveal: reveal)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                if forging != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Skip") { finishForge() }
                            .accessibilityIdentifier("phone.forge.skip")
                    }
                } else if canSkipReveal {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Skip") { skipReveal() }
                            .fontWeight(.bold)
                            .accessibilityIdentifier("phone.outcome.skip")
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width in
            style = ShellLayout.style(shellWidth: width - 2 * ShellLayout.outerMargin, previous: style)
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
            // The result stands without it, so one that cannot be read is left out.
            guard case .canonical(let outcome) = detail, let payload = try? await readSaved?(outcome.id), !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.35)) { saved = (outcome.id, payload) }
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
        .onDisappear {
            // A pour owns its own completion, which can be after the forge.
            if !isForgeAlone && pour == nil { inbox.finishForge(detail.id, identity: renderIdentity) }
        }
        .onAppear { isScreenVisible = true }
        .onDisappear {
            isScreenVisible = false
            sealedReward?.opening.leave()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { sealedReward?.opening.leave() }
        }
        .onChange(of: settings?.configurationVersion) { _, _ in
            sealedReward = nil
            dismiss()
        }
        .accessibilityIdentifier("phone.outcome.detail")
    }

    /// Wide, the drop is beside the result and has no page to push. The player
    /// has not left it, so a page that goes for that reason alone ends nothing.
    private var rewardScreenPresented: Binding<Bool> {
        Binding(get: { !isWide && rewardScreenEventID == detail.id },
                set: {
                    if !$0, isWide { return }
                    if !$0 { sealedReward?.opening.leave() }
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
                        newItemIDs: rewardOpening(for: outcome)?.newItemIDs ?? [],
                        takeAll: openSealedReward != nil ? { dismiss() } : nil,
                        opening: rewardOpening(for: outcome))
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
        guard !isForgeAlone else { return dismiss() }
        forgesAgain = false
        forgeFinishedID = detail.id
        inbox.finishForge(detail.id, identity: renderIdentity)
    }

    @ViewBuilder
    private var content: some View {
        switch detail {
        case .forgeAgain: EmptyView()
        case .canonical(let outcome):
            canonical(outcome)
        case .correction(let correction): correctionContent(correction)
        case .decayDigest(let digest): decayDigestContent(digest)
        case .connectionRequired(_, let envelope), .unavailable(_, let envelope):
            if let words = fallbackWords {
                fallback(envelope: envelope, heading: words.heading, detail: words.detail)
            }
        }
    }

    /// Why there is no result to show.
    var fallbackWords: (heading: String, detail: String)? {
        switch detail {
        case .connectionRequired:
            ("Connect to view the full result", "Connect to your Ironroad server to see the full workout.")
        case .unavailable:
            ("Outcome unavailable", "Ironroad couldn't find this outcome on the connected server.")
        case .canonical, .forgeAgain, .correction, .decayDigest: nil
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
                    BrokenGearPanel(items: outcome.brokenGear, picture: 76, size: 24)
                        .transition(.opacity)
                    petCard(outcome)
                        .transition(.opacity)
                    savedPanel(outcome)
                }

                // A workout of one row has no skills of its own to list.
                if displayedPhase >= 2, !outcome.skillAwards.isEmpty {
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

    func saved(by outcome: WorkoutOutcomePayload) -> WorkoutSavedPayload? {
        saved?.eventID == outcome.id ? saved?.payload : nil
    }

    @ViewBuilder
    func savedPanel(_ outcome: WorkoutOutcomePayload) -> some View {
        if let payload = saved(by: outcome), !payload.saved.isEmpty || (!isWide && !payload.stillFading.isEmpty) {
            PhoneWorkoutSavedPanel(payload: payload, isFinished: revealImmediately, showsStillFading: !isWide)
                .id(outcome.id)
                .transition(.opacity)
        }
    }

    private func correctionContent(_ correction: CorrectionOutcomePayload) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                presentationHeader(.correction(correction))
                VStack(alignment: .leading, spacing: 12) {
                    progressionFacts(correction.skills, awardedSkills: [])
                    Text(Self.statsDate(correction))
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
                    ForEach(Self.forecastDates(digest), id: \.self) { Text($0) }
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

    func rewardOpening(for outcome: WorkoutOutcomePayload) -> SealedRewardOpening? {
        sealedReward?.eventID == outcome.id ? sealedReward?.opening : nil
    }

    func rewardReveal(for outcome: WorkoutOutcomePayload) -> SealedRewardReveal? {
        (rewardOpening(for: outcome)?.reveal ?? SealedRewardReveal(reward: outcome.reward))?.asListed(in: drops)
    }

    /// The stored words, but for those that say a box is waiting which is open.
    func words(for item: ProgressionInboxItem) -> WorkoutOutcomePresentationPayload {
        guard case .outcome(let outcome) = item, case .opened? = rewardReveal(for: outcome)?.state else { return item.presentation }
        return outcome.presentation.withRewardOpened
    }

    func leadsToRewardScreen(_ item: ProgressionInboxItem) -> Bool {
        guard case .outcome(let outcome) = item, outcome.id == detail.id else { return false }
        return RewardScreenFlow.resultAction(for: rewardReveal(for: outcome)) == .continueToReward
    }

    func openReward(of outcome: WorkoutOutcomePayload) {
        guard let openSealedReward, let opening = rewardOpening(for: outcome)
            ?? SealedRewardReveal(reward: outcome.reward).map({ SealedRewardOpening($0) }) else { return }
        sealedReward = (outcome.id, opening)
        // Tapped beside the result, the drop is what the player is looking at:
        // a window made narrow while it opens goes to its page.
        rewardScreenEventID = outcome.id
        opening.open(settings: settings, itemLog: itemLog, feedback: feedback, isOnScreen: {
            isScreenVisible && scenePhase == .active && rewardScreenEventID == outcome.id
                && inbox.presentationIdentity == renderIdentity
        }, request: openSealedReward)
    }

    private func outcomeActions(_ item: ProgressionInboxItem) -> some View {
        HStack(spacing: 10) {
            Button(leadsToRewardScreen(item) ? SealedRewardRevealCopy.continueToReward : words(for: item).actionTitle) {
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
                Text(words(for: outcome).body)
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
        PhoneFoldSection(title: Self.xpHeading(outcome),
                         isExpanded: $xpBySkillExpanded, seed: 9_300,
                         toggleIdentifier: "phone.outcome.xp-by-skill") {
            skillAwards(outcome.skillAwards)
        }
    }

    private func skillAwards(_ awards: [WorkoutOutcomeSkillAward]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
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

    static func xpHeading(_ outcome: WorkoutOutcomePayload) -> String {
        outcome.progression != nil ? "WORKOUT XP BY SKILL" : "SKILL XP"
    }

    /// "+2 LEVELS", "2 WON BACK", or "+1, 2 WON BACK" for one that went past its best.
    static func levelsGained(_ row: WorkoutOutcomeSkillProgression, best: Int? = nil) -> String {
        let back = max(0, min(row.levelAfter, best ?? row.levelBefore) - row.levelBefore), new = row.levelChange - back
        if back > 0 { return (new > 0 ? "+\(new), " : "") + "\(back) WON BACK" }
        return "+\(new) " + (new == 1 ? "LEVEL" : "LEVELS")
    }

    static func bests(before outcome: WorkoutOutcomePayload) -> [Skill: Int] {
        Skill.allCases.reduce(into: [:]) { $0[$1] = outcome.bestBefore($1) }
    }

    static func levelLine(_ row: WorkoutOutcomeSkillProgression) -> String {
        "Level \(row.levelBefore) → \(row.levelAfter)"
    }

    static func xpLine(_ row: WorkoutOutcomeSkillProgression, isForecast: Bool) -> String {
        isForecast
            ? "XP \(XPFormat.whole(row.totalXPBefore)) → \(XPFormat.whole(row.totalXPAfter))"
            : "Total XP \(XPFormat.whole(row.totalXPBefore)) → \(XPFormat.whole(row.totalXPAfter)) (\(XPFormat.signed(row.xpChange)))"
    }

    static func statsDate(_ correction: CorrectionOutcomePayload) -> String {
        "Stats as of " + correction.finalizedAt.formatted(date: .abbreviated, time: .shortened)
    }

    static func forecastDates(_ digest: DecayDigestOutcomePayload) -> [String] {
        ["Recorded " + digest.occurredAt.formatted(date: .abbreviated, time: .shortened),
         "Forecast for " + digest.forecastAt.formatted(date: .abbreviated, time: .shortened)]
    }

    static let noChanges = "Current Stats did not change."

    static func shownChanges(_ skills: [WorkoutOutcomeSkillProgression],
                             awardedSkills: Set<Skill>) -> [WorkoutOutcomeSkillProgression] {
        skills.filter { $0.isVisibleChange || awardedSkills.contains($0.skill) }
    }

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
    static func changesHeading(isForecast: Bool, forecastAt: Date?) -> String {
        guard isForecast else { return "RECORDED SKILL CHANGES" }
        return forecastAt.map { "NOW → \(DecayDigestContentV1.deadlineText($0).uppercased())" } ?? "NOW → SOON"
    }

    static func levelIncreases(in outcome: WorkoutOutcomePayload) -> [WorkoutOutcomeSkillProgression] {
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
        let boosted = Set(outcome.skillAwards.filter { $0.muscleMemoryBonusXP > 0 }.map(\.skill)), bests = Self.bests(before: outcome)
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
                            Text(Self.levelsGained(row, best: bests[row.skill]))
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

    /// Straight after the raised levels, never above them. It stays with the
    /// result; the feel of it comes once, where no banner gave it.
    @ViewBuilder
    func petCard(_ outcome: WorkoutOutcomePayload) -> some View {
        if !outcome.petWins.isEmpty {
            PetWinCard(pets: outcome.petWins, look: .result)
                .stoneSurface(IronroadStyle.well, border: IronroadStyle.phoneBronze, cornerRadius: isWide ? 6 : 5, seed: 9_480)
                .modifier(FeelsPetWin(isShown: displayedPhase >= 1) { inbox.celebratesPets(of: outcome.id) })
        }
    }

    private func finalFacts(_ outcome: WorkoutOutcomePayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(outcome.bonuses) { PhoneBonusWeekendReceiptLine(bonus: $0) }
            PhoneWhetstonePayments(workoutID: outcome.workoutID ?? outcome.sourceWorkoutID)
            if outcome.progression != nil || outcome.kinetics != nil {
                PhoneFoldSection(title: "WORKOUT DETAILS", isExpanded: $detailsExpanded, seed: 9_310,
                                 toggleIdentifier: "phone.outcome.details") {
                    if let progression = outcome.progression {
                        progressionFacts(progression.skills, awardedSkills: Set(outcome.skillAwards.map(\.skill)))
                    }
                    if let receipt = outcome.kinetics {
                        KineticsWalletView(wallet: receipt.walletAfter)
                        if receipt.eligibleUnits > 0 {
                            Button("Watch the forge again") { forgesAgain = true }
                                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                                .accessibilityIdentifier("phone.outcome.forge-again")
                        }
                    }
                }
            }
            Text(outcome.workoutTitle)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(IronroadStyle.header)
            Text(outcome.occurredAt.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 12)).foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
    }

    private func progressionFacts(_ skills: [WorkoutOutcomeSkillProgression],
                                  awardedSkills: Set<Skill>, isForecast: Bool = false,
                                  forecastAt: Date? = nil) -> some View {
        let rows = Self.shownChanges(skills, awardedSkills: awardedSkills)
        return VStack(alignment: .leading, spacing: 10) {
            Text(Self.changesHeading(isForecast: isForecast, forecastAt: forecastAt))
                .font(.system(size: 10, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(IronroadStyle.header)
            if rows.isEmpty {
                Text(Self.noChanges)
                    .font(.system(size: 13))
                    .foregroundStyle(IronroadStyle.muted)
            }
            ForEach(rows, id: \.skill) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.skill.displayName).fontWeight(.semibold)
                        Spacer()
                        Text(Self.levelLine(row))
                            .foregroundStyle(row.levelChange < 0 ? IronroadStyle.decayText : IronroadStyle.cream)
                    }
                    Text(Self.xpLine(row, isForecast: isForecast))
                        .font(.system(size: 12))
                        .foregroundStyle(IronroadStyle.muted)
                }
                .font(.system(size: 13))
                .foregroundStyle(IronroadStyle.cream)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
