import IronroadCore
import SwiftUI

/// The other of the two, small, in the corner of a wide iPad: the map while the road is open, and the road while the map is.
/// Pressed, they change places.
struct InkedMapCorner: View {
    let run: RunBody
    let desk: RunDesk
    /// Of the whole map, in points.
    let map: CGSize

    static let side: CGFloat = 206
    fileprivate static let bronze: CGFloat = 3, inside = side - 2 * bronze

    private var showsMap: Bool { desk.view == .map }

    var body: some View {
        Button {
            desk.view = showsMap ? .road : .map
        } label: {
            picture
                .frame(width: Self.inside, height: Self.inside)
                .overlay(alignment: .bottomTrailing) { SwapMark() }
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .padding(Self.bronze)
                .background { RoundedRectangle(cornerRadius: 10).fill(TrainPalette.gold) }
                .background {
                    RoundedRectangle(cornerRadius: 13).fill(Color(hex: 0x241A0E)).padding(-3).shadow(color: .black.opacity(0.67), radius: 9, y: 6)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.map.corner")
    }

    @ViewBuilder
    private var picture: some View {
        if showsMap { SmallRoad(run: run) } else { SmallMap(run: run, desk: desk, shape: map.width > 0 ? Double(map.height / map.width) : 1) }
    }
}

/// A part of the map that goes with you, held at the edges of the page.
private struct SmallMap: View {
    let run: RunBody
    let desk: RunDesk
    /// How high the page is for its width.
    let shape: Double

    private var side: Double { Double(InkedMapCorner.inside) }
    /// How wide the page is drawn. It is never too low for the square.
    private var across: Double { max(540, side / max(0.1, shape)) }

    var body: some View {
        let here = desk.map.shown.flatMap { desk.map.page?.point($0.you) } ?? PagePoint(x: 500, y: 500 * shape)
        let left = start(here.x, of: across), top = start(here.y, of: across * shape), mark = SwapMark.side
        LiveMap(run: run, desk: desk, sizes: .corner, covered: CGRect(x: side - mark - left, y: side - mark - top, width: mark, height: mark))
            .frame(width: across, height: across * shape)
            .offset(x: left, y: top)
            .frame(width: side, height: side, alignment: .topLeading)
            .clipped()
    }

    /// Where a page this long begins, for this place on it to be in the middle.
    private func start(_ place: Double, of whole: Double) -> Double { min(0, max(side - whole, side / 2 - place * across / 1_000)) }
}

/// The road as `TrainRunRoad` has it, at a little under half its size and with nothing written on it.
private struct SmallRoad: View {
    let run: RunBody
    @State private var art: JourneyArt?
    @Environment(\.workoutInstant) private var still

    var body: some View {
        ZStack {
            IronroadStyle.background
            if let art, let race = run.race {
                TimelineView(.animation(minimumInterval: 1 / 15, paused: still != nil)) { timeline in
                    let now = still ?? timeline.date
                    JourneyScene(instant: race.instant(atRaceSeconds: run.clock.raceSeconds(at: now)), kit: race.kit, art: art,
                                 second: now.timeIntervalSinceReferenceDate, turns: run.turns?.count(at: now), isBare: true)
                }
                .frame(width: 426, height: 430)
                .scaleEffect(0.47)
            }
        }
        .frame(width: InkedMapCorner.inside, height: InkedMapCorner.inside)
        .clipped()
        .task { if art == nil { art = await JourneyArt.load(.kit(for: run.activity)) } }
    }
}

/// Two arrows apart.
private struct SwapMark: View {
    static let side: CGFloat = 42

    var body: some View {
        Path { path in
            path.addLines([CGPoint(x: 13, y: 2), CGPoint(x: 20, y: 2), CGPoint(x: 20, y: 9)])
            path.addLines([CGPoint(x: 9, y: 20), CGPoint(x: 2, y: 20), CGPoint(x: 2, y: 13)])
            path.addLines([CGPoint(x: 20, y: 2), CGPoint(x: 12, y: 10)])
            path.addLines([CGPoint(x: 2, y: 20), CGPoint(x: 10, y: 12)])
        }
        .stroke(IronroadStyle.figure, lineWidth: 3)
        .frame(width: 22, height: 22)
        .frame(width: Self.side, height: Self.side)
        .background { UnevenRoundedRectangle(topLeadingRadius: 10).fill(IronroadStyle.background.opacity(0.85)) }
    }
}
