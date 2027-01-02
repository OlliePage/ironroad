import IronroadCore
import SwiftUI

/// A medal's coin on the wrist: one of the screen's points to a pixel of its
/// art, as the whole road is drawn there.
struct WatchRunCoin: View {
    static let side: CGFloat = 17
    let medal: Medal

    var body: some View { Image(ironroad: medal.coin).resizable().interpolation(.none).frame(width: Self.side, height: Self.side) }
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
            let side = Double(WatchRunCoin.side), top = frame.size.height - runner.top * frame.scale - side - 3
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
