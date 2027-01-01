import SwiftUI

/// The sizes the boards give a workout's page: `Main` on iPhone, `PadSet` on an
/// iPad on its side, `PadTrainPortrait` on one held upright, and
/// `PadTrainNarrow` in a window with room for one column.
struct SetTableSizes {
    // The total and its road.
    private(set) var total: CGFloat
    let last: CGFloat
    let road: CGFloat, marker: CGFloat, markerIcon: CGFloat, markerEdge: CGFloat, tick: CGSize
    /// How far the last level's ring reaches past the end of the road.
    /// Last time's tick stands where last time ended, and on a short road only
    /// this keeps a ring off it.
    let ringPast: CGFloat
    /// From the total to the road, and from the road to what follows.
    let roadGaps: (above: CGFloat, below: CGFloat)
    // The exercise's name, where no list says it.
    let picture: CGFloat, name: CGFloat, rest: CGFloat
    // The rows.
    let head: CGFloat, headText: CGFloat
    var row: CGFloat
    var rowGap: CGFloat
    let inset: CGFloat, trailing: CGFloat, columnGap: CGFloat
    let block: CGFloat, blockCorner: CGFloat, blockText: CGFloat, blockGap: CGFloat
    /// The boards' × is of a taller face, and its line stands lower than the others.
    let timesDrop: CGFloat
    let lastColumn: CGFloat, lastText: CGFloat
    let loadColumn: CGFloat, countColumn: CGFloat
    let figure: CGFloat, xp: CGFloat

    /// A narrow table has a column inside the log. A wide iPad gives Rook
    /// a separate log beside it. Neither changes the player's picker.
    private(set) var inlineRook = false
    private(set) var rookColumn: CGFloat = 0
    var rookSpace: CGFloat { rookColumn > 0 ? rookColumn + 10 : 0 }

    var rivalPanelGap: CGFloat { inlineRook && row < 42 ? 16 : 0 }

    func withRook() -> Self {
        var result = self
        result.inlineRook = true
        if block == Self.phone.block {
            // The shorter logged rows leave room to separate the active set.
            result.total = 34
            result.tickColumn = 22
            result.row = 36
            result.rowGap = 3
        }
        return result
    }

    func withRookColumn(width: CGFloat) -> Self {
        var result = self
        result.inlineRook = false
        result.rookColumn = width
        // Reclaim the blank space around the picker for the paired rows.
        // Leave the weight, marker clearance and rep buttons at full size.
        result.panelPadding.top = 8
        result.panelPadding.bottom = 8
        result.panel = weight.height + stripTop + cell.height + 16
        return result
    }

    var nextCardPadding: EdgeInsets {
        guard rookColumn > 0 else { return nextPadding }
        return EdgeInsets(top: 8, leading: nextPadding.leading, bottom: 8, trailing: nextPadding.trailing)
    }

    /// The next lift has no rep strip. A long name can still grow the card.
    var nextCardHeight: CGFloat {
        guard rookColumn > 0 else { return panel - 12 }
        return nextPicture + nextButton + nextCardPadding.top + nextCardPadding.bottom
    }

    private(set) var tickColumn: CGFloat
    let tickGap: CGFloat, checkPlace: Alignment, check: CGSize, checkLine: CGFloat
    let addHeight: CGFloat, addText: CGFloat
    // The set in hand.
    var panel: CGFloat, panelPadding: EdgeInsets
    let panelCorner: CGFloat, panelGap: CGFloat
    let weight: CGSize, weightText: CGFloat, weightCorner: CGFloat, weightGap: CGFloat, chevron: CGSize, chevronLine: CGFloat
    let cell: CGSize, cellGap: CGFloat, cellCorner: CGFloat, cellText: CGFloat, cellXP: CGFloat, cellFoot: CGFloat, aimLift: CGFloat
    let aimEdge: CGFloat, stripTop: CGFloat
    /// The rosette on the strip, how far it stands over its cell, and in a finished row.
    let rosette: (strip: CGFloat, over: CGFloat, row: CGFloat)
    // The cards that stand in its place.
    let cardPadding: EdgeInsets, doneFoot: CGFloat, nextPadding: EdgeInsets, cardTitle: CGFloat, distance: CGFloat, clock: CGFloat, cardFacts: CGFloat, factsDrop: CGFloat
    let button: CGFloat, buttonText: CGFloat, finishText: CGFloat, nextButton: CGFloat, nextPicture: CGFloat
    // The plate of XP that rises from a row.
    let plate: CGFloat, platePadding: CGFloat, plateCorner: CGFloat, plateText: CGFloat, plateInset: CGFloat
    /// A hold, in the set's own panel.
    let hold: HoldPanelSizes

    static let phone = SetTableSizes(
        total: 38, last: 20, road: 6, marker: 32, markerIcon: 24, markerEdge: 2, tick: CGSize(width: 2, height: 12), ringPast: 8, roadGaps: (20, 21),
        picture: 60, name: 30, rest: 20,
        head: 24, headText: 17, row: 42, rowGap: 2, inset: 10, trailing: 4, columnGap: 4,
        block: 32, blockCorner: 7, blockText: 23, blockGap: 9,
        timesDrop: 1.5, lastColumn: 77, lastText: 20, loadColumn: 70, countColumn: 58, figure: 25, xp: 26,
        tickColumn: 32, tickGap: 0, checkPlace: .trailing, check: CGSize(width: 18, height: 14), checkLine: 3, addHeight: 52, addText: 20,
        panel: 164, panelPadding: EdgeInsets(top: 10, leading: 10, bottom: 14, trailing: 10), panelCorner: 10, panelGap: 4,
        weight: CGSize(width: 95, height: 36), weightText: 25, weightCorner: 7, weightGap: 8, chevron: CGSize(width: 12, height: 8), chevronLine: 2,
        cell: CGSize(width: 56, height: 82), cellGap: 5, cellCorner: 8, cellText: 32, cellXP: 16, cellFoot: 6, aimLift: 1, aimEdge: 2, stripTop: 18, rosette: (30, 15, 28),
        cardPadding: EdgeInsets(top: 0, leading: 18, bottom: 20, trailing: 18), doneFoot: 20, nextPadding: EdgeInsets(top: 2, leading: 18, bottom: 14, trailing: 18), cardTitle: 34, distance: 58, clock: 66, cardFacts: 26, factsDrop: 1.6,
        button: 66, buttonText: 24, finishText: 28, nextButton: 58, nextPicture: 58,
        plate: 42, platePadding: 15, plateCorner: 9, plateText: 32, plateInset: 68,
        hold: .phone)

    static let pad = SetTableSizes(
        total: 54, last: 26, road: 8, marker: 46, markerIcon: 34, markerEdge: 3, tick: CGSize(width: 3, height: 16), ringPast: 0, roadGaps: (12, 22),
        picture: 72, name: 34, rest: 22,
        head: 34, headText: 20, row: 54, rowGap: 3, inset: 18, trailing: 18, columnGap: 12,
        block: 46, blockCorner: 10, blockText: 32, blockGap: 0,
        timesDrop: 2, lastColumn: 130, lastText: 25, loadColumn: 120, countColumn: 100, figure: 36, xp: 34,
        tickColumn: 76, tickGap: 10, checkPlace: .center, check: CGSize(width: 26, height: 20), checkLine: 4, addHeight: 54, addText: 26,
        panel: 206, panelPadding: EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16), panelCorner: 12, panelGap: 0,
        weight: CGSize(width: 158, height: 48), weightText: 32, weightCorner: 9, weightGap: 10, chevron: CGSize(width: 16, height: 10), chevronLine: 2.5,
        cell: CGSize(width: 78, height: 102), cellGap: 8, cellCorner: 10, cellText: 44, cellXP: 20, cellFoot: 16, aimLift: 0, aimEdge: 3, stripTop: 26, rosette: (42, 20, 40),
        cardPadding: EdgeInsets(top: 0, leading: 24, bottom: 22, trailing: 24), doneFoot: 28, nextPadding: EdgeInsets(top: 14, leading: 24, bottom: 20, trailing: 24), cardTitle: 44, distance: 78, clock: 88, cardFacts: 32, factsDrop: 3,
        button: 78, buttonText: 34, finishText: 34, nextButton: 78, nextPicture: 72,
        plate: 60, platePadding: 20, plateCorner: 12, plateText: 46, plateInset: 101,
        hold: .pad)

    static let upright = SetTableSizes(
        total: 44, last: 21, road: 6, marker: 34, markerIcon: 25, markerEdge: 2, tick: CGSize(width: 3, height: 14), ringPast: 8, roadGaps: (12, 18),
        picture: 72, name: 34, rest: 22,
        head: 30, headText: 18, row: 54, rowGap: 3, inset: 10, trailing: 10, columnGap: 8,
        block: 42, blockCorner: 9, blockText: 29, blockGap: 0,
        timesDrop: 1.5, lastColumn: 70, lastText: 20, loadColumn: 68, countColumn: 52, figure: 31, xp: 29,
        tickColumn: 32, tickGap: 0, checkPlace: .center, check: CGSize(width: 20, height: 16), checkLine: 3, addHeight: 50, addText: 22,
        panel: 204, panelPadding: EdgeInsets(top: 14, leading: 10, bottom: 18, trailing: 10), panelCorner: 12, panelGap: 3,
        weight: CGSize(width: 110, height: 46), weightText: 30, weightCorner: 9, weightGap: 9, chevron: CGSize(width: 16, height: 10), chevronLine: 2.5,
        cell: CGSize(width: 62, height: 102), cellGap: 6, cellCorner: 10, cellText: 40, cellXP: 18, cellFoot: 18, aimLift: 0, aimEdge: 3, stripTop: 24, rosette: (38, 17, 36),
        cardPadding: EdgeInsets(top: 0, leading: 18, bottom: 20, trailing: 18), doneFoot: 20, nextPadding: EdgeInsets(top: 12, leading: 18, bottom: 18, trailing: 18), cardTitle: 40, distance: 66, clock: 76, cardFacts: 28, factsDrop: 2.5,
        button: 72, buttonText: 30, finishText: 30, nextButton: 68, nextPicture: 64,
        plate: 52, platePadding: 17, plateCorner: 10, plateText: 40, plateInset: 88,
        hold: .upright)

    static let narrow = SetTableSizes(
        total: 54, last: 26, road: 8, marker: 46, markerIcon: 34, markerEdge: 3, tick: CGSize(width: 3, height: 16), ringPast: 17, roadGaps: (12, 18),
        picture: 72, name: 34, rest: 22,
        head: 30, headText: 20, row: 44, rowGap: 3, inset: 14, trailing: 14, columnGap: 12,
        block: 38, blockCorner: 9, blockText: 27, blockGap: 0,
        timesDrop: 1.5, lastColumn: 110, lastText: 23, loadColumn: 100, countColumn: 90, figure: 31, xp: 30,
        tickColumn: 50, tickGap: 8, checkPlace: .center, check: CGSize(width: 24, height: 19), checkLine: 4, addHeight: 46, addText: 22,
        panel: 184, panelPadding: EdgeInsets(top: 14, leading: 14, bottom: 18, trailing: 14), panelCorner: 12, panelGap: 3,
        weight: CGSize(width: 142, height: 46), weightText: 30, weightCorner: 9, weightGap: 9, chevron: CGSize(width: 16, height: 10), chevronLine: 2.5,
        cell: CGSize(width: 66, height: 92), cellGap: 7, cellCorner: 10, cellText: 40, cellXP: 18, cellFoot: 13, aimLift: 0, aimEdge: 3, stripTop: 14, rosette: (32, 13, 33),
        cardPadding: EdgeInsets(top: 0, leading: 22, bottom: 20, trailing: 22), doneFoot: 20, nextPadding: EdgeInsets(top: 10, leading: 22, bottom: 16, trailing: 22), cardTitle: 40, distance: 70, clock: 80, cardFacts: 30, factsDrop: 2.5,
        button: 72, buttonText: 30, finishText: 30, nextButton: 72, nextPicture: 72,
        plate: 60, platePadding: 20, plateCorner: 12, plateText: 46, plateInset: 92,
        hold: .narrow)

    /// By the room the sets have and nothing else, so a window made narrow
    /// changes sizes and not places.
    static func make(isPad: Bool, columns: Int, work: CGFloat) -> SetTableSizes {
        guard isPad else { return .phone }
        // A window as narrow as a phone may still have the iPad's tabs.
        if columns == 1 { return work < 480 ? .phone : .narrow }
        return work < 680 ? .upright : .pad
    }

    /// The finished rows a little lower, where that is all it takes to keep
    /// every one of them whole above the set in hand while the rest bar stands.
    func fitting(finished: Int, in height: CGFloat, showingNext: Bool = false) -> SetTableSizes {
        guard finished > 0 else { return self }
        let count = CGFloat(finished)
        // The next card has two points above it and eight below.
        let reserved = showingNext && rookColumn > 0 ? nextCardHeight + 10 : panel + panelGap
        let room = (height - reserved) / count - rowGap
        let minimum = block + 2
        guard room >= minimum else { return self }
        // In the two logs, leave room for Add a set and the scroll footer.
        // Otherwise the last tap can slide both first rows under the headings.
        let footer = rookColumn > 0 ? addHeight + 12 : 0
        let available = max(minimum, room - footer / count)
        guard available < row else { return self }
        var fitted = self
        fitted.row = available.rounded(.down)
        return fitted
    }

    /// Where the set in hand stands in less room than it is high, while its weight
    /// is typed: from just over the weight's button to under the XP of the counts,
    /// which follows every key. Nil where not even that fits. The card says the
    /// weight, so the counts are then what is kept.
    func typingWeight(in height: CGFloat) -> UnitPoint? {
        let over = panelPadding.top - 2, xpFoot = panel - panelPadding.bottom - cellFoot
        guard height < panel, height >= xpFoot - over else { return nil }
        return UnitPoint(x: 0.5, y: min(1, over / (panel - height)))
    }
}

extension TrainPalette {
    /// The set in hand, on its framed panel, and the wells cut into it.
    static let panel = Color(hex: 0x241D13)
    static let well = Color(hex: 0x0E0C07)
    static let wellEdge = Color(hex: 0x3C3323)
    static let blockEdge = Color(hex: 0x4A3F2C)
    /// Panels and the rest bar along the foot.
    static let foot = Color(hex: 0x1C170F)
    static let logged = Color(hex: 0x1B3421)
    static let flash = Color(hex: 0x3F9A58)
    static let loggedBlock = Color(hex: 0x12261A)
    static let loggedBlockEdge = Color(hex: 0x33543C)
    static let loggedLast = Color(hex: 0x8FA58F)
    static let good = IronroadStyle.progress
    static let toDo = Color(hex: 0x6D6450)
    static let toDoBlock = Color(hex: 0x8D8264)
    static let heads = IronroadStyle.header
    static let line = Color(hex: 0x2F281C)
    static let roadGround = Color(hex: 0x2B251A)
    static let rest = IronroadStyle.amber
    static let failure = Color(hex: 0xE8604A)
    static let drop = Color(hex: 0x6FB4E8)

    /// The colour of a set's block by its kind.
    static func mark(_ kind: String) -> Color {
        switch kind {
        case "warmup": rest
        case "failure": failure
        case "dropset": drop
        default: IronroadStyle.cream
        }
    }
}

/// A dark button with a thin bronze edge, the second to the gold one.
struct TrainQuietButtonStyle: ButtonStyle {
    var width: CGFloat? = nil
    let height: CGFloat
    let text: CGFloat
    var colour = IronroadStyle.cream

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        configuration.label
            .font(IronroadStyle.gameFont(size: text))
            .foregroundStyle(colour)
            .frame(maxWidth: width ?? .infinity, minHeight: height, maxHeight: height)
            .background { shape.fill(TrainPalette.quiet).overlay { shape.strokeBorder(TrainPalette.quietEdge) } }
            .brightness(configuration.isPressed ? 0.08 : 0)
            .contentShape(shape)
    }
}

/// The green tick of a logged set and of the kind a set already is.
struct TrainCheck: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
    }
}

struct TrainChevron: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
    }
}
