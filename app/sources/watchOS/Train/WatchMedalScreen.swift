import IronroadCore
import SwiftUI

/// The run just saved has won a medal. It is the record's own page, with the
/// medal in place of the rosette and the light in its metal. It pays nothing,
/// and leaves by itself or at a touch.
struct WatchMedalScreen: View {
    let win: MedalWin
    let kind: MedalKind
    /// The medal whose place it took: "Your gold of 12 December", "is silver now, by 0:09".
    var pushed: [String] = []
    /// A board's photograph is of one moment.
    let heldAt: TimeInterval?
    let isUp: () -> Void
    let done: () -> Void
    @State private var since = Date.now
    @Environment(\.displayScale) private var displayScale

    static let seconds = 4.0
    /// The board, as its light has gone.
    static let boardMoment = 2.95

    var body: some View {
        WatchTrainPage { scale in
            WatchTrainGlow(scale: scale, colour: win.medal.glow)
            picture(scale)
            Text(MedalWords.name(win.medal))
                .font(IronroadStyle.gameFont(size: scale(60)))
                .foregroundStyle(WatchTrainColour.figure).outlined(scale(2))
                .lineLimit(1)
                .fixedSize()
                .placed(scale, 8, 124, 192, 48)
                .accessibilityIdentifier("watch.run.medal")
            WatchTrainLine(words: MedalWords.short(win, kind: kind), sizes: [21, 18, 15, 13], scale: scale)
                .foregroundStyle(WatchTrainColour.cream)
                .placed(scale, 8, 180, 192, 26)
                .accessibilityIdentifier("watch.run.medal.story")
            VStack(spacing: 0) {
                ForEach(pushed, id: \.self) { WatchTrainLine(words: $0, sizes: [15, 14, 13, 12], scale: scale).frame(height: scale(16)) }
            }
            .foregroundStyle(WatchTrainColour.amber)
            .placed(scale, 14, 205, 180, 32, alignment: .top)
            .accessibilityIdentifier("watch.run.medal.pushed")
            TimelineView(.animation(paused: heldAt != nil)) { moment in
                WatchEdgeLight(time: heldAt ?? moment.date.timeIntervalSince(since), bright: win.medal.colour, wide: win.medal.dark,
                               spark: CGPoint(x: 114, y: 66), scale: scale)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: done)
        .task {
            isUp()
            guard heldAt == nil, (try? await Task.sleep(for: .seconds(Self.seconds))) != nil else { return }
            done()
        }
        .containerIdentifier("watch.run.medal.page")
    }

    /// Its art is 23 by 29, and each of its pixels a whole number of the screen's.
    private func picture(_ scale: WatchBoardScale) -> some View {
        let width = WholePixelImage.side(within: scale(69), grid: 23, displayScale: displayScale), height = width * 29 / 23
        func whole(_ points: CGFloat) -> CGFloat { (points * displayScale).rounded() / displayScale }
        return Image(ironroad: win.medal.picture).resizable().interpolation(.none)
            .frame(width: width, height: height)
            .offset(x: whole(scale.x(104) - width / 2), y: whole(scale(67.5) - height / 2))
    }
}

private extension Medal {
    /// The wide line under its light.
    var dark: Color {
        switch self {
        case .gold: WatchTrainColour.amber
        case .silver: Color(hex: 0x8FA0AD)
        case .bronze: Color(hex: 0x9A5A2C)
        }
    }

    /// On the stone behind it.
    var glow: Color {
        switch self {
        case .gold: Color(hex: 0xC8853A)
        case .silver: Color(hex: 0xA9BCCB).opacity(0.88)
        case .bronze: Color(hex: 0xB0683A)
        }
    }
}
