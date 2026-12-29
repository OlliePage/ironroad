import IronroadCore
import SwiftUI

/// The drawn rosette, on a record's own page and beside the figure that would be one.
struct WatchRosette: View {
    let side: CGFloat

    var body: some View {
        // Its picture is larger than it is ever shown, so it is made small smoothly.
        Image("WatchRosette").resizable().interpolation(.high).scaledToFit().frame(width: side, height: side)
    }
}

/// The set just logged beat a record: which one, and its figure. A light goes
/// once round the screen's edge, and the page leaves by itself.
struct WatchRecordScreen: View {
    let record: WatchTrain.Record
    /// A board's photograph is of one moment.
    let time: (Date) -> Date

    var body: some View {
        WatchTrainPage { scale in
            WatchTrainGlow(scale: scale)
            WatchRosette(side: scale(78)).placed(scale, 65, 34, 78, 78)
            IronroadStyle.numberText(WorkoutLogCopy.recordFigure(record.line), size: scale(60))
                .foregroundStyle(WatchTrainColour.figure).outlined(scale(2))
                .lineLimit(1).minimumScaleFactor(0.5)
                .fixedSize(horizontal: false, vertical: true)
                .placed(scale, 8, 124, 192, 48)
            Text(WorkoutLogCopy.recordName(record.line))
                .font(IronroadStyle.gameFont(size: scale(21)))
                .foregroundStyle(WatchTrainColour.cream)
                .lineLimit(1).minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .placed(scale, 8, 180, 192, 26)
            TimelineView(.animation) { moment in
                WatchEdgeLight(time: time(moment.date).timeIntervalSince(record.since), scale: scale)
            }
        }
        .containerIdentifier("watch.train.record")
    }
}

/// A light that goes once round the screen's edge, for a record in gold and for a medal in its own metal.
struct WatchEdgeLight: View {
    /// Seconds since it set off: it leaves the top, meets its own tail at 1.7, sparks beside the prize, and has gone by 3.
    let time: TimeInterval
    /// Its glow and its middle, and the wider line under them.
    var bright = WatchTrainColour.figure, wide = WatchTrainColour.amber
    /// Where the spark stands on the board. Nil has none.
    var spark: CGPoint? = CGPoint(x: 112, y: 28)
    let scale: WatchBoardScale

    var body: some View {
        typealias Moments = RecordPopUpTimeline
        let way = Moments.part(time, from: 0.15, for: 1.5), drawn = way <= 0 ? 0 : way >= 1 ? 1 : SetHitMotion.bezier(way, 0.5, 0.05, 0.35, 1)
        let line = 1 - Moments.part(time, from: 2.32, for: 0.56), closing = Moments.part(time, from: 1.6, for: 0.8)
        let glow = Moments.frames(Moments.part(time, from: 1.64, for: 1), [(0, 0), (0.28, 0.75), (1, 0)])
        let edge = WatchEdgePath(corner: scale(42))
        func round(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: scale(width), lineCap: .round) }
        return ZStack(alignment: .topLeading) {
            ZStack {
                edge.stroke(bright, style: round(12)).opacity(glow)
                if drawn > 0, line > 0 {
                    edge.trim(from: 0, to: drawn).stroke(wide, style: round(6)).opacity(line)
                    edge.trim(from: 0, to: drawn).stroke(bright, style: round(3)).opacity(line)
                    if drawn < 1 { edge.trim(from: max(0, drawn - 0.012), to: drawn).stroke(Color(hex: 0xFFFBE0), style: round(6)) }
                }
            }
            .padding(scale(3))
            .frame(width: scale.size.width, height: scale.size.height)
            if let spark {
                SparkStar().fill(Color(hex: 0xFFF6C8), style: FillStyle(antialiased: false))
                    .scaleEffect(Moments.frames(closing, [(0, 0.1), (0.3, 1.2), (0.6, 1), (1, 0.2)]))
                    .opacity(Moments.frames(closing, [(0, 0), (0.3, 1), (0.6, 1), (1, 0)]))
                    .placed(scale, spark.x, spark.y, 34, 34)
            }
        }
        .allowsHitTesting(false)
    }
}
