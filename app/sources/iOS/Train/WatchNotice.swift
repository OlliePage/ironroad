import IronroadCore
import SwiftUI

/// A Watch of twelve pixels by twelve, with a heartbeat on it, or crossed out.
struct WatchMark: View {
    var isGone = false
    let size: CGFloat

    static let amber = Color(hex: 0xE8A33D)
    private static let rows = ["...ssssss...", "...ssssss...", "..bbbbbbbb..", ".bbffffffbb.", ".bffffffffb.", ".bffffffffbc",
                               ".bffffffffbc", ".bffffffffb.", ".bbffffffbb.", "..bbbbbbbb..", "...ssssss...", "...ssssss..."]
    private static let beat = [(3, 6), (4, 6), (5, 5), (5, 4), (6, 6), (6, 7), (7, 6), (7, 5), (8, 6)]

    var body: some View {
        Canvas { context, size in
            let side = size.width / 12
            func fill(_ x: Double, _ y: Double, _ width: Double, _ colour: Color) {
                context.fill(Path(CGRect(x: x * side, y: y * side, width: width * side + 0.3, height: width * side + 0.3)), with: .color(colour))
            }
            for (y, row) in Self.rows.enumerated() {
                for (x, mark) in row.enumerated() {
                    switch mark {
                    case "s": fill(Double(x), Double(y), 1, Color(hex: isGone ? 0x4A4438 : 0x7A4E2A))
                    case "b": fill(Double(x), Double(y), 1, Color(hex: isGone ? 0xA89E88 : 0xF0E6CC))
                    case "f": fill(Double(x), Double(y), 1, Color(hex: 0x12100A))
                    case "c": fill(Double(x), Double(y), 1, Color(hex: isGone ? 0xA89E88 : 0xE8A33D))
                    default: break
                    }
                }
            }
            if isGone {
                for step in 1...10 { fill(Double(step) - 0.45, Double(step) - 0.45, 1.9, Color(hex: 0x141109)) }
                for step in 1...10 { fill(Double(step), Double(step), 1, WatchMark.amber) }
            } else {
                for (x, y) in Self.beat { fill(Double(x), Double(y), 1, TrainPalette.good) }
            }
        }
        .frame(width: size, height: size)
    }
}

/// While a workout is set up: the player's Watch will join in. Nothing is here without one, and nothing of it is on
/// the workout itself (`docs/superpowers/specs/2026-12-29-watch-second-screen-design.md`).
struct WatchReadyNotice: View {
    @Environment(\.watchBeside) private var beside

    var body: some View {
        if let beside {
            // Nobody says when a Watch is paired or Ironroad is put on it.
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                if beside.isReady {
                    HStack(spacing: 8) {
                        WatchMark(size: 30)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(WatchNoticeCopy.watch).foregroundStyle(IronroadStyle.cream)
                            Text(WatchNoticeCopy.connected).foregroundStyle(TrainPalette.good)
                        }
                        .font(IronroadStyle.gameFont(size: 17))
                    }
                    .fixedSize()
                    .containerIdentifier("train.watch.ready")
                }
            }
            .onAppear { beside.setUp(true) }
            .onDisappear { beside.setUp(false) }
        }
    }
}

/// In the heart's place, for a few seconds: the Watch has gone, and with it the heart.
struct WatchGoneNotice: View {
    var body: some View {
        HStack(spacing: 9) {
            WatchMark(isGone: true, size: 36)
            VStack(alignment: .leading, spacing: 0) {
                Text(WatchNoticeCopy.watch).foregroundStyle(IronroadStyle.cream)
                Text(WatchNoticeCopy.disconnected).foregroundStyle(WatchMark.amber)
            }
            .font(IronroadStyle.gameFont(size: 18))
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .frame(height: 62)
        .background { RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x221D13)).strokeBorder(WatchMark.amber, lineWidth: 1) }
        .containerIdentifier("train.watch.gone")
    }
}

/// The heart of a run's page, or word that its Watch has gone.
struct HeartOrGone<Heart: View>: View {
    @Environment(\.watchBeside) private var beside
    @ViewBuilder let heart: () -> Heart

    var body: some View {
        if beside?.isGone == true { WatchGoneNotice() } else { heart() }
    }
}
