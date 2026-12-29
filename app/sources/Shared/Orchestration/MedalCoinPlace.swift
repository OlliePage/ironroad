import Foundation

/// Where a medal's coin stands over its runner.
public enum MedalCoinPlace {
    /// Straight up from `coin` until it is clear of everything written there
    /// already, and never to a side, for it belongs to whoever is under it.
    public static func clear(_ coin: CGRect, of taken: [CGRect]) -> CGRect {
        var place = coin
        while let other = taken.first(where: { $0.intersects(place) }) { place.origin.y = other.minY - coin.height - 2 }
        return place
    }
}
