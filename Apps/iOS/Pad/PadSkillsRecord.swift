import IronroadCore
import SwiftUI

/// The skill's XP history, beside it from the start.
struct PadSkillsHistory: View {
    let snapshot: SkillSnapshot
    let layout: SkillsPageLayout
    let place: SkillsPlace
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var ledger: PhoneSkillLedgerViewModel
    let award: Binding<SkillsRoute?>
    let refresh: @MainActor () async -> Void

    private var list: PhoneSkillXPLedgerScreen {
        PhoneSkillXPLedgerScreen(snapshot: snapshot, settings: settings, viewModel: ledger, place: place,
                                 padPicture: layout.historyPicture, award: award)
    }
    private var hasRows: Bool { ledger.payload?.entries.isEmpty == false }

    var body: some View {
        VStack(spacing: 0) {
            title
            Rectangle().fill(IronroadStyle.muted.opacity(0.28)).frame(height: 1).padding(.vertical, 11)
            // It stands still while the rows run under it.
            if hasRows { list.heading.padding(.bottom, 9) }
            GeometryReader { proxy in
                ScrollView {
                    if hasRows {
                        LazyVStack(spacing: 8) { list.ledgerContent }
                    } else {
                        // One message, in the middle of the room the rows would have.
                        VStack(spacing: 8) { list.ledgerContent }
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                    }
                }
                .contentMargins(.bottom, 0, for: .scrollContent)
                .scrollIndicators(.hidden)
                .refreshable { await refresh() }
            }
        }
        .containerIdentifier("pad.skills.history")
    }

    @ViewBuilder
    private var title: some View {
        if layout.room == .roomy {
            VStack(spacing: 10) {
                HStack(spacing: 14) {
                    SkillIcon(skill: snapshot.skill).frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 5) {
                        name(size: 22, lines: 2).fixedSize(horizontal: false, vertical: true)
                        label("TRAINING HISTORY")
                    }
                    Spacer(minLength: 0)
                }
                HStack(alignment: .firstTextBaseline) {
                    total(size: 32)
                    Spacer(minLength: 8)
                    label("TOTAL XP")
                }
            }
        } else {
            HStack(spacing: 10) {
                SkillIcon(skill: snapshot.skill).frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    name(size: 20, lines: 1).minimumScaleFactor(0.75)
                    HStack(alignment: .firstTextBaseline) {
                        total(size: 22)
                        Spacer(minLength: 8)
                        label("TOTAL XP")
                    }
                }
            }
        }
    }

    private func name(size: CGFloat, lines: Int) -> some View {
        Text("\(snapshot.skill.displayName.uppercased()) XP HISTORY")
            .font(IronroadStyle.gameFont(size: size)).lineLimit(lines).foregroundStyle(IronroadStyle.figure)
    }

    private func total(size: CGFloat) -> some View {
        IronroadStyle.numberText(XPFormat.whole(snapshot.totalXP), size: size)
            .foregroundStyle(IronroadStyle.figure).lineLimit(1).minimumScaleFactor(0.7)
    }

    private func label(_ text: String) -> some View {
        IronroadStyle.numberText(text, size: 15).tracking(1).foregroundStyle(IronroadStyle.header).lineLimit(1)
    }
}

/// One award, in the iPhone row's own words. An iPad's column is no wider than
/// an iPhone, so it keeps the three short lines and gives them larger type.
struct PadSkillsHistoryRow: View {
    let words: PhoneSkillLedgerEntryRow
    let picture: CGFloat
    /// The award it opens stands under it.
    var isUnfolded = false
    /// Part of a workout, which it opens. It has no words of its own to say so.
    var opensWorkout = false

    private var entry: SkillLedgerEntryPayload { words.entry }

    var body: some View {
        HStack(spacing: picture > 32 ? 12 : 10) {
            marker
            VStack(alignment: .leading, spacing: 6) {
                if words.showsSetDisclosure {
                    headline
                    HStack(alignment: .bottom, spacing: 6) {
                        VStack(alignment: .leading, spacing: 6) { occasion; line(detail).minimumScaleFactor(0.85) }
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 4) { amount; status }.layoutPriority(1)
                    }
                } else {
                    // No column of its own for the way in, so the words may run
                    // the row's whole width.
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        headline
                        Spacer(minLength: 0)
                        amount.layoutPriority(1)
                    }
                    occasion
                    HStack(spacing: 6) {
                        line(detail, limit: 2).fixedSize(horizontal: false, vertical: true)
                        if opensWorkout, words.shownStatus == nil {
                            Spacer(minLength: 0)
                            PhoneLinkChevron().foregroundStyle(IronroadStyle.figure)
                        }
                    }
                    status.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, picture > 32 ? 12 : 9).padding(.vertical, picture > 32 ? 11 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padSkillsRow(isChosen: isUnfolded)
        .modifier(HoverWhereItOpens(opens: words.opensDetail || opensWorkout))
    }

    private var headline: some View {
        IronroadStyle.numberText(entry.headline(for: words.skill), size: 18)
            .foregroundStyle(IronroadStyle.cream).lineLimit(2).multilineTextAlignment(.leading)
    }

    private var amount: some View {
        IronroadStyle.numberText(words.signedAmountText, size: 22).foregroundStyle(words.entryColour).lineLimit(1)
    }

    /// The whole title where it fits beside the day, else the short one Energy
    /// uses, else a line each, as on iPhone.
    private var occasion: some View {
        let short = WorkoutDisplayTitle.make(words.entrySubtitle)
        return ViewThatFits(in: .horizontal) {
            line("\(words.entrySubtitle.uppercased())  |  \(words.dayText)")
            line("\(short.uppercased())  |  \(words.dayText)")
            VStack(alignment: .leading, spacing: 6) { line(short.uppercased()); line(words.dayText) }
        }
    }

    @ViewBuilder
    private var status: some View {
        if let status = words.shownStatus {
            HStack(spacing: 5) {
                Text(status).font(IronroadStyle.gameFont(size: 15)).lineLimit(1)
                if words.showsSetDisclosure { PhoneLinkChevron() }
                else if words.opensDetail { PhoneLinkChevron().rotationEffect(.degrees(isUnfolded ? -90 : 90)) }
                else if opensWorkout { PhoneLinkChevron() }
            }
            .foregroundStyle(words.statusColour)
        }
    }

    private var detail: String {
        // Training is what the list is of, so only the other kinds are named.
        words.awardKind == "earned" ? words.entryDetail : "\(words.kindLabel)  |  \(words.entryDetail)"
    }

    private func line(_ text: String, limit: Int = 1) -> some View {
        IronroadStyle.numberText(text, size: 15).foregroundStyle(IronroadStyle.header).lineLimit(limit)
    }

    private var marker: some View {
        PadSkillsPicture(templateIDs: entry.exerciseTemplateID.map { [$0] } ?? [], size: picture) {
            words.entryMarkerView.foregroundStyle(IronroadStyle.figure).padding(picture > 32 ? 8 : 0)
        }
    }
}

/// A mindful award's row, with the award unfolded under it.
struct PadSkillsAward: View {
    let entry: SkillLedgerEntryPayload
    let version: Int
    let words: PhoneSkillLedgerEntryRow
    let picture: CGFloat
    @ObservedObject var settings: ConnectionSettings
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Button(action: toggle) { PadSkillsHistoryRow(words: words, picture: picture, isUnfolded: isOpen) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.mindful.award.open")
            if isOpen {
                PhoneMindfulAwardDetailScreen(entry: entry, settings: settings, sourceConfigurationVersion: version,
                                              isUnderItsRow: true)
            }
        }
    }
}

private struct HoverWhereItOpens: ViewModifier {
    let opens: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if opens { content.padHover(cornerRadius: 6) } else { content }
    }
}

/// One lift's record, beside the lift. Its history is the last block, so the
/// whole column is one list.
struct PadSkillsLiftRecord: View {
    let lift: LiftRecordPayload
    let skill: Skill
    let layout: SkillsPageLayout
    @ObservedObject var history: PadLiftHistory
    let refresh: @MainActor () async -> Void

    var body: some View {
        VStack(spacing: 12) {
            title
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    counts
                    HStack(spacing: 10) {
                        fact(LiftRecordCopy.bestHeading, best, LiftRecordCopy.bestNote)
                        fact(LiftRecordCopy.volumeHeading, SkillLiftsPresentation.volume(lift.lifetimeVolumeKilograms),
                             LiftRecordCopy.volumeNote)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if !lift.milestones.isEmpty { milestones }
                    sessions
                }
            }
            .scrollIndicators(.hidden)
            .refreshable { await refresh() }
        }
        .containerIdentifier("phone.lift.\(lift.key).record")
        .task(id: lift.sessions) { await history.refresh() }
    }

    private var title: some View {
        HStack(spacing: 14) {
            PadSkillsPicture(templateIDs: lift.variants.sorted { $0.sessions > $1.sessions }.map(\.templateID), size: 64) {
                SkillIcon(skill: skill).padding(4)
            }
            VStack(alignment: .leading, spacing: 6) {
                IronroadStyle.numberText(lift.name.uppercased(), size: 22).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                label(lift.firstLoggedAt.map {
                    "\(skill.displayName.uppercased()) · " + LiftRecordCopy.since(date: SkillLiftsPresentation.date($0))
                } ?? skill.displayName.uppercased())
            }
            Spacer(minLength: 0)
        }
    }

    private var counts: some View {
        VStack(alignment: .leading, spacing: 10) {
            label(LiftRecordCopy.countHeading)
            HStack(spacing: 0) {
                count(lift.sessions, LiftRecordCopy.timesUnit.uppercased())
                upright
                count(lift.workingSets, LiftRecordCopy.setsLabel)
                upright
                count(lift.repetitions, LiftRecordCopy.repsLabel)
            }
            if let next = lift.nextMilestone {
                HStack(alignment: .firstTextBaseline) {
                    IronroadStyle.numberText(LiftRecordCopy.nextMilestone(name: lift.name, next), size: 16)
                        .foregroundStyle(IronroadStyle.cream).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    IronroadStyle.numberText(LiftRecordCopy.remaining(next), size: 15)
                        .foregroundStyle(IronroadStyle.muted).lineLimit(1)
                }
                GeometryReader { proxy in
                    Rectangle().fill(IronroadStyle.levelUp).frame(width: proxy.size.width * min(max(next.progress, 0), 1))
                }
                .frame(height: 6).background(IronroadStyle.inset)
            }
        }
        .padding(13)
        .padSkillsCard()
    }

    private var upright: some View {
        Rectangle().fill(IronroadStyle.muted.opacity(0.28)).frame(width: 1, height: 52)
    }

    private func count(_ value: Int, _ name: String) -> some View {
        VStack(spacing: 5) {
            IronroadStyle.numberText(SkillLiftsPresentation.count(value), size: 26)
                .foregroundStyle(IronroadStyle.figure).lineLimit(1).minimumScaleFactor(0.6)
            label(name)
        }
        .frame(maxWidth: .infinity)
    }

    private var best: String {
        lift.bestEstimatedOneRepMaxKilograms.map(SkillLiftsPresentation.kilograms) ?? LiftRecordCopy.bestBodyweight
    }

    private func fact(_ name: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            label(name)
            IronroadStyle.numberText(value, size: 22).foregroundStyle(IronroadStyle.figure).lineLimit(1).minimumScaleFactor(0.6)
            IronroadStyle.numberText(note, size: 15).foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padSkillsCard()
    }

    private var milestones: some View {
        VStack(alignment: .leading, spacing: 10) {
            label(LiftRecordCopy.milestonesHeading)
            ForEach(Array(lift.milestones.enumerated()), id: \.offset) { _, milestone in
                HStack(alignment: .firstTextBaseline) {
                    IronroadStyle.numberText(LiftRecordCopy.milestoneListLabel(name: lift.name, milestone), size: 18)
                        .foregroundStyle(IronroadStyle.levelUp).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    IronroadStyle.numberText(SkillLiftsPresentation.date(milestone.reachedAt), size: 15)
                        .foregroundStyle(IronroadStyle.header).lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var sessions: some View {
        label(LiftRecordCopy.historyHeading)
            .accessibilityIdentifier("phone.lift.\(lift.key).history")
        if let rows = history.rows {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 7) {
                    Rectangle().fill(IronroadStyle.muted.opacity(0.28)).frame(height: 1).padding(.bottom, 4)
                    IronroadStyle.numberText(row.dateText, size: 18).foregroundStyle(IronroadStyle.cream)
                    IronroadStyle.numberText(row.sets.joined(separator: "  ·  "), size: 16)
                        .foregroundStyle(IronroadStyle.muted).fixedSize(horizontal: false, vertical: true)
                    if let best = row.newBestText { PhoneNewBestSentence(text: best, size: 16) }
                }
            }
        } else if history.failed {
            Text(LiftRecordCopy.historyUnavailable)
                .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button { Task { await history.refresh() } } label: { PadSkillsQuietButtonLabel(title: "TRY AGAIN") }
                .buttonStyle(.plain).padHover()
        } else {
            HStack(spacing: 9) {
                ProgressView().controlSize(.small).tint(IronroadStyle.figure)
                Text(LiftRecordCopy.historyLoading)
                    .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.muted)
            }
        }
    }

    private func label(_ text: String) -> some View {
        IronroadStyle.numberText(text, size: 15).tracking(1).foregroundStyle(IronroadStyle.header)
            .lineLimit(1).minimumScaleFactor(0.8)
    }
}
