import IronroadCore
import SwiftUI

/// The workout result on iPad: one panel over the gate, as wide as its contents
/// are worth, with the drop beside the skills from the start.
extension PhoneWorkoutOutcomeScreen {
    @ViewBuilder
    var padContent: some View {
        GeometryReader { proxy in
            Group {
                switch detail {
                case .canonical(let outcome): padResult(outcome, window: proxy.size)
                case .forgeAgain: EmptyView()
                case .correction(let correction):
                    padChanges(.correction(correction), window: proxy.size, facts: PadSkillChanges(
                        rows: Self.shownChanges(correction.skills, awardedSkills: []),
                        after: [Self.statsDate(correction)]))
                case .decayDigest(let digest):
                    PadHomeFading(digest: digest, act: { padPerform(.decayDigest(digest)) },
                                  next: inbox.items.first { $0.id != digest.id }.map { next in { inbox.open(next) } },
                                  close: { dismiss() })
                case .connectionRequired(_, let envelope), .unavailable(_, let envelope):
                    padFallback(envelope)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: A workout's result

    private func padResult(_ outcome: WorkoutOutcomePayload, window: CGSize) -> some View {
        let raised = Self.levelIncreases(in: outcome)
        let isRaised = outcome.presentation.category == .levelUp
        let reveal = rewardReveal(for: outcome)
        let facts = PadSkillChanges(
            rows: Self.shownChanges(outcome.progression?.skills ?? [], awardedSkills: Set(outcome.skillAwards.map(\.skill))),
            showsRows: outcome.progression != nil, wallet: outcome.kinetics?.walletAfter)
        let hasFacts = outcome.progression != nil || outcome.kinetics != nil || !outcome.bonuses.isEmpty || saved(by: outcome) != nil
        return PadResultPanel(
            window: window, isQuiet: raised.isEmpty, hasDrop: reveal != nil, hasFacts: hasFacts,
            close: { dismiss() }, skip: canSkipReveal ? { skipReveal() } : nil,
            main: { width in
                if !isRaised { padHeader(.outcome(outcome)) }
                if !raised.isEmpty {
                    PadLevelCards(rows: raised, width: width,
                                  boosted: Set(outcome.skillAwards.filter { $0.muscleMemoryBonusXP > 0 }.map(\.skill)), bests: Self.bests(before: outcome))
                        .layoutPriority(-1)
                        .padArrives(displayedPhase >= 1)
                }
                BrokenGearPanel(items: outcome.brokenGear, picture: 96, size: 28).padArrives(displayedPhase >= 1)
                petCard(outcome).padArrives(displayedPhase >= 1)
                savedPanel(outcome).padArrives(displayedPhase >= 1)
                if !outcome.skillAwards.isEmpty {
                    PadSkillXP(title: Self.xpHeading(outcome), awards: outcome.skillAwards, width: width)
                        .padArrives(displayedPhase >= 2)
                }
            },
            drop: {
                if let reveal {
                    PadDrop(reveal: reveal, canOpen: openSealedReward != nil, open: { openReward(of: outcome) },
                            newItemIDs: rewardOpening(for: outcome)?.newItemIDs ?? [],
                            opening: rewardOpening(for: outcome),
                            takeAll: openSealedReward != nil ? { dismiss() } : nil)
                        .id(outcome.id)
                }
            },
            facts: { width in
                VStack(alignment: .leading, spacing: 18) {
                    if let payload = saved(by: outcome) { StillFadingCard(payload: payload) }
                    PadDetails(title: "WORKOUT DETAILS", bonuses: outcome.bonuses, workoutID: outcome.workoutID ?? outcome.sourceWorkoutID,
                              facts: facts, width: width)
                }
                .padArrives(displayedPhase >= 3)
            },
            footer: {
                padActions(.outcome(outcome), title: outcome.workoutTitle,
                           date: outcome.occurredAt.formatted(date: .abbreviated, time: .shortened),
                           takesKeys: reveal == nil && displayedPhase >= 3)
                    .padArrives(displayedPhase >= 3)
            })
        // Until the button has come, its keys bring the rest of the page, as Skip does.
        .padMainKeys(reveal == nil && canSkipReveal) { skipReveal() }
        // Everyday items need less room than the chest they were found in.
        .animation(.easeOut(duration: 0.3), value: reveal.map(PadDrop.isEveryday))
        .animation(.easeOut(duration: 0.3), value: outcome.id)
    }

    /// A stats update: what happened, and what it changed.
    private func padChanges(_ item: ProgressionInboxItem, window: CGSize, facts: PadSkillChanges) -> some View {
        // One column, as wide as its lines are worth: there is nothing to stand beside them.
        PadResultPanel(window: window, isQuiet: true, isOneColumn: true, hasDrop: false, hasFacts: true,
                       close: { dismiss() }, skip: nil,
                       main: { _ in padHeader(item) },
                       drop: { EmptyView() },
                       facts: { width in PadDetails(title: nil, bonuses: [], facts: facts, width: width) },
                       footer: { padActions(item, title: nil, date: nil, takesKeys: true) })
            .containerIdentifier("pad.outcome.changes")
    }

    private func padHeader(_ item: ProgressionInboxItem) -> some View {
        let category = item.presentation.category
        return HStack(spacing: 20) {
            PhoneOutcomeIcon(token: item.presentation.iconToken)
                .frame(width: 80, height: 80)
                .frame(width: 112, height: 112)
                .background(IronroadStyle.inset, in: Circle())
                .overlay {
                    Circle().stroke(category == .levelUp ? IronroadStyle.levelUp : IronroadStyle.phoneBronze, lineWidth: 2)
                }
            VStack(alignment: .leading, spacing: 10) {
                Text(item.presentation.title)
                    .font(IronroadStyle.gameFont(size: 28))
                    .foregroundStyle(category == .correction ? IronroadStyle.cream : IronroadStyle.figure)
                    .minimumScaleFactor(0.68)
                Text(words(for: item).body)
                    .font(IronroadStyle.gameFont(size: PadPanes.Size.body))
                    .foregroundStyle(IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 7, seed: 9_100, shadow: true)
    }

    private func padActions(_ item: ProgressionInboxItem, title: String?, date: String?, takesKeys: Bool) -> some View {
        let buttons = HStack(spacing: 12) {
            Button(words(for: item).actionTitle) { padPerform(item) }
                .buttonStyle(PadMomentButtonStyle())
                .accessibilityIdentifier("phone.outcome.action")
            if let next = inbox.items.first(where: { $0.id != item.id }) {
                Button("Next") { inbox.open(next) }
                    .buttonStyle(PadMomentButtonStyle(look: .quiet))
                    .accessibilityIdentifier("phone.outcome.next")
            }
        }
        .fixedSize()
        let name = VStack(alignment: .leading, spacing: 5) {
            if let title {
                Text(title).font(IronroadStyle.gameFont(size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1)
            }
            if let date {
                Text(date).font(IronroadStyle.gameFont(size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
                    .lineLimit(1)
            }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                name.fixedSize()
                Spacer(minLength: 0)
                buttons
            }
            VStack(alignment: .leading, spacing: 10) {
                name
                buttons.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padMainKeys(takesKeys) { padPerform(item) }
    }

    /// The stored action. One that only leads to the drop has nowhere to go
    /// while the chest is standing beside it, so it opens the chest.
    private func padPerform(_ item: ProgressionInboxItem) {
        if case .outcome(let outcome) = item, openSealedReward != nil, leadsToRewardScreen(item),
           item.presentation.actionIdentifier == .openLoot {
            openReward(of: outcome)
            return
        }
        performStoredAction(item)
        dismiss()
    }

    // MARK: No result to show

    @ViewBuilder
    private func padFallback(_ envelope: CachedNotificationEnvelope?) -> some View {
        PadMomentPanel(close: { dismiss() }, trailing: { EmptyView() }) {
            VStack(spacing: 16) {
                PhoneOutcomeFallbackIcon(envelope: envelope)
                    .frame(width: 96, height: 96)
                if let envelope {
                    Text(envelope.title)
                        .font(IronroadStyle.gameFont(size: 28)).foregroundStyle(IronroadStyle.figure)
                    Text(envelope.body)
                        .font(IronroadStyle.gameFont(size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.cream)
                }
                if let words = fallbackWords {
                    Text(words.heading)
                        .font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.levelUp)
                        .padding(.top, 6)
                    Text(words.detail)
                        .font(IronroadStyle.gameFont(size: PadPanes.Size.small)).foregroundStyle(IronroadStyle.muted)
                }
                Button("Open \(historyActionLabel)") {
                    openAdventureLog()
                    dismiss()
                }
                .buttonStyle(PadMomentButtonStyle(height: 50))
                .padding(.top, 10)
                .accessibilityIdentifier("pad.outcome.open-log")
                .padMainKeys {
                    openAdventureLog()
                    dismiss()
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
        .frame(width: 560)
    }
}

private extension View {
    /// A part of a quiet result that has not arrived yet keeps its place, so
    /// that the panel does not grow while it is being read.
    func padArrives(_ hasArrived: Bool) -> some View {
        opacity(hasArrived ? 1 : 0).allowsHitTesting(hasArrived)
    }
}

// MARK: - The panel

/// Sets the parts of a result side by side, or one above the other when the
/// iPad is upright. They are the same views either way, so a turn moves them
/// and restarts none of them.
private struct PadResultPanel<Main: View, Drop: View, Facts: View, Footer: View>: View {
    let window: CGSize
    let isQuiet: Bool
    var isOneColumn = false
    let hasDrop: Bool
    let hasFacts: Bool
    let close: () -> Void
    let skip: (() -> Void)?
    @ViewBuilder let main: (CGFloat) -> Main
    @ViewBuilder let drop: () -> Drop
    @ViewBuilder let facts: (CGFloat) -> Facts
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        let sideBySide = !isOneColumn && WorkoutResultLayout.isSideBySide(window: window)
        let width = min(isOneColumn ? 820 : .infinity,
                        WorkoutResultLayout.panelWidth(window: window.width, isQuiet: isQuiet))
        let content = width - 2 * WorkoutResultLayout.inset
        let available = window.height - 2 * WorkoutResultLayout.leastMargin(windowHeight: window.height)
            - WorkoutResultLayout.headerHeight - WorkoutResultLayout.bottomInset
        let factsInMain = WorkoutResultLayout.detailsInMain(sideBySide: sideBySide, hasDrop: hasDrop)
        let mainWidth = WorkoutResultLayout.mainWidth(content: content, sideBySide: sideBySide)
        let sideWidth = sideBySide ? WorkoutResultLayout.sideWidth(content: content)
            : WorkoutResultLayout.halfWidth(content: content)
        PadMomentPanel(close: close) {
            if let skip {
                Button("Skip", action: skip)
                    .buttonStyle(PadMomentButtonStyle(look: .quiet, width: 104))
                    .accessibilityIdentifier("phone.outcome.skip")
            }
        } content: {
            PadResultArrangement(sideBySide: sideBySide, available: available) {
                ScrollView {
                    OfferedHeight(height: mainHeight(available, sideBySide: sideBySide)) {
                        VStack(alignment: .leading, spacing: 18) {
                            main(mainWidth)
                            if hasFacts, factsInMain { facts(mainWidth) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .layoutValue(key: PadResultRole.self, value: .main)
                .containerIdentifier("pad.outcome.main")

                if hasDrop {
                    drop().layoutValue(key: PadResultRole.self, value: .drop)
                }
                if hasFacts, !factsInMain {
                    ScrollView { facts(sideWidth) }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.hidden)
                        .layoutValue(key: PadResultRole.self, value: .side)
                }
                footer().layoutValue(key: PadResultRole.self, value: .footer)
            }
        }
        .frame(width: width)
    }

    /// What the wide column may fill before it scrolls. Its level cards take up
    /// whatever its other parts leave of this.
    private func mainHeight(_ available: CGFloat, sideBySide: Bool) -> CGFloat {
        if sideBySide { return available }
        // The level cards give way before the chest does.
        return hasDrop ? available - WorkoutResultLayout.tallestBottomRow - WorkoutResultLayout.columnGap : available - 70
    }
}

private struct PadResultRole: LayoutValueKey {
    enum Role { case main, drop, side, footer }
    static let defaultValue = Role.main
}

private struct PadResultArrangement: Layout {
    let sideBySide: Bool
    let available: CGFloat

    private func layout(width: CGFloat, subviews: Subviews) -> WorkoutResultLayout {
        let mainWidth = WorkoutResultLayout.mainWidth(content: width, sideBySide: sideBySide)
        let hasDrop = subviews.contains { $0[PadResultRole.self] == .drop }
        let sideWidth = sideBySide ? WorkoutResultLayout.sideWidth(content: width)
            : hasDrop ? WorkoutResultLayout.halfWidth(content: width) : width
        func height(_ role: PadResultRole.Role, width: CGFloat) -> CGFloat? {
            subviews.first { $0[PadResultRole.self] == role }?
                .sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        return .make(width: width, available: available, sideBySide: sideBySide,
                     parts: .init(main: height(.main, width: mainWidth) ?? 0, drop: height(.drop, width: sideWidth),
                                  side: height(.side, width: sideWidth), footer: height(.footer, width: sideWidth) ?? 0))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        return CGSize(width: width, height: layout(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = layout(width: bounds.width, subviews: subviews)
        for subview in subviews {
            let frame: CGRect? = switch subview[PadResultRole.self] {
            case .main: layout.main
            case .drop: layout.drop
            case .side: layout.side
            case .footer: layout.footer
            }
            guard let frame else { continue }
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }
}
