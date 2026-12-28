import IronroadCore
import SwiftUI

extension View {
    /// A card in the skill's own column on iPad, or the iPhone's stone.
    @ViewBuilder
    func skillsCard(isPad: Bool, border: Color, cornerRadius: CGFloat, seed: UInt64) -> some View {
        if isPad {
            padSkillsCard()
        } else {
            stoneSurface(IronroadStyle.phoneRail, border: border, cornerRadius: cornerRadius, seed: seed)
        }
    }

    func padSkillsCard() -> some View {
        background(RoundedRectangle(cornerRadius: 7).fill(IronroadStyle.phoneRail.opacity(0.93)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.black.opacity(0.28), lineWidth: 1)
                .allowsHitTesting(false))
    }

    /// A panel in stone on iPhone. It is flat on iPad, where the column it
    /// stands in has an outline of its own.
    func skillsPanel(_ fill: Color, border: Color, cornerRadius: CGFloat, seed: UInt64,
                     padFill: Color = IronroadStyle.inset.opacity(0.35),
                     padBorder: Color = IronroadStyle.muted.opacity(0.28)) -> some View {
        modifier(SkillsPanel(fill: fill, border: border, cornerRadius: cornerRadius, seed: seed,
                             padFill: padFill, padBorder: padBorder))
    }

    /// The flat row an iPad's lists are made of.
    func padSkillsRow(isChosen: Bool = false) -> some View {
        background(RoundedRectangle(cornerRadius: 6).fill(IronroadStyle.inset.opacity(isChosen ? 0.72 : 0.35)))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(IronroadStyle.muted.opacity(isChosen ? 0 : 0.28), lineWidth: 1).allowsHitTesting(false)
            }
            .padChosen(isChosen, cornerRadius: 6)
    }

    /// Tells the page which row to join to the record.
    func padSkillsJoin(_ isChosen: Bool) -> some View {
        anchorPreference(key: PadSkillsJoin.self, value: .bounds) { isChosen ? PadSkillsJoin.Row(row: $0) : nil }
    }
}

private struct SkillsPanel: ViewModifier {
    let fill: Color
    let border: Color
    let cornerRadius: CGFloat
    let seed: UInt64
    let padFill: Color
    let padBorder: Color
    @Environment(\.shellLayout) private var shellLayout

    @ViewBuilder
    func body(content: Content) -> some View {
        if shellLayout.style == .pad {
            content
                .background(RoundedRectangle(cornerRadius: 6).fill(padFill))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(padBorder, lineWidth: 1).allowsHitTesting(false))
        } else {
            content.stoneSurface(fill, border: border, cornerRadius: cornerRadius, seed: seed)
        }
    }
}

struct PadSkillsQuietButtonLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(IronroadStyle.gameFont(size: PadPanes.Size.button))
            .foregroundStyle(IronroadStyle.cream)
            .frame(maxWidth: PadPanes.buttonWidth, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color(red: 0.231, green: 0.227, blue: 0.192)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.phoneBronze.opacity(0.8), lineWidth: 1))
            .contentShape(Rectangle())
            .frame(maxWidth: .infinity)
    }
}

/// An exercise's picture in the bronze frame its lists use, or `other` where
/// none is drawn.
struct PadSkillsPicture<Other: View>: View {
    let templateIDs: [String]
    let size: CGFloat
    @ViewBuilder let other: () -> Other

    var body: some View {
        Group {
            if let picture = templateIDs.lazy.compactMap({ ExercisePicture.assetName(templateID: $0) }).first {
                ExercisePictureImage(assetName: picture)
            } else { other() }
        }
        .frame(width: size, height: size)
        .background(Color(red: 0.078, green: 0.067, blue: 0.035))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(IronroadStyle.phoneBronze.opacity(0.8), lineWidth: 1))
    }
}

/// One skill: its level, its standing, twelve weeks of training and its lifts.
/// The way to its XP history stays at the foot while the rest scrolls.
struct PadSkillsColumn: View {
    let snapshot: SkillSnapshot
    let layout: SkillsPageLayout
    let place: SkillsPlace
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var decayPause: PhoneDecayPauseStore
    @ObservedObject var ledger: PhoneSkillLedgerViewModel
    @ObservedObject var lifts: PhoneSkillLiftsViewModel
    /// What stands beside this column, or nil where the record opens over it.
    let chosen: SkillsOpen.Record?
    let show: (SkillsOpen.Record) -> Void
    let award: Binding<SkillsRoute?>
    let refresh: @MainActor () async -> Void

    private var skill: Skill { snapshot.skill }
    private var isAlone: Bool { chosen == nil }
    /// The iPhone's page keeps this skill's history on it, and so does the one column.
    private var holdsHistory: Bool { isAlone && !skill.isLifting }
    private var side: CGFloat { layout.room == .roomy ? 16 : 11 }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: layout.cardGap) {
                        PadSkillHero(snapshot: snapshot, layout: layout)
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            PhoneSkillStanding(snapshot: snapshot, ledger: ledger.payload,
                                isPaused: decayPause.presentation(at: context.date).isClosed, now: context.date)
                        }
                        PhoneWhetstoneAtWork(skill: skill)
                        boosts
                        PhoneSkillTrainingHistory(
                            weeklyXP: ledger.payload?.weeklyXP, chosenWeek: week,
                            padHeight: layout.chartHeight, isReading: ledger.payload == nil && ledger.errorMessage == nil)
                            // It takes whatever room the other cards leave.
                            .layoutPriority(1)
                        if skill.isLifting { liftsCard }
                        if holdsHistory {
                            PhoneSkillXPLedgerScreen(snapshot: snapshot, settings: settings, viewModel: ledger,
                                place: place, padPicture: layout.historyPicture, award: award).listWithHeading
                        }
                    }
                    .frame(minHeight: proxy.size.height, alignment: .top)
                }
                .contentMargins(.bottom, 0, for: .scrollContent)
                .scrollIndicators(.hidden)
                .refreshable { await refresh() }
            }
            .transformAnchorPreference(key: PadSkillsJoin.self, value: .bounds) { $0?.list = $1 }
            if !holdsHistory { foot }
        }
        .containerIdentifier("pad.skills.\(skill.rawValue).detail")
    }

    private var week: Binding<Date?> { Binding(get: { place.week }, set: { place.week = $0 }) }

    @ViewBuilder
    private var boosts: some View {
        if let effects = ledger.payload?.activeEffects, !effects.isEmpty {
            PhoneSkillActiveEffectsPanel(skill: skill, effects: effects, isLoading: false, errorMessage: nil,
                                         retry: { Task { await ledger.refresh() } })
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("phone.skill.\(skill.rawValue).active-effects")
        }
    }

    // MARK: - Lifts

    /// Its lower half is `foot`, so its own lower corners are square.
    private var liftsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(LiftRecordCopy.listHeading(skill.displayName))
                    .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                if let payload = lifts.payload {
                    IronroadStyle.numberText(LiftRecordCopy.liftsSummary(payload.tried), size: 15).tracking(0.5).foregroundStyle(IronroadStyle.header)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let payload = lifts.payload {
                if let status = LiftRecordCopy.historyStatus(payload.history) { note(status) }
                let rows = SkillLiftsPresentation.rows(payload), logged = SkillLiftsPresentation.loggedLifts(payload)
                if rows.isEmpty { note(LiftRecordCopy.noneLogged) }
                ForEach(Array(zip(rows, logged)), id: \.0.id) { row, lift in liftRow(row, lift: lift) }
            } else if let message = lifts.errorMessage, !lifts.isLoading {
                Text(LiftRecordCopy.unavailableTitle)
                    .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.lagging)
                note(message)
                Button { Task { await lifts.refresh() } } label: { PadSkillsQuietButtonLabel(title: "TRY AGAIN") }
                    .buttonStyle(.plain).padHover()
            } else {
                HStack(spacing: 9) {
                    ProgressView().controlSize(.small).tint(IronroadStyle.figure)
                    note(LiftRecordCopy.loading)
                }
                .padding(.vertical, 8)
            }
        }
        .padding([.horizontal, .top], side)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7)
            .fill(IronroadStyle.phoneRail.opacity(0.93)))
        .containerIdentifier("phone.skill.\(skill.rawValue).lifts")
    }

    private func note(_ text: String) -> some View {
        Text(text).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func liftRow(_ row: SkillLiftRow, lift: LiftRecordPayload) -> some View {
        let isChosen = chosen?.key == SkillsOpen.Record.lift(lift).key
        return Button { show(.lift(lift)) } label: {
            HStack(spacing: layout.room == .tight ? 8 : 12) {
                PadSkillsPicture(templateIDs: row.pictureTemplateIDs, size: layout.liftPicture) {
                    SkillIcon(skill: skill).padding(4).opacity(0.5)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.name).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                        .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                    if let best = row.bestText {
                        IronroadStyle.numberText(best, size: 16).foregroundStyle(IronroadStyle.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    IronroadStyle.numberText(row.countText, size: 22).foregroundStyle(IronroadStyle.figure).lineLimit(1)
                    Text(row.countCaption.uppercased())
                        .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.header).lineLimit(1)
                }
            }
            .padding(.horizontal, layout.room == .tight ? 8 : 10).padding(.vertical, layout.room == .roomy ? 8 : 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .fixedSize(horizontal: false, vertical: true)
            .padSkillsRow(isChosen: isChosen)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 6)
        .padSkillsJoin(isChosen)
        .accessibilityIdentifier("pad.skills.lift.\(row.id.replacingOccurrences(of: " ", with: "-"))")
    }

    // MARK: - The way to the history

    private var foot: some View {
        let isChosen = chosen?.key == SkillsOpen.Record.xpHistory.key
        let top: CGFloat = skill.isLifting ? 0 : 7
        return Button { show(.xpHistory) } label: {
            HStack {
                Text(LiftRecordCopy.xpHistoryRow)
                    .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                Spacer(minLength: 8)
                if !isChosen { PhoneLinkChevron().foregroundStyle(IronroadStyle.cream) }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padSkillsRow(isChosen: isChosen)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 6)
        .padSkillsJoin(isChosen)
        .accessibilityIdentifier("pad.skills.xp-history")
        .padding(.horizontal, side)
        .padding(.top, skill.isLifting ? 0 : side)
        .padding(.bottom, side)
        .background(UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: 7,
                                           bottomTrailingRadius: 7, topTrailingRadius: top)
            .fill(IronroadStyle.phoneRail.opacity(0.93)))
        .padding(.top, skill.isLifting ? 0 : layout.cardGap)
    }
}

/// The skill's picture, name and level, and how far the next one is.
private struct PadSkillHero: View {
    let snapshot: SkillSnapshot
    let layout: SkillsPageLayout

    private var stone: CGFloat { layout.stacksHero ? 60 : layout.room == .roomy ? 88 : layout.room == .middle ? 74 : 64 }
    private var icon: CGFloat { layout.stacksHero ? 52 : layout.room == .roomy ? 72 : layout.room == .middle ? 60 : 56 }
    private var side: CGFloat { layout.room == .roomy ? 16 : layout.room == .middle ? 11 : 9 }

    var body: some View {
        Group {
            if layout.stacksHero {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        picture
                        VStack(alignment: .leading, spacing: 5) { name; caption }
                        Spacer(minLength: 0)
                        level
                    }
                    progress
                }
            } else {
                HStack(spacing: 14) {
                    picture
                    VStack(alignment: .leading, spacing: 5) {
                        name
                        caption
                        HStack(spacing: 14) { level; progress }
                    }
                }
            }
        }
        .padding(side)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padSkillsCard()
        .accessibilityIdentifier("phone.skill.\(snapshot.skill.rawValue).hero")
    }

    private var picture: some View {
        SkillIcon(skill: snapshot.skill)
            .frame(width: icon, height: icon)
            .frame(width: stone, height: stone)
            .skillGround(snapshot, resting: SkillStoneSquare(skill: snapshot.skill, cornerCut: 6))
    }

    private var name: some View {
        Text(snapshot.skill.displayName.uppercased())
            .font(IronroadStyle.gameFont(size: layout.room == .roomy ? PadPanes.Size.cardTitle : 22))
            .foregroundStyle(IronroadStyle.figure).shadow(color: .black, radius: 0, x: 1, y: 1)
            .lineLimit(1).minimumScaleFactor(0.7)
    }

    private var caption: some View {
        Text(snapshot.levelCaption)
            .font(IronroadStyle.gameFont(size: 15)).tracking(1).foregroundStyle(IronroadStyle.header).lineLimit(1)
    }

    private var level: some View {
        let size: CGFloat = layout.stacksHero ? 26 : layout.room == .roomy ? 28 : layout.room == .middle ? 24 : 22
        return StackedLevel(current: snapshot.displayedCurrentLevel, base: snapshot.displayedBaseLevel, size: size,
                            currentColourOverride: snapshot.belowPeakColour)
            .frame(width: size * 2.2, height: size * 1.7)
    }

    @ViewBuilder
    private var progress: some View {
        if let nextLevel = snapshot.nextLevelText {
            VStack(alignment: .leading, spacing: 7) {
                SkillProgressBar(progress: snapshot.progress, isDecaying: snapshot.isDecaying, height: 6, showsTrack: true)
                IronroadStyle.numberText(nextLevel, size: 15)
                    .foregroundStyle(IronroadStyle.header).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
