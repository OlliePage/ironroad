import IronroadCore
import SwiftUI

/// A medal's coin on the wrist: one of the screen's points to a pixel of its
/// art, as the whole road is drawn there.
struct WatchRunCoin: View {
    static let side: CGFloat = 17
    let medal: Medal

    var body: some View { Image(medal.coin).resizable().interpolation(.none).frame(width: Self.side, height: Self.side) }
}

/// Where the name and the gap are written on the road.
struct WatchRunBadgeBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// The coins of the medals that are on the road, each over its own runner. One
/// too far off to be seen has none, and no tab at the edge: it is on the strip.
struct WatchRunCoins: View {
    let frame: JourneyFrame
    let badge: CGRect?
    @Environment(\.displayScale) private var displayScale

    private struct Coin { let medal: Medal, place: CGRect, turned: Double }

    private var coins: [Coin] {
        var taken = badge.map { [$0] } ?? [], coins: [Coin] = []
        for runner in frame.ghosts where !runner.ghost.isMain {
            guard let medal = runner.ghost.medal else { continue }
            let side = Double(WatchRunCoin.side), top = frame.size.height - runner.top * frame.scale - 14
            let place = MedalCoinPlace.clear(CGRect(x: runner.middle - side / 2, y: top, width: side, height: side), of: taken)
            taken.append(place)
            coins.append(Coin(medal: medal, place: place, turned: runner.ghost.passedFor.map(MedalTurn.width) ?? 1))
        }
        return coins
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(coins, id: \.medal) { coin in
                WatchRunCoin(medal: coin.medal)
                    .scaleEffect(x: coin.turned)
                    .offset(x: whole(coin.place.minX), y: whole(coin.place.minY))
            }
        }
        .allowsHitTesting(false)
    }

    private func whole(_ points: CGFloat) -> CGFloat { (points * displayScale).rounded() / displayScale }
}

/// The medals on the line at the foot, each at its true distance: up when it is
/// in front of you and down when it is behind, never along.
struct WatchRunStripMedals: View {
    let strip: RunStrip
    let scale: WatchBoardScale
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(strip.places(width: scale(164), by: .init(touching: 17, first: scale(10), each: scale(5))).reversed(), id: \.id) { place in
                if let medal = place.id {
                    WatchRunCoin(medal: medal)
                        .offset(x: whole(scale.x(22) + CGFloat(place.x)), y: whole(scale(220.5) + CGFloat(place.lift)))
                }
            }
            // Among medals, whoever you run with and holds none has a mark as well.
            if !strip.medals.isEmpty, let ghost = strip.ghost {
                RoundedRectangle(cornerRadius: scale(2)).fill(Color(hex: 0x9FB4C9))
                    .placed(scale, 22 + 164 * CGFloat(ghost) - 1.5, 213, 3, 15)
            }
        }
    }

    /// Where a coin starts whose middle is here.
    private func whole(_ middle: CGFloat) -> CGFloat { ((middle - WatchRunCoin.side / 2) * displayScale).rounded() / displayScale }
}
