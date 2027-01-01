import IronroadCore
import SwiftUI

/// The colours and rows the Log's panes are built from. What each says comes
/// from the iPhone's own rows.
enum PadLogStyle {
    static let chosenFill = Color(red: 0.141, green: 0.161, blue: 0.122)
    static let foundFill = Color(red: 0.184, green: 0.196, blue: 0.161)
    static let rowFill = IronroadStyle.inset.opacity(0.35)
    static let rowEdge = IronroadStyle.muted.opacity(0.28)
    static let tileFill = Color(red: 0.161, green: 0.18, blue: 0.145).opacity(0.6)
    static let tileEdge = IronroadStyle.muted.opacity(0.42)
    static let boxEdge = IronroadStyle.phoneBronze.opacity(0.45)
}

/// A picture in the frame its kind has: an exercise in a bordered box, a skill
/// on its own stone, the journal bare.
struct PadLogPicture: View {
    let icon: PhoneLogIcon
    let size: CGFloat

    var body: some View {
        switch icon {
        case .journal:
            icon.frame(width: size, height: size)
        case .skill:
            icon.padding(size * 0.09)
                .frame(width: size, height: size)
                .background(IronroadStyle.skillStone, in: RoundedRectangle(cornerRadius: 3))
        case .asset, .pixels:
            icon.padding(size < 60 ? 2 : 4)
                .frame(width: size, height: size)
                .padLogBox(fill: IronroadStyle.inset, border: PadLogStyle.boxEdge, radius: 3)
        }
    }
}

/// The name and total at the head of a pane.
struct PadLogHero: View {
    let icon: PhoneLogIcon
    let eyebrow: String
    let title: String
    let metadata: String
    let badge: PhoneXPBadge
    /// The app the workout came from, on a workout's own page.
    var logBadge: LogBadge?
    /// How a workout stands beside the last one.
    var comparison: [ComparisonLine] = []
    @Environment(\.logLook) private var look

    private var isJournal: Bool { if case .journal = icon { true } else { false } }

    private var iconSize: CGFloat { look.isCompact ? (isJournal ? 48 : 58) : 64 }
    private var titleSize: CGFloat { isJournal ? (look.isCompact ? 23 : 26) : (look.isCompact ? 18 : 21) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            heading
            ComparisonLines(lines: comparison, size: 16).padding(.leading, iconSize + (look.isCompact ? 11 : 13))
        }
    }

    private var heading: some View {
        HStack(spacing: look.isCompact ? 11 : 13) {
            PadLogPicture(icon: icon, size: iconSize)
            VStack(alignment: .leading, spacing: 4) {
                Text(eyebrow)
                    .font(IronroadStyle.font(.label, size: 15))
                    .tracking(0.8)
                    .foregroundStyle(IronroadStyle.header)
                HStack(spacing: 8) {
                    Text(title)
                        .font(IronroadStyle.gameFont(size: titleSize))
                        .foregroundStyle(IronroadStyle.figure)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    badge.showing(.figure).fixedSize()
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    IronroadStyle.numberText(metadata, size: 15)
                        .foregroundStyle(IronroadStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    badge.showing(.caption).fixedSize()
                }
            }
            .multilineTextAlignment(.leading)
            if let logBadge { LogBadgeMark(badge: logBadge) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One exercise in a workout.
struct PadLogExerciseRow: View {
    let picture: PhoneLogIcon
    let title: String
    let setsLine: String
    let badge: PhoneXPBadge
    var newBest: WorkoutNewBestPayload?
    var shortfall: FinishRecordGroup?
    @Environment(\.logLook) private var look
    @Environment(\.isPadLogChosen) private var isChosen

    var body: some View {
        HStack(spacing: 11) {
            if look.isCompact {
                Color.clear.frame(width: Self.side - 6, height: Self.side - 12)
            } else {
                PadLogPicture(icon: picture, size: look.picture)
            }
            VStack(alignment: .leading, spacing: isClose ? 3 : 5) {
                Text(title.uppercased())
                    .font(IronroadStyle.gameFont(size: look.isCompact ? 17 : 18))
                    .lineLimit(2)
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .multilineTextAlignment(.leading)
                IronroadStyle.numberText(setsLine, size: look.isCompact ? 15 : 16)
                    .foregroundStyle(IronroadStyle.muted)
                if let newBest, newBest.isPresentationEligible {
                    PhoneNewBestSentence(text: SkillLiftsPresentation.newBestLine(newBest), size: 15, rosette: isClose ? 18 : 24)
                        .lineLimit(look.isCompact ? 2 : 1)
                        .minimumScaleFactor(0.85)
                }
                if let shortfall { PhoneShortfallLine(group: shortfall, size: 15) }
            }
            Spacer(minLength: 2)
            badge.fixedSize()
            PhoneLinkChevron().foregroundStyle(IronroadStyle.cream)
        }
        .modifier(PadLogRowSurface(isChosen: isChosen))
        .overlay(alignment: .leading) { if look.isCompact { endPicture } }
    }

    private static let side: CGFloat = 66

    /// Rows that share their pane with a list of new bests give up some height.
    private var isClose: Bool { look.isCompact || look.picture < 64 }

    /// Where rows are close together the picture takes the row's whole end.
    private var endPicture: some View {
        picture
            .padding(3)
            .frame(width: Self.side)
            .frame(maxHeight: .infinity)
            .background(IronroadStyle.inset)
            .overlay(alignment: .trailing) { Rectangle().fill(PadLogStyle.boxEdge).frame(width: 1) }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 5))
            .padding(1)
            .allowsHitTesting(false)
    }
}

/// The dark row every pane's list is made of.
struct PadLogRowSurface: ViewModifier {
    var isChosen = false
    var fill = PadLogStyle.rowFill
    @Environment(\.logLook) private var look

    func body(content: Content) -> some View {
        content
            .padding(.leading, look.isCompact ? 6 : 10)
            .padding(.trailing, look.isCompact ? 10 : 14)
            .padding(.vertical, look.isCompact ? 5 : look.picture < 64 ? 7 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padLogBox(fill: isChosen ? PadLogStyle.chosenFill : fill, border: PadLogStyle.rowEdge, radius: 6)
            .contentShape(Rectangle())
    }
}

/// One source of a skill's XP.
struct PadLogSourceCard: View {
    let picture: PhoneLogIcon
    let title: String
    let detailLine: String
    let xp: Double
    let isNewBest: Bool
    let opensExercise: Bool
    let isMuscleMemory: Bool
    @Environment(\.logLook) private var look

    var body: some View {
        HStack(spacing: 11) {
            PadLogPicture(icon: picture, size: look.picture)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(IronroadStyle.gameFont(size: 18))
                        .lineLimit(2)
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.leading)
                    if isNewBest { PhoneNewBestRosette(size: 24) }
                }
                Text(detailLine)
                    .font(IronroadStyle.font(.label, size: 15))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                XPAmount(value: xp, size: .medium)
            }
            Spacer(minLength: 2)
            if opensExercise { PhoneLinkChevron().foregroundStyle(IronroadStyle.cream) }
        }
        .padding(.vertical, look.isCompact ? 0 : 9)
        .modifier(PadLogRowSurface())
        .overlay {
            if isMuscleMemory {
                RoundedRectangle(cornerRadius: 6).inset(by: 1).stroke(IronroadStyle.progress, lineWidth: 2)
            }
        }
    }
}

/// One set. Tapping it opens what was recorded and what it earned beneath its
/// own row, so the sets around it stay in view.
struct PadLogSet: View {
    let route: LogRoute
    let set: WorkoutSetPayload
    let isNewBest: Bool
    @Environment(\.logLook) private var look
    @Environment(LogPlace.self) private var place: LogPlace?
    /// Outside the Log, where no list keeps which set is open.
    @State private var isOpenHere = false

    private var isOpen: Bool { place.map { $0.selection.openSet == set.index } ?? isOpenHere }
    private var sides: CGFloat { look.isCompact ? 8 : 10 }

    var body: some View {
        VStack(alignment: .leading, spacing: look.isCompact ? 7 : 9) {
            Button { if let place { place.open(route) } else { isOpenHere.toggle() } } label: { row }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 6)
                .accessibilityIdentifier("pad.log.set.\(set.index)")
            if isOpen {
                VStack(spacing: look.isCompact ? 7 : 9) { PhoneSetXPSource(set: set) }
                    .environment(\.logLook, look.with(\.width, look.width - 2 * sides))
                    .padding(.horizontal, sides)
                    .padding(.bottom, sides)
            }
        }
        .padLogBox(fill: set.isScored ? PadLogStyle.rowFill : IronroadStyle.inset.opacity(0.6),
                   border: PadLogStyle.rowEdge, radius: 6)
    }

    private var row: some View {
        HStack(spacing: 11) {
            IronroadStyle.numberText(CountFormat.whole(set.index + 1), size: look.isCompact ? 22 : 25)
                .foregroundStyle(set.isScored ? IronroadStyle.figure : IronroadStyle.subdued)
                .frame(width: look.isCompact ? 36 : 40, height: look.isCompact ? 36 : 40)
                .padLogBox(fill: IronroadStyle.inset, border: PadLogStyle.boxEdge, radius: 0)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    IronroadStyle.numberText(PhoneLogFormat.primaryMetric(set), size: 18)
                        .foregroundStyle(IronroadStyle.cream)
                    if isNewBest { PhoneNewBestRosette(size: 20) }
                }
                HStack(spacing: 8) {
                    Text(set.typeLabel).foregroundStyle(IronroadStyle.header)
                    if isNewBest {
                        Text(LiftRecordCopy.newBestMark)
                            .foregroundStyle(IronroadStyle.figure)
                            .accessibilityIdentifier("phone.workout.set.\(set.index).new-best")
                    }
                }
                .font(IronroadStyle.font(.label, size: 15))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 2)
            set.badge.fixedSize()
            Group {
                if isOpen { PhoneFoldChevron(isOpen: true, colour: IronroadStyle.cream) } else { PhoneLinkChevron() }
            }
            .foregroundStyle(IronroadStyle.cream)
            .frame(width: 14)
        }
        .padding(.horizontal, sides)
        .frame(maxWidth: .infinity, minHeight: look.isCompact ? 47 : 57, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// One recorded figure of a set.
struct PadLogMetric: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(IronroadStyle.font(.label, size: 15))
                .foregroundStyle(IronroadStyle.header)
            IronroadStyle.numberText(value, size: 18).foregroundStyle(IronroadStyle.cream)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padLogBox(fill: IronroadStyle.inset.opacity(0.55), border: PadLogStyle.boxEdge, radius: 4)
    }
}

/// A skill and the XP it gained.
struct PadLogSkillTile: View {
    let attribution: WorkoutXPAttributionPayload
    let isMuscleMemoryBoosted: Bool
    @Environment(\.logLook) private var look
    @Environment(\.isPadLogChosen) private var isChosen

    var body: some View {
        HStack(spacing: look.isCompact ? 6 : 8) {
            Group {
                if let skill = Skill(rawValue: attribution.skill) {
                    SkillIcon(skill: skill)
                } else {
                    Text(String(attribution.displayName.prefix(1)).uppercased())
                        .font(IronroadStyle.gameFont(size: 18))
                        .lineLimit(1)
                        .foregroundStyle(IronroadStyle.cream)
                }
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(attribution.displayName.uppercased())
                    .font(IronroadStyle.gameFont(size: 15))
                    .lineLimit(1)
                    .foregroundStyle(IronroadStyle.cream)
                XPAmount(value: attribution.xp, size: .medium, showsUnit: false)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, look.isCompact ? 7 : 8)
        .frame(maxWidth: .infinity, minHeight: look.isCompact ? 46 : 50, alignment: .leading)
        .padLogBox(fill: isChosen ? PadLogStyle.chosenFill : PadLogStyle.tileFill, border: PadLogStyle.tileEdge, radius: 5)
        .overlay {
            if isMuscleMemoryBoosted {
                RoundedRectangle(cornerRadius: 5).inset(by: 1).stroke(IronroadStyle.progress, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Tiles of one width, as many across as their words have room for.
struct PadLogTileGrid<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.logLook) private var look

    var body: some View {
        PadLogTiles(spacing: look.isCompact ? 5 : 6) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PadLogTiles: Layout {
    let spacing: CGFloat

    private func columns(_ width: CGFloat, _ subviews: Subviews) -> Int {
        // A name set a little smaller costs less than a column.
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let fitting = Int((width + spacing) / (max(widest * 0.86, 107) + spacing))
        return max(1, min(fitting, max(subviews.count, 2)))
    }

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (columns: Int, tile: CGFloat, heights: [CGFloat]) {
        let columns = columns(width, subviews)
        let tile = (width - CGFloat(columns - 1) * spacing) / CGFloat(columns)
        let heights = stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)]
                .map { $0.sizeThatFits(.init(width: tile, height: nil)).height }.max() ?? 0
        }
        return (columns, tile, heights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let width = proposal.width, width.isFinite, width > 0 else {
            return CGSize(width: subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0, height: 0)
        }
        let heights = rows(width, subviews).heights
        return CGSize(width: width, height: heights.reduce(0, +) + CGFloat(max(0, heights.count - 1)) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (columns, tile, heights) = rows(bounds.width, subviews)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for (column, index) in (row * columns..<min((row + 1) * columns, subviews.count)).enumerated() {
                subviews[index].place(at: CGPoint(x: bounds.minX + CGFloat(column) * (tile + spacing), y: y),
                                      proposal: .init(width: tile, height: height))
            }
            y += height + spacing
        }
    }
}

/// One workout in the list, with the drop it left still in it.
struct PadLogWorkoutCard: View {
    let workout: WorkoutSummaryPayload
    let accountScope: String
    let isChosen: Bool
    /// The gap to the pane beside the list, or nil where the page has none.
    let neck: CGFloat?
    let drop: PhoneWorkoutDropButton?
    let open: () -> Void
    @Environment(\.logLook) private var look

    private var sides: CGFloat { look.isCompact ? 14 : 16 }
    private var words: PhoneWorkoutRow { PhoneWorkoutRow(workout: workout) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: open) { summary }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.workout.row.\(workout.id)")
            if let drop { drop }
        }
        .padding(.horizontal, sides)
        .padding(.vertical, look.isCompact ? 12 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(PadLogCardSurface(isChosen: isChosen, neck: neck,
                                    seed: PhoneLogSeed.value(for: workout.id, base: 3_100)))
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                PhoneLogIcon.journal.frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            title
                            Spacer(minLength: 8)
                            badge(.figure)
                        }
                        // Beside the figure a long name has no room for a whole word.
                        VStack(alignment: .trailing, spacing: 4) {
                            title.frame(maxWidth: .infinity, alignment: .leading)
                            badge(.figure)
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(PhoneLogFormat.workoutDate(workout.endedAt))
                            .font(IronroadStyle.font(.label, size: 15))
                            .foregroundStyle(IronroadStyle.header)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        badge(.caption)
                    }
                    if !words.metadata.isEmpty {
                        IronroadStyle.numberText(words.metadata, size: 16)
                            .foregroundStyle(IronroadStyle.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.leading)
                if let badge = workout.importMark() { LogBadgeMark(badge: badge) }
                PhoneLinkChevron().foregroundStyle(IronroadStyle.cream).padding(.leading, 3)
            }
            WorkoutBestSetLine(workout: workout, showsRosette: false)
            ComparisonLines(lines: ComparisonLine.lines(workout.comparison), size: 16).padding(.leading, 49).padding(.top, -4)
            if words.isSummaryOnly {
                PhoneLogRecordFlag(title: "SUMMARY ONLY", colour: IronroadStyle.lagging)
            }
            PhoneWorkoutXPContext(debit: workout.recoveryEnergyDebit, outcome: workout.recoveryEnergyXP,
                                  bonuses: workout.bonuses, drinks: workout.drinks, workoutID: workout.id)
            PhoneWorkoutHistoryChanges(outcome: workout.recoveryEnergyXP, adjustments: nil)
            PhoneAttributionGrid(attributions: workout.attributions, bonus: workout.bonusAttributions,
                                 emptyMessage: words.emptyMessage)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .modifier(PhonePersonalBestSheen(workoutID: workout.id, hasNewBest: workout.hasNewBest, accountScope: accountScope))
    }
}

private extension PadLogWorkoutCard {
    var title: some View {
        Text(workout.title)
            .font(IronroadStyle.gameFont(size: 21))
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(IronroadStyle.figure)
            .shadow(color: .black, radius: 0, x: 1, y: 1)
            .padding(.trailing, showsRosette && workout.medal != nil ? 66 : showsRosette || workout.medal != nil ? 34 : 0)
            .overlay(alignment: .trailing) { marks }
    }

    /// The figure stands on the title's line and its caption on the date's, so
    /// that neither narrows the lines below.
    func badge(_ part: PhoneXPBadge.Part) -> some View {
        PhoneXPBadge(xp: workout.totalXPIncludingMuscleMemory, state: workout.totalXP > 0 ? .awarded : .noAward)
            .showing(part)
            .fixedSize()
    }

    var showsRosette: Bool { PhoneNewBestPresentation.approvedArtworkAvailable && workout.hasNewBest }

    /// Laid over the title's end, so that the row is no taller for them.
    var marks: some View {
        HStack(spacing: 6) {
            if showsRosette { PhoneNewBestRosette(size: 26) }
            if let holder = workout.medal { MedalMark(medal: holder.medal, isCoin: true, size: 26) }
        }
    }
}

/// A card in a list, standing on the page itself. The one that is open joins
/// the pane it opened.
struct PadLogCardSurface: ViewModifier {
    let isChosen: Bool
    let neck: CGFloat?
    let seed: UInt64

    func body(content: Content) -> some View {
        content
            .stoneSurface(isChosen ? PadLogStyle.chosenFill : IronroadStyle.phoneRail,
                          border: IronroadStyle.phoneBevelDark, cornerRadius: 7, seed: seed)
            .padHover()
            .padChosen(isChosen, joins: neck == nil ? nil : .trailing, gap: neck ?? 0)
            .zIndex(isChosen ? 1 : 0)
    }
}
