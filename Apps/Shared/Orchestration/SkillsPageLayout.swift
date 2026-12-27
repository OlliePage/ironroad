import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the parts of the iPad's Skills page stand, from the size of the page
/// and nothing else.
struct SkillsPageLayout: Equatable, Sendable {
    enum Arrangement: Sendable {
        /// The grid, the skill and its record side by side.
        case threeColumns
        /// The grid across the top, five to a row, with the other two below.
        case gridAbove
        /// Too short for the grid above and too narrow for three: the record
        /// opens over the skill.
        case gridBeside
    }

    /// How much room the parts have. It sets the size of pictures and padding.
    enum Room: Int, Comparable, Sendable {
        case tight, middle, roomy
        static func < (one: Room, other: Room) -> Bool { one.rawValue < other.rawValue }
    }

    enum Move: Sendable { case left, right, up, down }

    static let skillCount = 15
    static let tileGap: CGFloat = 6
    static let powerRowHeight: CGFloat = 32
    /// Below this a tile's name and level would touch, so the grid scrolls.
    static let shortestTile: CGFloat = 72

    let arrangement: Arrangement
    let room: Room
    let columnGap: CGFloat
    /// Between the cards of the skill's own column.
    let cardGap: CGFloat
    let tilesPerRow: Int
    let tile: CGSize
    let totalHeight: CGFloat
    let gridWidth: CGFloat
    let skillWidth: CGFloat
    private let size: CGSize

    /// `size` is the page without the margin the shell fades under its foot.
    init(size: CGSize) {
        let width = max(0, size.width), height = max(0, size.height)
        let arrangement: Arrangement = width >= 960 ? .threeColumns
            : height >= max(780, width * 1.05) ? .gridAbove : .gridBeside
        let measure = arrangement == .gridAbove ? width : height
        let room: Room = arrangement == .gridAbove
            ? (measure >= 800 ? .roomy : measure >= 640 ? .middle : .tight)
            : (measure >= 800 ? .roomy : measure >= 620 ? .middle : .tight)
        self.size = CGSize(width: width, height: height)
        self.arrangement = arrangement
        self.room = room
        columnGap = arrangement == .gridAbove && room == .tight ? 12 : arrangement == .gridBeside ? 14 : 18
        cardGap = room == .roomy ? 16 : room == .middle ? 12 : 9
        totalHeight = room == .roomy ? 36 : room == .middle ? 30 : 28

        switch arrangement {
        case .threeColumns:
            gridWidth = min(560, (324 + (width - 971) * 0.395).rounded())
            skillWidth = min(520, (306 + (width - 971) * 0.354).rounded())
        case .gridAbove:
            gridWidth = width
            skillWidth = ((width - columnGap) * 0.49).rounded()
        case .gridBeside:
            gridWidth = min(340, max(230, (width * 0.45).rounded()))
            skillWidth = max(0, width - gridWidth - columnGap)
        }

        tilesPerRow = arrangement == .gridAbove ? 5 : 3
        let columns = CGFloat(tilesPerRow), rows = (CGFloat(Self.skillCount) / columns).rounded(.up)
        let tileWidth = max(0, (gridWidth - (columns - 1) * Self.tileGap) / columns)
        let filling = (height - Self.powerRowHeight - totalHeight - 14 - (rows - 1) * Self.tileGap) / rows
        tile = CGSize(width: tileWidth, height: arrangement == .gridAbove
            ? (room == .roomy ? 96 : room == .middle ? 91 : 88)
            : max(Self.shortestTile, filling.rounded(.down)))
    }

    struct Frames: Equatable, Sendable {
        let grid: CGRect
        /// All the page has beside the grid, or beneath it.
        let beside: CGRect
        /// The two columns that stand there, where there is room for both.
        let skill: CGRect
        let record: CGRect
    }

    /// `gridHeight` is what the grid takes where it stands above the rest.
    func frames(gridHeight: CGFloat) -> Frames {
        let isAbove = arrangement == .gridAbove
        let grid = CGRect(x: 0, y: 0, width: gridWidth, height: isAbove ? min(gridHeight, size.height) : size.height)
        let left = isAbove ? 0 : grid.maxX + columnGap, top = isAbove ? grid.maxY + columnGap : 0
        let beside = CGRect(x: left, y: top, width: max(0, size.width - left), height: max(0, size.height - top))
        let skill = CGRect(x: left, y: top, width: skillWidth, height: beside.height)
        return Frames(grid: grid, beside: beside, skill: skill,
                      record: CGRect(x: skill.maxX + columnGap, y: top,
                                     width: max(0, size.width - skill.maxX - columnGap), height: beside.height))
    }

    /// A picture that clears the tile's name above it, its level beside it and
    /// the bar under it.
    var tileIcon: CGFloat { min(64, tile.height - 28, (tile.width * 0.45).rounded(.down)) }
    var tileName: CGFloat { tile.width >= 130 ? 19 : 16 }
    var tileLevel: CGFloat { tile.width >= 130 ? 23 : 20 }

    /// The skill's name and its level do not fit beside the picture and the bar.
    var stacksHero: Bool { skillWidth < 300 }

    /// The least height of the chart's own drawing. It grows into spare room.
    var chartHeight: CGFloat {
        switch (arrangement, room) {
        case (.gridAbove, .roomy): 73
        case (_, .roomy): 118
        case (_, .middle): 64
        case (_, .tight): 36
        }
    }

    /// Exercise pictures are drawn on a 32-point grid, so nothing between.
    var liftPicture: CGFloat { room == .tight ? 32 : 64 }
    var historyPicture: CGFloat { room == .roomy ? 64 : 32 }

    /// The tile an arrow key moves to, or nil at the edge.
    static func neighbour(of index: Int, _ move: Move, tilesPerRow: Int, count: Int) -> Int? {
        guard index >= 0, index < count, tilesPerRow > 0 else { return nil }
        let column = index % tilesPerRow
        let next: Int
        switch move {
        case .left: next = column > 0 ? index - 1 : -1
        case .right: next = column < tilesPerRow - 1 ? index + 1 : -1
        case .up: next = index - tilesPerRow
        case .down: next = index + tilesPerRow
        }
        return next >= 0 && next < count ? next : nil
    }
}
