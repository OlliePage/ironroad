import IronroadCore
import SwiftUI

struct PhoneLampRitualScreen: View {
    let grade: LampGrade
    let held: Int
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var book: PhoneLampSpendBook
    let bagReadStartedAt: Date?
    let onSpent: @MainActor () async -> Void
    @Bindable var session: LampRitualSession
    /// Leaves the ritual where it is drawn inside a page. Without one it is a cover, and dismisses itself.
    var close: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var smallCelebration = SmallCelebrationPresentation()
    @State private var holdProgress = 0.0

    private var phase: LampRitualPhase {
        get { session.phase }
        nonmutating set { session.phase = newValue }
    }
    private var quantity: Int {
        get { session.quantity }
        nonmutating set { session.quantity = newValue }
    }
    private var showsMore: Bool {
        get { session.showsMore }
        nonmutating set { session.showsMore = newValue }
    }
    private var levelsNeededSince: Date {
        get { session.levelsNeededSince }
        nonmutating set { session.levelsNeededSince = newValue }
    }
    private var spendSettledAt: Date {
        get { session.spendSettledAt }
        nonmutating set { session.spendSettledAt = newValue }
    }
    private var revealBar: LampRitualBar? {
        get { session.revealBar }
        nonmutating set { session.revealBar = newValue }
    }

    private func leave() {
        if let close { close() } else { dismiss() }
    }

    private var totals: [Skill: Double] {
        Dictionary(uniqueKeysWithValues: skills.snapshots.map { ($0.skill, $0.totalXP) })
    }
    private var levelsAreLive: Bool {
        LampSpendPresentation.levelsAreLive(lastReadStartedAt: skills.lastSuccessfulReadStartedAt, neededSince: levelsNeededSince)
    }
    private var stockFresh: Bool { (bagReadStartedAt ?? .distantPast) >= spendSettledAt }
    private var options: [LampSpendPresentation.SkillOption] {
        guard levelsAreLive else { return [] }
        return LampSpendPresentation.options(grade: grade, quantity: quantity, totalXPBySkill: totals)
    }
    private func bar(_ option: LampSpendPresentation.SkillOption) -> LampRitualBar {
        LampRitualBar.preview(totalXP: totals[option.skill] ?? 0, outcome: option.preview)
    }
    private var selectedSkill: Skill? {
        if case .selected(let skill) = phase { return skill }
        return nil
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                PhoneLampRitualStoneBackdrop(safeTop: proxy.safeAreaInsets.top)
                content(railClearance: railClearance(proxy), safeTop: proxy.safeAreaInsets.top, safeBottom: proxy.safeAreaInsets.bottom)
            }
            .overlay(alignment: .top) {
                // Absent during the reveal; it fades back in with the result's words rather than popping.
                ZStack {
                    if phase.revealOutcome == nil {
                        header.transition(.asymmetric(insertion: .opacity, removal: .identity))
                    }
                }
                .animation(.easeOut(duration: 0.4).delay(LampRitualStage.textDelay + 0.25), value: phase.revealOutcome == nil)
            }
            .overlay(alignment: .top) {
                if let notice = smallCelebration.current {
                    PhoneSmallCelebrationToast(notice: notice)
                        .padding(.horizontal, 25).padding(.top, 52)
                        .transition(.opacity)
                }
            }
        }
        .foregroundStyle(IronroadStyle.cream)
        .identifiedBackdrop("phone.lamp.ritual")
        #if DEBUG
        .overlay(alignment: .bottom) {
            if LampHoldGate.reviewFreezes > 0 { Text("Froze").accessibilityIdentifier("lamp.review.froze") }
        }
        #endif
        .onChange(of: held) { _, value in
            quantity = min(quantity, max(1, value))
            if value <= 3 { showsMore = false }
        }
        .onChange(of: phase) { _, phase in
            holdProgress = 0
            if case .result = phase {
                smallCelebration.presentLamp(phase: phase, confirmedOutcome: book.lastOutcome,
                    configurationVersion: settings.configurationVersion, isActive: scenePhase == .active)
            } else {
                smallCelebration.suspend()
            }
        }
        .onChange(of: settings.configurationVersion) { _, _ in smallCelebration.reset() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { smallCelebration.suspend() } }
        .task(id: smallCelebration.current?.id) {
            guard let id = smallCelebration.current?.id else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            smallCelebration.dismiss(id: id)
        }
        .onChange(of: quantity) { _, _ in holdProgress = 0 }
        .task {
            // Drawn afresh by a change of layout, it carries on, but the read
            // that went with the old screen may have been cut short.
            if session.hasBegun, levelsAreLive { return }
            if !session.hasBegun {
                session.hasBegun = true
                book.reload()
                phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                    isStorageBlocked: book.isStorageBlocked)
                levelsNeededSince = Date()
            }
            await skills.refresh()
        }
    }

    // How far the safe area's bottom reaches below the stone plate's bottom rail, plus a 4 pt
    // gap, so the chooser's last row fades out above the rail instead of crossing it.
    private func railClearance(_ proxy: GeometryProxy) -> CGFloat {
        let screenHeight = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
        let rail = PhoneLampRitualStoneBackdrop.bottomRailTop(screenHeight: screenHeight, safeTop: proxy.safeAreaInsets.top)
        return max(screenHeight - proxy.safeAreaInsets.bottom - rail + 4, 0)
    }

    @ViewBuilder private func content(railClearance: CGFloat, safeTop: CGFloat, safeBottom: CGFloat) -> some View {
        switch phase {
        case .choosing, .selected:
            chooser(railClearance: railClearance)
        // One reveal for both phases: it starts on the app's own payout the moment the hold
        // completes and carries on with the server's figures when they arrive.
        case .applying, .revealing:
            if let outcome = phase.revealOutcome {
                PhoneLampRitualReveal(outcome: outcome, grade: grade, bar: revealBar, safeTop: safeTop,
                                      isAwaitingServer: phase.isAwaitingServer) {
                    phase = LampRitualFlow.reduce(phase, .revealFinished)
                }
            }
        case .result(let outcome):
            PhoneLampRitualResult(
                outcome: outcome,
                grade: grade,
                revealBar: revealBar,
                safeTop: safeTop,
                safeBottom: safeBottom,
                railClearance: railClearance,
                freshBar: levelsAreLive ? totals[outcome.skill].map { LampRitualBar.preview(totalXP: $0, outcome: nil) } : nil,
                left: held > 0 ? held : nil,
                offersRubAnother: LampRitualFlow.offersRubAnother(left: held, stockFresh: stockFresh, levelsLive: levelsAreLive),
                rubAnother: {
                    quantity = 1
                    showsMore = false
                    phase = LampRitualFlow.reduce(phase, .rubAnother)
                    if options.first(where: { $0.skill == outcome.skill })?.isAvailable == true {
                        phase = LampRitualFlow.reduce(phase, .select(outcome.skill))
                    }
                },
                back: { leave() })
        case .failed(let failure):
            PhoneLampRitualFailureView(
                failure: failure, grade: grade, isWorking: book.isSpending, railClearance: railClearance,
                checkResult: {
                    Task {
                        guard await book.retry() else {
                            phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                                isStorageBlocked: book.isStorageBlocked)
                            return
                        }
                        if let outcome = book.lastOutcome {
                            // No preview exists for a checked earlier rub, so if it reveals (a reply
                            // that is not a duplicate) its card has no bar. Duplicates go straight
                            // to the result.
                            revealBar = nil
                            phase = LampRitualFlow.reduce(phase, .confirmed(outcome))
                        } else if let next = book.lastFailure {
                            phase = LampRitualFlow.reduce(phase, .failed(next))
                        }
                        await markSettledAndRefresh()
                    }
                },
                reloadRecovery: {
                    book.reload()
                    phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                        isStorageBlocked: book.isStorageBlocked)
                },
                tryAgain: { phase = LampRitualFlow.reduce(phase, .dismissFailure) })
        }
    }

    // Title top left and Done top right, centred on one line as in the render.
    private var header: some View {
        HStack(alignment: .center) {
            Text(LampSpendPresentation.lampName(grade)).font(IronroadStyle.gameFont(size: 21))
            Spacer()
            Button { leave() } label: {
                Text("Done").font(IronroadStyle.gameFont(size: 18)).frame(width: 67, height: 34)
                    .background(Capsule().fill(PhoneLampRitualPalette.doneFill))
                    .overlay(Capsule().stroke(PhoneLampRitualPalette.doneBorder, lineWidth: 0.7))
                    .padding(.vertical, 5).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Leaving mid-rub would hide the answer; the button returns once it settles.
            .accessibilityIdentifier("phone.lamp.ritual.done")
        }
        // The stone plate's painted top rail ends about 17 pt below the safe area, so the title
        // and Done start clear of it rather than on it.
        .padding(.leading, 25).padding(.trailing, 22).padding(.top, 24)
    }

    // Positions follow frames 2 and 3 of the render (402 x 874 pt, safe top 62): the lamp's
    // trimmed bounds start 91 pt below the safe area, the chips 31 pt under the lamp, and the
    // tiles scroll beneath a fixed hero. Choosing a skill drops the prompt title so its row
    // sits just under the chips with the drawer below.
    private func chooser(railClearance: CGFloat) -> some View {
        VStack(spacing: 0) {
            hero.padding(.top, 91)
            quantityChips.padding(.top, 31)
            if selectedSkill == nil {
                Text(LampRitualCopy.prompt).font(IronroadStyle.gameFont(size: 26)).padding(.top, 20)
                Text(LampRitualCopy.promptDetail(quantity: quantity)).font(.system(size: 13))
                    .foregroundStyle(IronroadStyle.muted).padding(.top, 8)
            }
            // One grid instance in both states, so it can scroll the chosen row into place.
            grid(railClearance: railClearance).padding(.top, selectedSkill == nil ? 18 : 38)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            if let skill = selectedSkill, let option = options.first(where: { $0.skill == skill }) {
                PhoneLampRitualDrawer(option: option, bar: bar(option), grade: grade, quantity: quantity, onSubmit: {
                    submit(option)
                }, onProgress: { holdProgress = $0 }, onClose: { phase = LampRitualFlow.reduce(phase, .deselect) })
                .padding(.horizontal, 19)
                .padding(.bottom, railClearance)
                // It ends above the home bar, so it slides out of sight only by fading too.
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.22), value: selectedSkill)
    }

    private var hero: some View { PhoneLampRitualHero(grade: grade, holdProgress: holdProgress) }

    private var quantityChips: some View {
        HStack(spacing: 9) {
            ForEach(LampRitualQuantity.chips(held: held), id: \.self) { count in
                chip("×\(count)", selected: quantity == count && !showsMore) { quantity = count; showsMore = false }
                    .accessibilityIdentifier("phone.lamp.ritual.quantity.\(count)")
            }
            if LampRitualQuantity.offersMore(held: held), let range = LampSpendPresentation.quantityRange(held: held) {
                if showsMore {
                    Stepper(value: $session.quantity, in: 4...range.upperBound) {
                        Text("×\(quantity)").font(IronroadStyle.gameFont(size: 21)).monospacedDigit()
                    }
                    .frame(maxWidth: 170)
                } else {
                    chip(LampRitualCopy.more, selected: false) { quantity = 4; showsMore = true }
                        .accessibilityIdentifier("phone.lamp.ritual.quantity.more")
                }
            }
        }
        .frame(height: 33)
    }

    // Frame 2's pills: 48 x 33, gold when chosen, dark and outlined otherwise.
    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(IronroadStyle.gameFont(size: 21)).padding(.horizontal, 10)
                .frame(minWidth: 48, minHeight: 33)
                .foregroundStyle(selected ? PhoneLampRitualPalette.chipSelectedText : IronroadStyle.muted)
                .background(Capsule().fill(selected ? PhoneLampRitualPalette.chipSelectedFill : PhoneLampRitualPalette.chipFill))
                .overlay(Capsule().stroke(selected ? PhoneLampRitualPalette.chipSelectedBorder : PhoneLampRitualPalette.chipBorder))
                .padding(.vertical, 6).contentShape(Rectangle()).padding(.vertical, -6)
        }
        .buttonStyle(.plain)
    }

    /// All that shows of the grid once a skill is chosen.
    private static let chosenRowHeight = PhoneLampRitualTile.height + 12

    @ViewBuilder private func grid(railClearance: CGFloat) -> some View {
        if levelsAreLive {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
                        ForEach(options) { option in
                            PhoneLampRitualTile(option: option, bar: bar(option), isSelected: selectedSkill == option.skill,
                                                isDimmed: selectedSkill != nil && selectedSkill != option.skill) {
                                phase = LampRitualFlow.reduce(phase, .select(option.skill))
                            }
                            .id(option.skill)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 8)
                    .padding(.bottom, selectedSkill == nil ? 24 + railClearance : 420)
                }
                .scrollIndicators(.visible)
                .mask(alignment: .top) {
                    // Choosing, the last row fades into the dark as in frame 2. With a skill chosen
                    // only the chosen row shows above the drawer, as in frame 3.
                    if selectedSkill == nil {
                        VStack(spacing: 0) {
                            Rectangle()
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 43)
                            Color.clear.frame(height: railClearance)
                        }
                    } else {
                        VStack(spacing: 0) {
                            Rectangle().frame(height: Self.chosenRowHeight)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .overlay {
                    // A mask hides the other rows but does not stop a touch, and neither does the
                    // drawer's panel. Without this a touch beside its button chose a hidden skill.
                    if selectedSkill != nil {
                        Color.clear.contentShape(Rectangle()).padding(.top, Self.chosenRowHeight)
                            .ignoresSafeArea(edges: .bottom)
                    }
                }
                // The first time round too: Use another lamp comes back with the skill already chosen,
                // and then the page starts at its row instead of moving there.
                .onChange(of: selectedSkill, initial: true) { before, skill in
                    guard let skill else { return }
                    // Slightly below the top so the LEVEL UP plate above the tile stays in view.
                    withAnimation(before == skill ? nil : .easeOut(duration: 0.22)) {
                        reader.scrollTo(skill, anchor: UnitPoint(x: 0.5, y: 0.022))
                    }
                }
            }
        } else if skills.isLoading || skills.errorMessage == nil {
            ProgressView(LampSpendPresentation.levelsLoading).accessibilityIdentifier("phone.lamp.loading")
                .padding(.top, 24)
            Spacer()
        } else {
            VStack {
                Text(LampSpendPresentation.levelsUnavailable)
                Button { Task { await skills.refresh() } } label: {
                    Text(LampSpendPresentation.retryLevels).frame(minHeight: 44).contentShape(Rectangle())
                }
            }
            .padding(.top, 24)
            Spacer()
        }
    }

    private func submit(_ option: LampSpendPresentation.SkillOption) {
        guard let preview = option.preview else { return }
        let skill = option.skill
        let predicted = LampRitualOutcome(predicted: preview, skill: skill, grade: grade, quantity: quantity)
        let next = LampRitualFlow.reduce(phase, .holdCompleted(predicted))
        guard next != phase else { return }
        // The reveal card keeps the bar the drawer showed, taken now because the refresh after
        // the spend replaces the levels it was drawn from.
        revealBar = bar(option)
        phase = next
        Task {
            guard await book.spend(grade: grade, skill: skill, quantity: quantity) else {
                phase = LampRitualFlow.initialPhase(hasPendingRequest: book.pendingRequest != nil,
                                                    isStorageBlocked: book.isStorageBlocked)
                return
            }
            if let outcome = book.lastOutcome {
                phase = LampRitualFlow.reduce(phase, .confirmed(outcome))
            } else {
                phase = LampRitualFlow.reduce(phase, .failed(book.lastFailure ?? .unconfirmed))
            }
            await markSettledAndRefresh()
        }
    }

    // Both stamps move together with the phase change so "Rub another" is never offered on stock read before the spend.
    private func markSettledAndRefresh() async {
        let now = Date()
        levelsNeededSince = now
        spendSettledAt = now
        await onSpent()
    }
}

private extension LampRitualPhase {
    var revealOutcome: LampRitualOutcome? {
        switch self {
        case .applying(let outcome, _), .revealing(let outcome): outcome
        default: nil
        }
    }
    var isAwaitingServer: Bool { if case .applying(_, true) = self { return true }; return false }
}

/// The render's `lampHero`: two warm glows behind the trimmed lamp, both brightening while the
/// lamp is held, and the lamp tipping by up to 0.09 rad.
struct PhoneLampRitualHero: View {
    let grade: LampGrade
    var holdProgress = 0.0

    var body: some View {
        ZStack {
            PhoneLampRitualGlow(color: PhoneLampRitualPalette.heroGlow, radius: 153, strength: 0.28 + 0.26 * holdProgress)
                .offset(y: 4)
            PhoneLampRitualGlow(color: PhoneLampRitualPalette.heroFlameGlow, radius: 70, strength: 0.13 + 0.13 * holdProgress)
                .offset(x: -28, y: 2)
            if let name = ItemArtworkAsset.name(for: grade.itemID, imageExists: { UIImage(named: $0) != nil }) {
                ItemTrimmedArtwork(assetName: name)
                    .frame(width: 260, height: 162)
                    .brightness(0.15 * holdProgress)
                    .rotationEffect(.radians(-0.09 * holdProgress))
            } else {
                ItemArtwork(itemID: grade.itemID).frame(width: 260, height: 162)
            }
        }
        .frame(height: 162)
    }
}
