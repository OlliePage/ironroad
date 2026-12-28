import IronroadCore
import SwiftUI

/// The drawn rosette over a count, in a row and in the pill.
struct RecordRosette: View {
    let size: CGFloat

    var body: some View {
        // Its picture is far larger than it is ever shown, so it is made small smoothly.
        Image("PersonalBestRosette").resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
    }
}

/// One line at the very top as a record falls: which it is, and its figure. It
/// comes and goes by itself, moves nothing and takes no tap.
struct RecordPopUp: View {
    static let size = CGSize(width: 378, height: 58)

    let announcement: LiveWorkoutStore.RecordAnnouncement
    let width: CGFloat
    let ended: () -> Void
    @Environment(\.workoutMoment) private var moment
    @Environment(\.celebrationFeedback) private var feedback

    var body: some View {
        TimelineView(.animation(paused: moment != nil)) { timeline in
            pill(moment.map { $0 - RecordPopUpTimeline.afterTap } ?? timeline.date.timeIntervalSince(announcement.startsAt))
        }
        .frame(width: width, height: Self.size.height)
        .allowsHitTesting(false)
        .task(id: announcement.id) {
            guard moment == nil else { return }
            do {
                try await sleep(until: RecordPopUpTimeline.meeting)
                feedback.celebrate(.small)
                try await sleep(until: RecordPopUpTimeline.length)
                ended()
            } catch {
                // Put away before its end.
            }
        }
    }

    private func sleep(until time: TimeInterval) async throws {
        try await Task.sleep(for: .seconds(max(0, announcement.startsAt.addingTimeInterval(time).timeIntervalSinceNow)))
    }

    private func pill(_ time: TimeInterval) -> some View {
        let jump = RecordPopUpTimeline.jump(at: time)
        return HStack(spacing: 10) {
            RecordRosette(size: 36)
                .scaleEffect(1 + 0.22 * jump)
                .rotationEffect(.degrees(-7 * jump))
            Text(WorkoutLogCopy.recordName(announcement.line))
                .font(IronroadStyle.gameFont(size: 24))
                .foregroundStyle(IronroadStyle.cream)
            Spacer(minLength: 0)
            IronroadStyle.numberText(WorkoutLogCopy.recordFigure(announcement.line), size: 32)
                .font(IronroadStyle.gameFont(size: 32))
                .foregroundStyle(IronroadStyle.figure)
        }
        .fixedSize(horizontal: false, vertical: true)
        .lineLimit(1)
        .padding(.leading, 14)
        .padding(.trailing, 22)
        .frame(width: width, height: Self.size.height)
        .background { Capsule().fill(Color(hex: 0x2B2417)).shadow(color: .black.opacity(0.8), radius: 12, y: 8) }
        .overlay { edge(time).padding(-1.5) }
        .overlay(alignment: .topLeading) { spark(time).offset(x: 32, y: 1) }
        .offset(y: -140 * (1 - RecordPopUpTimeline.drop(at: time)))
        .containerIdentifier("train.record.popup")
    }

    /// The light, the line it leaves behind it, and the glow as it meets that.
    private func edge(_ time: TimeInterval) -> some View {
        let drawn = RecordPopUpTimeline.edge(at: time), line = RecordPopUpTimeline.line(at: time)
        func round(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round) }
        return ZStack {
            PillEdge().stroke(Color(hex: 0x6D5A38), lineWidth: 2)
            PillEdge().stroke(IronroadStyle.figure, style: round(11)).opacity(0.85 * RecordPopUpTimeline.glow(at: time))
            if drawn > 0 {
                PillEdge().trim(to: drawn).stroke(TrainPalette.rest, style: round(5)).opacity(line)
                PillEdge().trim(to: drawn).stroke(IronroadStyle.figure, style: round(2.5)).opacity(line)
                if drawn < 1 { PillEdge().trim(from: max(0, drawn - 0.015), to: drawn).stroke(Color(hex: 0xFFFBE0), style: round(6)) }
            }
        }
    }

    @ViewBuilder
    private func spark(_ time: TimeInterval) -> some View {
        let spark = RecordPopUpTimeline.spark(at: time), squares = RecordPopUpTimeline.squares(at: time)
        ZStack {
            if spark > 0 {
                SparkStar().fill(Color(hex: 0xFFF6C8), style: FillStyle(antialiased: false))
                    .frame(width: 42, height: 42)
                    .scaleEffect(0.1 + 1.05 * spark)
                    .opacity(min(1, spark * 2))
            }
            if squares.opacity > 0 {
                ForEach(Self.squares.indices, id: \.self) { index in
                    IronroadStyle.figure.frame(width: 5, height: 5)
                        .offset(x: Self.squares[index].width * squares.out, y: Self.squares[index].height * squares.out)
                }
                .opacity(squares.opacity)
            }
        }
        // Around a point, whatever is drawn there.
        .frame(width: 0, height: 0)
    }

    private static let squares = [CGSize(width: -24, height: -14), .init(width: -13, height: -25), .init(width: 12, height: -27),
                                  .init(width: 27, height: -16), .init(width: 31, height: 7), .init(width: -27, height: 9)]
}

/// The pill's edge from above the rosette, clockwise.
private struct PillEdge: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.height / 2
        return Path { path in
            path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
            path.addArc(center: CGPoint(x: rect.maxX - radius, y: rect.midY), radius: radius, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
            path.addArc(center: CGPoint(x: rect.minX + radius, y: rect.midY), radius: radius, startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
            path.closeSubpath()
        }
    }
}

/// The board's spark, on its grid of 26 by 26: a cross that swells to its middle.
private struct SparkStar: Shape {
    func path(in rect: CGRect) -> Path {
        let cell = rect.width / 52
        let bars = [CGRect(x: 24, y: 0, width: 4, height: 52), CGRect(x: 0, y: 22, width: 52, height: 4), CGRect(x: 22, y: 14, width: 8, height: 20),
                    CGRect(x: 18, y: 18, width: 16, height: 12), CGRect(x: 14, y: 20, width: 24, height: 8)]
        return Path { path in
            for bar in bars {
                path.addRect(CGRect(x: rect.minX + bar.minX * cell, y: rect.minY + bar.minY * cell, width: bar.width * cell, height: bar.height * cell))
            }
        }
    }
}
