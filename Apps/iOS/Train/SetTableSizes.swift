import SwiftUI

/// The sizes the boards give a workout's page: `Main` on iPhone, `PadSet` on an
/// iPad on its side, `PadTrainPortrait` on one held upright, and
/// `PadTrainNarrow` in a window with room for one column.
struct SetTableSizes {
    // The total and its road.
    let total: CGFloat, last: CGFloat
    let road: CGFloat, marker: CGFloat, markerIcon: CGFloat, markerEdge: CGFloat, tick: CGSize
    /// From the total to the road, and from the road to what follows.
    let roadGaps: (above: CGFloat, below: CGFloat)
    // The exercise's name, where no list says it.
    let picture: CGFloat, name: CGFloat, rest: CGFloat
    // The rows.
    let head: CGFloat, headText: CGFloat
    let row: CGFloat, rowGap: CGFloat, inset: CGFloat, columnGap: CGFloat
    let block: CGFloat, blockCorner: CGFloat, blockText: CGFloat, blockGap: CGFloat
    let lastColumn: CGFloat, lastText: CGFloat, loadColumn: CGFloat, countColumn: CGFloat, figure: CGFloat, xp: CGFloat
    let tickColumn: CGFloat, tickGap: CGFloat, check: CGSize, checkLine: CGFloat
    let addHeight: CGFloat, addText: CGFloat
    // The set in hand.
    let panel: CGFloat, panelPadding: EdgeInsets, panelCorner: CGFloat
    let weight: CGSize, weightCorner: CGFloat
    let cell: CGSize, cellGap: CGFloat, cellCorner: CGFloat, cellText: CGFloat, cellXP: CGFloat, cellFoot: CGFloat
    let aimEdge: CGFloat, stripTop: CGFloat
    // The cards that stand in its place.
    let cardPadding: EdgeInsets, nextPadding: EdgeInsets, cardTitle: CGFloat, distance: CGFloat, clock: CGFloat, cardFacts: CGFloat
    let button: CGFloat, buttonText: CGFloat, finishText: CGFloat, nextButton: CGFloat, nextPicture: CGFloat
    // The plate of XP that rises from a row.
    let plate: CGFloat, plateText: CGFloat, plateInset: CGFloat

    static let phone = SetTableSizes(
        total: 38, last: 20, road: 6, marker: 32, markerIcon: 24, markerEdge: 2, tick: CGSize(width: 2, height: 12), roadGaps: (21, 21),
        picture: 60, name: 30, rest: 20,
        head: 24, headText: 17, row: 42, rowGap: 2, inset: 10, columnGap: 4,
        block: 32, blockCorner: 7, blockText: 23, blockGap: 9,
        lastColumn: 77, lastText: 20, loadColumn: 70, countColumn: 58, figure: 25, xp: 26,
        tickColumn: 32, tickGap: 0, check: CGSize(width: 18, height: 14), checkLine: 3, addHeight: 52, addText: 20,
        panel: 164, panelPadding: EdgeInsets(top: 9, leading: 10, bottom: 14, trailing: 10), panelCorner: 10,
        weight: CGSize(width: 96, height: 36), weightCorner: 7,
        cell: CGSize(width: 56, height: 82), cellGap: 5, cellCorner: 8, cellText: 32, cellXP: 16, cellFoot: 8, aimEdge: 2, stripTop: 18,
        cardPadding: EdgeInsets(top: 0, leading: 18, bottom: 20, trailing: 18), nextPadding: EdgeInsets(top: 8, leading: 18, bottom: 14, trailing: 18), cardTitle: 34, distance: 58, clock: 66, cardFacts: 26,
        button: 66, buttonText: 24, finishText: 28, nextButton: 58, nextPicture: 58,
        plate: 42, plateText: 32, plateInset: 68)

    static let pad = SetTableSizes(
        total: 54, last: 26, road: 8, marker: 46, markerIcon: 34, markerEdge: 3, tick: CGSize(width: 3, height: 16), roadGaps: (12, 22),
        picture: 72, name: 34, rest: 22,
        head: 34, headText: 20, row: 54, rowGap: 3, inset: 18, columnGap: 12,
        block: 46, blockCorner: 10, blockText: 32, blockGap: 0,
        lastColumn: 130, lastText: 25, loadColumn: 120, countColumn: 100, figure: 36, xp: 34,
        tickColumn: 76, tickGap: 10, check: CGSize(width: 26, height: 20), checkLine: 4, addHeight: 54, addText: 26,
        panel: 206, panelPadding: EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16), panelCorner: 12,
        weight: CGSize(width: 158, height: 48), weightCorner: 9,
        cell: CGSize(width: 78, height: 102), cellGap: 8, cellCorner: 10, cellText: 44, cellXP: 20, cellFoot: 16, aimEdge: 3, stripTop: 26,
        cardPadding: EdgeInsets(top: 0, leading: 24, bottom: 22, trailing: 24), nextPadding: EdgeInsets(top: 14, leading: 24, bottom: 20, trailing: 24), cardTitle: 44, distance: 78, clock: 88, cardFacts: 32,
        button: 78, buttonText: 34, finishText: 34, nextButton: 78, nextPicture: 72,
        plate: 60, plateText: 46, plateInset: 101)

    static let upright = SetTableSizes(
        total: 44, last: 21, road: 6, marker: 34, markerIcon: 25, markerEdge: 2, tick: CGSize(width: 3, height: 14), roadGaps: (12, 18),
        picture: 72, name: 34, rest: 22,
        head: 30, headText: 18, row: 54, rowGap: 3, inset: 10, columnGap: 8,
        block: 42, blockCorner: 9, blockText: 29, blockGap: 0,
        lastColumn: 70, lastText: 20, loadColumn: 68, countColumn: 52, figure: 31, xp: 29,
        tickColumn: 32, tickGap: 0, check: CGSize(width: 20, height: 16), checkLine: 3, addHeight: 50, addText: 22,
        panel: 204, panelPadding: EdgeInsets(top: 12, leading: 10, bottom: 12, trailing: 10), panelCorner: 12,
        weight: CGSize(width: 110, height: 46), weightCorner: 9,
        cell: CGSize(width: 62, height: 102), cellGap: 6, cellCorner: 10, cellText: 40, cellXP: 18, cellFoot: 18, aimEdge: 3, stripTop: 24,
        cardPadding: EdgeInsets(top: 0, leading: 18, bottom: 20, trailing: 18), nextPadding: EdgeInsets(top: 12, leading: 18, bottom: 18, trailing: 18), cardTitle: 40, distance: 66, clock: 76, cardFacts: 28,
        button: 72, buttonText: 30, finishText: 30, nextButton: 68, nextPicture: 64,
        plate: 52, plateText: 40, plateInset: 88)

    static let narrow = SetTableSizes(
        total: 54, last: 26, road: 8, marker: 46, markerIcon: 34, markerEdge: 3, tick: CGSize(width: 3, height: 16), roadGaps: (12, 18),
        picture: 72, name: 34, rest: 22,
        head: 30, headText: 20, row: 44, rowGap: 3, inset: 14, columnGap: 12,
        block: 38, blockCorner: 9, blockText: 27, blockGap: 0,
        lastColumn: 110, lastText: 23, loadColumn: 100, countColumn: 90, figure: 31, xp: 30,
        tickColumn: 50, tickGap: 8, check: CGSize(width: 24, height: 19), checkLine: 4, addHeight: 46, addText: 22,
        panel: 184, panelPadding: EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14), panelCorner: 12,
        weight: CGSize(width: 141, height: 46), weightCorner: 9,
        cell: CGSize(width: 66, height: 92), cellGap: 7, cellCorner: 10, cellText: 40, cellXP: 18, cellFoot: 13, aimEdge: 3, stripTop: 14,
        cardPadding: EdgeInsets(top: 0, leading: 22, bottom: 20, trailing: 22), nextPadding: EdgeInsets(top: 10, leading: 22, bottom: 16, trailing: 22), cardTitle: 40, distance: 70, clock: 80, cardFacts: 30,
        button: 72, buttonText: 30, finishText: 30, nextButton: 72, nextPicture: 72,
        plate: 60, plateText: 46, plateInset: 92)

    /// By the room the sets have and nothing else, so a window made narrow
    /// changes sizes and not places.
    static func make(isPad: Bool, columns: Int, work: CGFloat) -> SetTableSizes {
        guard isPad else { return .phone }
        // A window as narrow as a phone may still have the iPad's tabs.
        if columns == 1 { return work < 480 ? .phone : .narrow }
        return work < 680 ? .upright : .pad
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
    static let good = Color(hex: 0x4CE887)
    static let toDo = Color(hex: 0x6D6450)
    static let toDoBlock = Color(hex: 0x8D8264)
    static let heads = Color(hex: 0x8F8468)
    static let line = Color(hex: 0x2F281C)
    static let roadGround = Color(hex: 0x2B251A)
    static let rest = Color(hex: 0xE8A33D)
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
