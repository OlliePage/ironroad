import IronroadCore
import SwiftUI

/// The diaries and the open one, side by side, or the list above the diary on
/// a page too narrow for both.
struct PadDiaryShelfPage: View {
    let book: DiariesPayload
    @ObservedObject var diaries: PhoneDiaryStore
    let place: ChallengesPlace

    var body: some View {
        let rows = DiariesPresentation.listRows(book)
        let shown = place.shelf.shown(in: rows)
        GeometryReader { page in
            let layout = DiaryBookLayout.make(size: page.size, sideBySide: PadPanes.twoPanes, gap: PadPanes.gap)
            let arrangement = layout.isStacked
                ? AnyLayout(VStackLayout(spacing: PadPanes.gap))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
            arrangement {
                PadDiaryList(book: book, rows: rows, shown: shown, diaries: diaries, place: place, layout: layout,
                             pageHeight: page.size.height)
                    // Its neck reaches over the edge of the pane beside it.
                    .zIndex(1)
                if let diary = book.diaries.first(where: { $0.id == shown }) {
                    PadDiaryBook(diary: diary, diaries: diaries, place: place, layout: layout)
                        .padding(.bottom, ShellChrome.fadeHeight)
                }
            }
        }
    }
}

/// The ten diaries, each with what is waiting in it.
private struct PadDiaryList: View {
    let book: DiariesPayload
    let rows: [DiaryListRow]
    let shown: DiaryID?
    @ObservedObject var diaries: PhoneDiaryStore
    let place: ChallengesPlace
    let layout: DiaryBookLayout
    let pageHeight: CGFloat
    @State private var headHeight: CGFloat = 0
    @Environment(\.shellLayout) private var shell

    /// Room beside the tiles for the neck that joins the chosen one to its diary.
    private var reach: CGFloat { layout.isStacked ? 0 : PadPanes.gap + 2 * PadPanes.outlineWidth }
    /// Above the diary the list takes what the tiles need, and never half the page.
    private var stackedHeight: CGFloat {
        let lines = CGFloat((rows.count + 1) / 2)
        let tiles = lines * DiaryBookLayout.tileHeights.lowerBound + max(0, lines - 1) * DiaryBookLayout.tileGap
        return min(headHeight + tiles + PadPanes.outlineWidth, pageHeight * 0.48)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                PadDiaryColumn(columns: layout.isStacked ? 2 : 1, viewport: pageHeight - shell.pageBottomMargin) {
                    VStack(alignment: .leading, spacing: 10) {
                        let notices = DiariesPresentation.latestNotices(book.notices)
                        if !notices.isEmpty { noticesBox(notices) }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            SectionLabel(DiaryCopy.screenTitle, size: PadPanes.Size.caption)
                            Spacer(minLength: 6)
                            Text(DiariesPresentation.total(book))
                                .font(IronroadStyle.gameFont(size: PadPanes.Size.body))
                                .foregroundStyle(IronroadStyle.figure)
                                .accessibilityIdentifier("notice-board.achievements.total")
                        }
                        .frame(height: 22)
                        .padding(.trailing, 2)
                        if let score = DiariesPresentation.score(book) {
                            AchievementScoreView(row: score, size: PadPanes.Size.body, small: PadPanes.Size.small)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .stoneSurface(PadDiaryInk.tile, border: IronroadStyle.phoneBronze.opacity(0.35),
                                              cornerRadius: 7, seed: 3_440)
                        }
                    }
                    .padding(.bottom, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
                    ForEach(rows) { row in
                        PadDiaryTile(row: row, isShown: row.id == shown, joins: !layout.isStacked) { place.open(row.id) }
                            .layoutValue(key: PadDiaryColumn.IsTile.self, value: true)
                    }
                    finished
                }
                .padding(.trailing, reach)
            }
            .contentMargins(.bottom, layout.isStacked ? 0 : shell.pageBottomMargin, for: .scrollContent)
            .refreshable { await diaries.refresh() }
            .onChange(of: shown) { _, id in
                if let id { withAnimation { proxy.scrollTo(id) } }
            }
        }
        .frame(width: layout.listWidth + reach, height: layout.isStacked ? stackedHeight : nil)
        // What the neck reaches over belongs to the pane, not the list.
        .padding(.trailing, layout.isStacked ? 0 : PadPanes.gap - reach)
    }

    private func noticesBox(_ lines: [DiaryNoticeLine]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                IronroadStyle.numberText(line.text, size: 17)
                    .foregroundStyle(line.finishesTier ? IronroadStyle.progress : IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IronroadStyle.well, in: RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(IronroadStyle.phoneBronze.opacity(0.55), lineWidth: 1) }
        .containerIdentifier("notice-board.achievements.notices")
    }

    /// What was finished last. Each opens its diary at that task.
    @ViewBuilder private var finished: some View {
        let finished = DiariesPresentation.lastFinished(book)
        if !finished.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(DiaryCopy.lastFinishedHeading, size: PadPanes.Size.caption)
                    .padding(.top, 16)
                ForEach(finished) { row in
                    Button { place.open(row.diary, at: row.id) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            IronroadStyle.numberText(row.text, size: PadPanes.Size.small)
                                .foregroundStyle(IronroadStyle.cream)
                                .multilineTextAlignment(.leading)
                            IronroadStyle.numberText(row.whenText, size: PadPanes.Size.caption)
                                .foregroundStyle(IronroadStyle.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .stoneSurface(PadDiaryInk.tile, border: IronroadStyle.phoneBronze.opacity(0.35),
                                      cornerRadius: 5, seed: 3_430)
                    }
                    .buttonStyle(.plain)
                    .padHover(cornerRadius: 5)
                    .accessibilityIdentifier("notice-board.last-finished.\(row.id)")
                }
            }
        }
    }
}

/// A diary in the list: its crest, name and count over the four tiers' bar.
private struct PadDiaryTile: View {
    let row: DiaryListRow
    let isShown: Bool
    let joins: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                // A point to a cell: any other size draws uneven pixels here.
                DiaryCrestView(glyph: PixelSprite.glyph(forDiaryIcon: row.icon), gold: row.isComplete, scale: 1)
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Text(row.name)
                            .foregroundStyle(row.isComplete ? IronroadStyle.progress : IronroadStyle.cream)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        if row.rewardWaiting {
                            Text(DiaryCopy.rewardWaitingTag).ironroadText(.label, size: PadPanes.Size.caption)
                                .textCase(.uppercase).lineLimit(1)
                                .foregroundStyle(IronroadStyle.darkLabel)
                                .fixedSize()
                                .padding(.horizontal, 7).padding(.vertical, 1)
                                .background(IronroadStyle.levelUp, in: Capsule())
                                .accessibilityIdentifier("notice-board.diary-reward-tag.\(row.id.rawValue)")
                        }
                        Text(row.fractionText)
                            .foregroundStyle(row.isComplete ? IronroadStyle.progress : IronroadStyle.figure)
                            .fixedSize()
                    }
                    .font(IronroadStyle.gameFont(size: PadPanes.Size.body))
                    .lineLimit(1)
                    DiaryProgressBarView(markers: row.markers)
                }
            }
            .padding(.leading, 9)
            .padding(.trailing, 11)
            .frame(maxWidth: .infinity, minHeight: DiaryBookLayout.tileHeights.lowerBound, maxHeight: .infinity)
            .stoneSurface(isShown ? PadDiaryInk.chosen : PadDiaryInk.tile,
                          border: IronroadStyle.phoneBronze.opacity(isShown ? 1 : 0.35), cornerRadius: 7,
                          seed: 3_410 &+ UInt64(row.id.rawValue.count))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover()
        .padChosen(isShown, joins: joins ? .trailing : nil)
        .zIndex(isShown ? 1 : 0)
        .containerIdentifier("notice-board.diary-row.\(row.id.rawValue)")
    }
}

/// The list from top to bottom: what goes above the tiles, the tiles, and what
/// goes under them. The tiles share out the height the page has left.
private struct PadDiaryColumn: Layout {
    struct IsTile: LayoutValueKey { static let defaultValue = false }

    let columns: Int
    let viewport: CGFloat

    private func frames(in width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        let tiles = subviews.filter { $0[IsTile.self] }.count
        let gap = DiaryBookLayout.tileGap
        let tileWidth = (width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let others = subviews.map { $0[IsTile.self] ? 0 : $0.sizeThatFits(.init(width: width, height: nil)).height }
        let firstTile = subviews.firstIndex { $0[IsTile.self] } ?? subviews.endIndex
        let tileHeight = columns > 1 ? DiaryBookLayout.tileHeights.lowerBound
            : DiaryBookLayout.tileHeight(rows: tiles, in: viewport, above: others[..<firstTile].reduce(0, +),
                                         below: others[firstTile...].reduce(0, +))
        var y: CGFloat = 0
        var tile = 0
        return subviews.indices.map { index in
            guard subviews[index][IsTile.self] else {
                defer { y += others[index] }
                return CGRect(x: 0, y: y, width: width, height: others[index])
            }
            let column = tile % columns
            let frame = CGRect(x: CGFloat(column) * (tileWidth + gap), y: y, width: tileWidth, height: tileHeight)
            tile += 1
            if tile == tiles { y += tileHeight } else if column == columns - 1 { y += tileHeight + gap }
            return frame
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 330
        return CGSize(width: width, height: frames(in: width, subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(in: bounds.width, subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: .init(frame.size))
        }
    }
}
