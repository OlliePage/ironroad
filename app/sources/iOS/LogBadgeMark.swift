import IronroadCore
import SwiftUI

/// The app a workout came from: Ironroad's own icon, or a plain white square
/// with Apple Health's heart or Hevy's name, as the boards draw them.
struct LogBadgeMark: View {
    let badge: LogBadge
    var size: CGFloat = 28

    var body: some View {
        Group {
            switch badge {
            case .ironroad:
                Image("IronroadMark").resizable().interpolation(.high)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: Self.radius(size)))
            case .hevy:
                HevyMark(size: size)
            case .health:
                BadgeHeart()
                    .fill(Color(hex: 0xFF2D55))
                    .frame(width: size * 0.557, height: size * 0.529)
                    .frame(width: size, height: size)
                    .background(.white, in: RoundedRectangle(cornerRadius: Self.radius(size)))
            }
        }
        .accessibilityIdentifier("workout.badge.\(badge.rawValue)")
    }

    /// 7 points at the Log's 28, 8 at TRAIN's 34 and 12 at the 50 of the board Choice.
    static func radius(_ size: CGFloat) -> CGFloat { (size * 0.24).rounded() }
}

/// The boards' heart, on their grid of 46 by 42.
private struct BadgeHeart: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 23, y: 40))
            path.addCurve(to: CGPoint(x: 2, y: 13), control1: CGPoint(x: 9, y: 30), control2: CGPoint(x: 2, y: 22))
            path.addArc(center: CGPoint(x: 13, y: 12.6), radius: 11, startAngle: .degrees(178), endAngle: .degrees(335.4), clockwise: false)
            path.addArc(center: CGPoint(x: 33, y: 12.6), radius: 11, startAngle: .degrees(204.6), endAngle: .degrees(362), clockwise: false)
            path.addCurve(to: CGPoint(x: 23, y: 40), control1: CGPoint(x: 44, y: 22), control2: CGPoint(x: 37, y: 30))
            path.closeSubpath()
        }
        .applying(CGAffineTransform(scaleX: rect.width / 46, y: rect.height / 42))
    }
}

extension WorkoutSummaryPayload {
    /// A detail read supersedes the list even if a newer app sent an unfamiliar source.
    /// Keep the original receipt intact for history, exports and older clients.
    func importMark(detail: WorkoutDetailPayload? = nil) -> LogBadge? {
        let recorder = (detail?.badge ?? badge).flatMap(LogBadge.init(rawValue:))
        return recorder == .ironroad ? nil : recorder
    }

    /// What a workout's row counts. An entry with no workout behind it has no
    /// exercises to count: its badge names the app that recorded it, and words
    /// do where no badge can.
    var countedLine: String? {
        guard let app = ActivityReceipts.recordingApp(entryID: id) else {
            return "\(exerciseCount) \(exerciseCount == 1 ? "exercise" : "exercises")"
        }
        return logBadge == nil ? ActivityReceipts.recordedLine(for: app) : nil
    }
}
