import Foundation
import IronroadCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Which diary is open on Challenges.
///
/// An iPad always has one open beside the list, so it opens one by itself
/// until the player taps. That one is kept apart from a diary the player
/// opened: narrowed to the iPhone's layout, a page nobody asked for must not
/// cover the list.
public struct DiaryShelf: Equatable, Sendable {
    /// The diary the player opened. On iPhone it is the page over the list.
    public private(set) var chosen: DiaryID?
    /// What an iPad shows while nothing is chosen: the diary read last, else
    /// the one it settled on by itself.
    public private(set) var standIn: DiaryID?

    public init() {}

    public mutating func open(_ id: DiaryID) {
        chosen = id
        standIn = nil
    }

    /// Back to the list, as tapping Achievements does on iPhone.
    public mutating func close() {
        guard let chosen else { return }
        standIn = chosen
        self.chosen = nil
    }

    /// The diary an iPad has open beside `rows`: the player's, the stand-in,
    /// the first with a reward waiting, then the first of all. A diary the
    /// server no longer sends is never shown.
    public func shown(in rows: [DiaryListRow]) -> DiaryID? {
        [chosen, standIn].lazy.compactMap { $0 }.first { id in rows.contains { $0.id == id } }
            ?? (rows.first(where: \.rewardWaiting) ?? rows.first)?.id
    }

    /// Fixes the stand-in, so that claiming the reward it was opened for does
    /// not turn the page to the next diary with one.
    public mutating func settle(in rows: [DiaryListRow]) {
        guard !rows.isEmpty, chosen == nil || !rows.contains(where: { $0.id == chosen }) else { return }
        standIn = shown(in: rows)
    }

    /// The diary `steps` below the one shown, for the arrow keys. Nil past either end.
    public func neighbour(_ steps: Int, in rows: [DiaryListRow]) -> DiaryID? {
        guard let shown = shown(in: rows), let index = rows.firstIndex(where: { $0.id == shown }),
              rows.indices.contains(index + steps) else { return nil }
        return rows[index + steps].id
    }
}

/// Where the list of diaries and the open one stand on an iPad's page, from
/// the page's own size.
public struct DiaryBookLayout: Equatable, Sendable {
    public static let tileGap: CGFloat = 7
    /// Room enough for the crest, which is drawn at 36.
    public static let tileHeights: ClosedRange<CGFloat> = 48...72

    /// The list above the diary, two tiles across, on a page too narrow for both.
    public let isStacked: Bool
    public let listWidth: CGFloat
    /// Two for an open book: Easy and Medium on the left page, Hard and Elite
    /// on the right.
    public let pages: Int
    /// A short window closes up the heading and the lines.
    public let isCompact: Bool

    public static func make(size: CGSize, sideBySide: CGFloat, gap: CGFloat) -> DiaryBookLayout {
        let stacked = size.width < sideBySide
        let list: CGFloat = stacked ? size.width : size.width < 780 ? 264 : size.width < 1_120 ? 288 : 330
        let book = stacked ? size.width : size.width - gap - list
        return DiaryBookLayout(isStacked: stacked, listWidth: list, pages: book >= 640 ? 2 : 1,
                               isCompact: size.height < 760)
    }

    /// Every tile the same height. They close up so that what was finished last
    /// shows under them; where even that is not enough they fill the column,
    /// and it is reached by scrolling.
    public static func tileHeight(rows: Int, in height: CGFloat, above: CGFloat, below: CGFloat) -> CGFloat {
        guard rows > 0 else { return tileHeights.lowerBound }
        func share(_ rest: CGFloat) -> CGFloat {
            ((height - rest - tileGap * CGFloat(rows - 1)) / CGFloat(rows)).rounded(.down)
        }
        let withAll = share(above + below)
        let tile = withAll >= tileHeights.lowerBound ? withAll : share(above)
        return min(tileHeights.upperBound, max(tileHeights.lowerBound, tile))
    }
}
