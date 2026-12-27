import IronroadCore
import SwiftUI

/// The iPad's own colours for the diaries, beside `ParchmentInk`.
enum PadDiaryInk {
    static let tile = Color(red: 0x33 / 255, green: 0x29 / 255, blue: 0x1C / 255)
    /// The chosen diary and the open task: the page's own dark green.
    static let chosen = Color(red: 0x24 / 255, green: 0x29 / 255, blue: 0x1F / 255)
    static let card = Color(red: 0x1F / 255, green: 0x23 / 255, blue: 0x1A / 255)
    /// Under the orange of a bar on a dark card.
    static let cardWell = Color(red: 0x0A / 255, green: 0x09 / 255, blue: 0x06 / 255)
    static let paperBronze = Color(red: 0x8B / 255, green: 0x6A / 255, blue: 0x35 / 255)
    /// The unfilled part of a bar on paper.
    static let paperTrack = Color(red: 0x5A / 255, green: 0x4A / 255, blue: 0x30 / 255).opacity(0.24)
}

extension String {
    /// "105 kg × 5" and "Warm-ups" stay in one piece, which the iPad's narrow
    /// columns would otherwise break at the end of a line.
    var figuresHeld: String {
        replacingOccurrences(of: #"(?<=\d) (?=k[gm]\b)| (?=×)|(?<=×) (?=\d)"#, with: "\u{00A0}", options: .regularExpression)
            .replacingOccurrences(of: "-ups", with: "-\u{2060}ups")
    }
}

/// A square-ended bar, on paper or on a dark card.
struct PadDiaryBar: View {
    let fraction: Double
    var height: CGFloat = 7
    var fill = PadDiaryInk.paperBronze
    var track = PadDiaryInk.paperTrack

    var body: some View {
        track
            .overlay(alignment: .leading) {
                GeometryReader { bar in
                    fill.frame(width: bar.size.width * min(1, max(0, fraction)))
                }
            }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 1.5))
    }
}

/// The open diary, in its frame: a book of two pages where there is room, one
/// page where there is not. The sheet stays still and the words move on it.
struct PadDiaryBook: View {
    let diary: DiaryPayload
    @ObservedObject var diaries: PhoneDiaryStore
    let place: ChallengesPlace
    let layout: DiaryBookLayout

    /// The open task's card as it stands under its row on a single page.
    @State private var cardHeight: CGFloat = 0

    private static let card = "open-task"
    private var isOpenBook: Bool { layout.pages == 2 }
    private var isCompact: Bool { layout.isCompact }
    private var gutter: CGFloat { isCompact ? 38 : 52 }
    private var margins: EdgeInsets {
        isCompact ? EdgeInsets(top: 8, leading: 18, bottom: 10, trailing: 18)
            : EdgeInsets(top: 14, leading: 26, bottom: 12, trailing: 26)
    }

    var body: some View {
        let page = DiariesPresentation.page(diary)
        GeometryReader { paper in
            ScrollViewReader { proxy in
                ScrollView {
                    PadDiarySpread(pages: layout.pages, gutter: gutter, headingSpans: !isCompact,
                                   minHeight: isOpenBook ? paper.size.height - margins.top - margins.bottom : 0) {
                        PadDiaryHeading(page: page, isCompact: isCompact && isOpenBook)
                            .diaryPart(.heading, on: 0)
                        ForEach(Array(page.tiers.enumerated()), id: \.element.id) { index, tier in
                            tierParts(tier, index: index, on: side(of: index, in: page), in: page)
                        }
                    }
                    .padding(margins)
                    .contentShape(Rectangle())
                    // A tap on the bare paper puts the open task away.
                    .onTapGesture { place.task = nil }
                }
                .contentMargins(.bottom, 0, for: .scrollContent)
                .id(diary.id)
                .onChange(of: place.goal, initial: true) { _, goal in
                    guard let goal else { return }
                    place.goal = nil
                    reveal(goal, with: proxy, anchor: .center)
                }
                // A window just widened arrives with the iPhone's task still
                // open, and cannot be scrolled until its sheet has gone.
                .task {
                    guard let task = place.task else { return }
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled else { return }
                    revealOpenTask(task.id, with: proxy, in: paper.size.height, anchor: .center)
                }
                // The open task's card moves into the page or out over it, so
                // the task is brought back into view.
                .onChange(of: layout.pages) {
                    if let task = place.task {
                        revealOpenTask(task.id, with: proxy, in: paper.size.height, anchor: .center)
                    }
                }
                .onChange(of: place.task?.id) { _, id in
                    if let id, !isOpenBook {
                        revealOpenTask(id, with: proxy, in: paper.size.height, anchor: nil)
                    }
                }
            }
            .overlayPreferenceValue(PadOpenTaskRow.self) { row in
                if isOpenBook, let task = place.task, let row {
                    PadFloatingTaskCard(task: task, place: place,
                                        row: paper[row].insetBy(dx: -PadDiaryTaskRow.bleed, dy: 0), paper: paper.size)
                }
            }
        }
        .background { paperSheet }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay {
            RoundedRectangle(cornerRadius: 4).strokeBorder(PadDiaryInk.paperBronze.opacity(0.85), lineWidth: 2)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.28), radius: 5, y: 3)
        .padWorkPane(padding: isCompact ? 7 : 12)
        .onChange(of: diary, initial: true) { _, diary in place.update(from: diary) }
        .containerIdentifier("notice-board.diary-page.\(diary.id.rawValue)")
    }

    private var paperSheet: some View {
        ParchmentPaper(showsEdges: true)
            .overlay {
                if isOpenBook {
                    let shade = Color(red: 0.24, green: 0.15, blue: 0.04)
                    LinearGradient(stops: [.init(color: .clear, location: 0),
                                           .init(color: shade.opacity(0.16), location: 0.46),
                                           .init(color: shade.opacity(0.28), location: 0.5),
                                           .init(color: shade.opacity(0.16), location: 0.54),
                                           .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: 64)
                }
            }
    }

    /// The first half of the tiers on the left page, the rest on the right.
    private func side(of index: Int, in page: DiaryPageRow) -> Int {
        isOpenBook && index >= (page.tiers.count + 1) / 2 ? 1 : 0
    }

    private func reveal(_ id: String, with proxy: ScrollViewProxy, anchor: UnitPoint?) {
        afterLayout { proxy.scrollTo(id, anchor: anchor) }
    }

    /// A card taller than the page is read from its task down, never from its end.
    private func revealOpenTask(_ id: String, with proxy: ScrollViewProxy, in height: CGFloat, anchor: UnitPoint?) {
        afterLayout {
            if isOpenBook {
                proxy.scrollTo(id, anchor: .center)
            } else if cardHeight + 110 > height {
                proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.02))
            } else {
                proxy.scrollTo(Self.card, anchor: anchor)
            }
        }
    }

    /// The rows it scrolls to are laid out by the change that asked for them.
    private func afterLayout(_ scroll: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(.easeOut(duration: 0.25)) { scroll() }
        }
    }

    @ViewBuilder
    private func tierParts(_ tier: DiaryTierSection, index: Int, on side: Int, in page: DiaryPageRow) -> some View {
        let opensPage = index == 0 || (isOpenBook && side != self.side(of: index - 1, in: page))
        if !opensPage {
            Rectangle().fill(PadDiaryInk.paperBronze.opacity(0.5)).frame(height: 1)
                .padding(.vertical, isCompact ? 5 : 9)
                .diaryPart(.fixed, on: side)
        }
        tierHeading(tier).diaryPart(.fixed, on: side)
        ForEach(tier.tasks) { task in
            let isOpen = place.task?.id == task.id
            PadDiaryTaskRow(
                task: task, isPending: diaries.pendingTaskIDs.contains(task.id), isOpen: isOpen,
                joinsBelow: !isOpenBook, minHeight: isCompact ? 44 : isOpenBook ? 48 : 46,
                open: { withAnimation(.easeOut(duration: 0.15)) { place.toggle(task.id, in: diary) } },
                untick: { place.open(diary.id); Task { await diaries.untick(task.id) } },
                restore: { place.open(diary.id); Task { await diaries.restoreTask(task.id) } }
            )
            .id(task.id)
            .anchorPreference(key: PadOpenTaskRow.self, value: .bounds) { isOpen ? $0 : nil }
            .zIndex(isOpen ? 1 : 0)
            .diaryPart(.row, on: side)
            if isOpen, !isOpenBook, let open = place.task {
                PadTaskCard(task: open, place: place)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                    .padding(.horizontal, -PadDiaryTaskRow.bleed)
                    .padding(.top, PadDiaryTaskRow.neck)
                    .padding(.bottom, 10)
                    .id(Self.card)
                    .diaryPart(.fixed, on: side)
            }
        }
        rewardRow(tier, in: page)
            .id("reward-\(tier.id.rawValue)")
            .diaryPart(.fixed, on: side)
    }

    private func tierHeading(_ tier: DiaryTierSection) -> some View {
        HStack(spacing: 10) {
            IronroadStyle.numberText(tier.name, size: 22)
            if tier.isComplete {
                PixelSpriteView(sprite: .tick, scale: 1.5)
                    .frame(width: 20, height: 20)
                    .background(ParchmentInk.doneGreen, in: Circle())
            }
            Spacer(minLength: 6)
            IronroadStyle.numberText(tier.countText, size: PadPanes.Size.small)
        }
        .foregroundStyle(tier.isComplete ? ParchmentInk.doneGreen : IronroadStyle.darkLabel)
        .frame(height: isCompact ? 33 : 40)
    }

    private func rewardRow(_ tier: DiaryTierSection, in page: DiaryPageRow) -> some View {
        let claimKey = "\(page.id.rawValue).\(tier.id.rawValue)"
        let art: CGFloat = isCompact ? 42 : 48
        return HStack(spacing: 12) {
            if let first = tier.reward.items.first {
                ItemArtwork(itemID: ItemID(rawValue: first.id), fit: .slot).frame(width: art, height: art)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(DiaryCopy.rewardLabel).font(IronroadStyle.gameFont(size: PadPanes.Size.caption))
                    .foregroundStyle(ParchmentInk.secondaryText)
                IronroadStyle.numberText(tier.reward.items.map(\.text).joined(separator: ", "), size: PadPanes.Size.body)
                    .foregroundStyle(IronroadStyle.darkLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if let claimedText = tier.reward.claimedText {
                Text(claimedText).font(IronroadStyle.gameFont(size: PadPanes.Size.caption))
                    .foregroundStyle(ParchmentInk.secondaryText)
            } else if tier.reward.claimable {
                DiaryClaimButton(seed: UInt64(abs(claimKey.hashValue)) % 5_000, isLarge: true) {
                    place.open(page.id)
                    Task { await diaries.claim(diary: page.id, tier: tier.id) }
                }
                .padHover(cornerRadius: 3)
                .disabled(diaries.pendingClaimKeys.contains(claimKey))
            }
        }
        .padding(.vertical, 3)
        .frame(minHeight: isCompact ? 48 : 54)
        .padding(.horizontal, PadDiaryTaskRow.bleed)
        .background(PadDiaryInk.paperBronze.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
        .padding(.horizontal, -PadDiaryTaskRow.bleed)
        .padding(.top, 4)
        .containerIdentifier("notice-board.diary-reward.\(claimKey)")
    }
}

/// The crest, the name and how far along the diary is.
private struct PadDiaryHeading: View {
    let page: DiaryPageRow
    let isCompact: Bool

    var body: some View {
        HStack(spacing: isCompact ? 10 : 16) {
            DiaryCrestView(glyph: PixelSprite.glyph(forDiaryIcon: page.icon),
                           gold: !page.tiers.isEmpty && page.tiers.allSatisfy(\.isComplete), scale: isCompact ? 1 : 2)
            VStack(alignment: .leading, spacing: isCompact ? 3 : 5) {
                Text(page.name).font(IronroadStyle.gameFont(size: isCompact ? 26 : 30))
                    .foregroundStyle(IronroadStyle.darkLabel)
                if isCompact {
                    HStack(spacing: 8) {
                        motto
                        Spacer(minLength: 4)
                        count
                    }
                } else {
                    motto
                    count
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.bottom, isCompact ? 4 : 8)
    }

    private var motto: some View {
        IronroadStyle.numberText(page.motto, size: isCompact ? 16 : 18)
            .foregroundStyle(ParchmentInk.secondaryText)
    }

    private var count: some View {
        IronroadStyle.numberText(page.countText, size: 16).foregroundStyle(ParchmentInk.secondaryText)
    }
}

/// Where the open task's row is, for the card that floats beside it.
private struct PadOpenTaskRow: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// One task: its box, its words, and what it has done or how far along it is.
private struct PadDiaryTaskRow: View {
    /// From the row to the card under it.
    static let neck: CGFloat = 12
    private static let actionWidth: CGFloat = 104
    /// The row is lit this far past its words on each side.
    static let bleed: CGFloat = 10
    private static let hidden = actionWidth + bleed

    let task: DiaryTaskRow
    let isPending: Bool
    let isOpen: Bool
    let joinsBelow: Bool
    let minHeight: CGFloat
    let open: () -> Void
    let untick: () -> Void
    let restore: () -> Void
    @State private var offset: CGFloat = 0

    var body: some View {
        words
            .overlay(alignment: task.swipeAction == .restore ? .leading : .trailing) {
                // It rides in beside the words rather than waiting behind them:
                // the paper has a grain that a plain cover would show up on.
                if task.swipeAction != .none {
                    DiarySwipeActionButton(action: task.swipeAction, size: PadPanes.Size.small,
                                           untick: { close(); untick() }, restore: { close(); restore() })
                        .frame(width: Self.actionWidth)
                        .offset(x: task.swipeAction == .restore ? -Self.hidden : Self.hidden)
                }
            }
            .modifier(DiarySwipeGestureModifier(
                enabled: task.swipeAction != .none, offset: $offset, actionWidth: Self.hidden,
                clamp: { task.swipeAction.clamp($0, to: Self.hidden) }))
            .padding(.horizontal, Self.bleed)
            .clipped()
            .background { if isOpen { RoundedRectangle(cornerRadius: 7).fill(PadDiaryInk.chosen) } }
            .modifier(OpenRowHover(opens: task.opensSheet))
            .modifier(SwipeMenu(action: task.swipeAction, untick: untick, restore: restore) {
                words.padding(12).background(IronroadStyle.cream)
            })
            .padChosen(isOpen, joins: joinsBelow ? .bottom : nil, gap: Self.neck)
            .padding(.horizontal, -Self.bleed)
            .onChange(of: task.swipeAction) { offset = 0 }
            .containerIdentifier("notice-board.diary-task.\(task.id)")
    }

    private func close() { withAnimation(.easeOut(duration: 0.2)) { offset = 0 } }

    private var words: some View {
        HStack(alignment: .top, spacing: 10) {
            box
            VStack(alignment: .leading, spacing: 4) {
                IronroadStyle.numberText(task.text.figuresHeld, size: PadPanes.Size.body)
                    .strikethrough(task.isDone, color: ParchmentInk.doneText)
                    .foregroundStyle(isOpen ? IronroadStyle.cream
                        : task.isDone ? ParchmentInk.doneText : IronroadStyle.darkLabel)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 20)
                if let evidenceLine = task.evidenceLine {
                    IronroadStyle.numberText(evidenceLine.figuresHeld, size: PadPanes.Size.caption)
                        .foregroundStyle(ParchmentInk.doneGreen)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let struckNote = task.struckNote {
                    IronroadStyle.numberText(struckNote, size: PadPanes.Size.caption)
                        .foregroundStyle(isOpen ? IronroadStyle.decayText : ParchmentInk.struckRed)
                } else if let fraction = task.progressFraction {
                    PadDiaryBar(fraction: fraction, fill: isOpen ? IronroadStyle.lagging : PadDiaryInk.paperBronze,
                                track: isOpen ? PadDiaryInk.cardWell : PadDiaryInk.paperTrack)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
            if isPending {
                ProgressView().controlSize(.small).tint(ParchmentInk.secondaryText)
            } else if task.opensSheet {
                PhoneLinkChevron().foregroundStyle(isOpen ? IronroadStyle.cream : ParchmentInk.secondaryText)
                    .frame(height: 20)
            }
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .opacity(isPending ? 0.6 : 1)
        .onTapGesture {
            if offset != 0 { close() } else if task.opensSheet { open() }
        }
    }

    private var box: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(task.isDone ? ParchmentInk.doneGreen : .clear)
            .overlay {
                if task.isDone {
                    PixelSpriteView(sprite: .tick, scale: 2)
                } else {
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder((isOpen ? IronroadStyle.cream : IronroadStyle.darkLabel).opacity(0.62), lineWidth: 2)
                }
            }
            .frame(width: 20, height: 20)
    }
}

/// Only a row a tap would open lights under the pointer.
private struct OpenRowHover: ViewModifier {
    let opens: Bool
    func body(content: Content) -> some View {
        if opens { content.padHover() } else { content }
    }
}

/// The swipe's one word again, for a long press and for a trackpad, whose
/// two-finger swipe never reaches a drag.
private struct SwipeMenu<Preview: View>: ViewModifier {
    let action: DiaryTaskSwipeAction
    let untick: () -> Void
    let restore: () -> Void
    @ViewBuilder let preview: () -> Preview

    func body(content: Content) -> some View {
        switch action {
        case .none: content
        case .untick: content.contextMenu { Button(DiaryCopy.untick, action: untick) } preview: { preview() }
        case .restore: content.contextMenu { Button(DiaryCopy.restore, action: restore) } preview: { preview() }
        }
    }
}

/// What the open task asks for, on a dark card.
private struct PadTaskCard: View {
    let task: DiaryTaskSheet
    @Bindable var place: ChallengesPlace

    var body: some View {
        DiaryTaskDetail(sheet: task, example: $place.example, look: .pad)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PadDiaryInk.card, in: RoundedRectangle(cornerRadius: PadPanes.cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: PadPanes.cornerRadius)
                    .strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth).allowsHitTesting(false)
            }
            // A tap on the card is not a tap on the paper under it.
            .contentShape(Rectangle())
            .onTapGesture {}
            .containerIdentifier("notice-board.diary-sheet")
    }
}

/// The card over the opposite page, level with its task and joined to it
/// across the fold.
private struct PadFloatingTaskCard: View {
    let task: DiaryTaskSheet
    let place: ChallengesPlace
    let row: CGRect
    let paper: CGSize
    @State private var height: CGFloat = 0

    private static let margin: CGFloat = 10

    var body: some View {
        let onRight = row.midX > paper.width / 2
        let gap = PadPanes.gap
        // From the row's own edge of the fold to just inside the paper.
        let width = min(440, (onRight ? row.minX : paper.width - row.maxX) - gap - Self.margin)
        let x = onRight ? row.minX - gap - width : row.maxX + gap
        let tallest = max(0, paper.height - 2 * Self.margin)
        let shown = min(height, tallest)
        let y = min(max(row.midY - shown * 0.4, Self.margin), max(Self.margin, paper.height - Self.margin - shown))
        let neck = PadPanes.neckHeight / 2 + PadPanes.cornerRadius
        ZStack(alignment: .topLeading) {
            ScrollView {
                PadTaskCard(task: task, place: place)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .contentMargins(.bottom, 0, for: .scrollContent)
            .id(task.id)
            .frame(width: width, height: shown)
            .clipShape(RoundedRectangle(cornerRadius: PadPanes.cornerRadius))
            .shadow(color: .black.opacity(0.45), radius: 12, y: 5)
            .offset(x: x, y: y)
            // Scrolled out of sight, the task has nothing to be joined to.
            if row.midY > y + neck, row.midY < y + shown - neck, row.midY > 0, row.midY < paper.height {
                Color.clear
                    .frame(width: 1, height: PadPanes.neckHeight)
                    .overlay(alignment: .trailing) { PadNeck(edge: .trailing, gap: gap) }
                    .offset(x: (onRight ? x + width : row.maxX) - 1, y: row.midY - PadPanes.neckHeight / 2)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: paper.width, height: paper.height, alignment: .topLeading)
        .opacity(height > 0 ? 1 : 0)
    }
}

// MARK: - The pages' layout

private struct PadDiaryPart: Equatable {
    enum Kind { case heading, row, fixed }
    var kind = Kind.fixed
    var side = 0
}

private struct PadDiaryPartKey: LayoutValueKey { static let defaultValue = PadDiaryPart() }

private extension View {
    func diaryPart(_ kind: PadDiaryPart.Kind, on side: Int) -> some View {
        layoutValue(key: PadDiaryPartKey.self, value: PadDiaryPart(kind: kind, side: side))
    }
}

/// Every line of the diary in one or two columns. The tasks spread out until
/// both columns end together and reach the foot of the paper.
private struct PadDiarySpread: Layout {
    /// Further apart than this and a short diary reads as a page with gaps in it.
    static let mostSpread: CGFloat = 26

    let pages: Int
    let gutter: CGFloat
    /// The second column starts level with the first tier, not with the heading.
    let headingSpans: Bool
    let minHeight: CGFloat

    private func frames(in width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        let column = pages == 2 ? (width - gutter) / 2 : width
        let parts = subviews.map { $0[PadDiaryPartKey.self] }
        let heights = subviews.map { $0.sizeThatFits(.init(width: column, height: nil)).height }
        let heading = zip(parts, heights).first { $0.0.kind == .heading }?.1 ?? 0
        let tops = [0, pages == 2 && headingSpans ? heading : 0]
        let ends = (0...1).map { side in
            tops[side] + zip(parts, heights).filter { $0.0.side == side }.map(\.1).reduce(0, +)
        }
        let foot = max(minHeight, ends[0], ends[1])
        let spreads = (0...1).map { side in
            let rows = parts.filter { $0.side == side && $0.kind == .row }.count
            return rows == 0 ? 0 : min(Self.mostSpread, (foot - ends[side]) / CGFloat(rows))
        }
        var y = tops
        return zip(parts, heights).map { part, height in
            let tall = height + (part.kind == .row && pages == 2 ? spreads[part.side] : 0)
            defer { y[part.side] += tall }
            return CGRect(x: part.side == 1 ? column + gutter : 0, y: y[part.side], width: column, height: tall)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? PadPanes.readingWidth
        return CGSize(width: width, height: max(minHeight, frames(in: width, subviews).map(\.maxY).max() ?? 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(in: bounds.width, subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: .init(frame.size))
        }
    }
}
