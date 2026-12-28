import Foundation
import IronroadCore

/// What the zones on the wrist are counted by: the player's own highest heart
/// rate, and the one at rest. The iPhone has both already, and sends them
/// straight to its Watch beside the connection. The server is never sent them.
public struct WatchHeartReference: Codable, Equatable, Sendable {
    public static let contextKey = "heartReference"

    public let maximum: Double
    /// Nil where it is not known. The scale then has a usual one of its own.
    public let resting: Double?

    /// Nil for figures that are nobody's. A resting rate that cannot be right is left out.
    public init?(maximum: Double?, resting: Double?) {
        guard let maximum, (100...240).contains(maximum) else { return nil }
        self.maximum = maximum
        self.resting = resting.flatMap { (30...120).contains($0) && $0 < maximum ? $0 : nil }
    }

    /// As the iPhone sent it. Anything else counts as nothing sent.
    public static func parse(_ data: Any?) -> WatchHeartReference? {
        guard let data = data as? Data, let sent = try? JSONDecoder().decode(WatchHeartReference.self, from: data),
              let checked = WatchHeartReference(maximum: sent.maximum, resting: sent.resting), checked == sent else { return nil }
        return checked
    }

    public var data: Data? { try? JSONEncoder().encode(self) }

    public var scale: CardioXP.HeartRateReference { .init(maximumHeartRate: maximum, restingHeartRate: resting) }
}
