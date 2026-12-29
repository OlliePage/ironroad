import Foundation
import IronroadCore

/// What an iPhone tells its Watch beside the connection. Two messages can arrive
/// in the wrong order, so each says how new it is.
public protocol WatchFigures: Codable, Equatable, Sendable {
    /// Greater with each change. Nil from an iPhone that does not number them yet.
    var revision: Int64? { get }
}

extension WatchFigures {
    /// Whether these take the place of what the Watch has.
    public func isNewer(than kept: Self?) -> Bool {
        guard let last = kept?.revision else { return true }
        return revision.map { $0 > last } ?? false
    }

    /// The number of a change made now. It goes by the clock as well as by the
    /// last one, because an iPhone that was set up again has lost its count and
    /// its Watch has not.
    public static func revision(after last: Int64?, at date: Date) -> Int64 {
        max((last ?? 0) + 1, Int64(date.timeIntervalSince1970 * 1_000))
    }
}

/// What the zones on the wrist are counted by: the player's own highest heart
/// rate, and the one at rest. The iPhone has both already, and sends them
/// straight to its Watch beside the connection. The server is never sent them.
public struct WatchHeartReference: WatchFigures {
    public static let contextKey = "heartReference"

    public let maximum: Double
    /// Nil where it is not known. The scale then has a usual one of its own.
    public let resting: Double?
    public let revision: Int64?

    /// Nil for figures that are nobody's. A resting rate that cannot be right is left out.
    public init?(maximum: Double?, resting: Double?, revision: Int64? = nil) {
        guard let maximum, (100...240).contains(maximum) else { return nil }
        self.maximum = maximum
        self.resting = resting.flatMap { (30...120).contains($0) && $0 < maximum ? $0 : nil }
        self.revision = revision
    }

    /// Nil when `kept` says the same already, so that nothing is sent for it.
    public func change(from kept: Self?, at date: Date) -> Self? {
        guard maximum != kept?.maximum || resting != kept?.resting else { return nil }
        return Self(maximum: maximum, resting: resting, revision: Self.revision(after: kept?.revision, at: date))
    }

    /// As the iPhone sent it. Anything else counts as nothing sent.
    public static func parse(_ data: Any?) -> WatchHeartReference? {
        guard let data = data as? Data, let sent = try? JSONDecoder().decode(WatchHeartReference.self, from: data),
              let checked = WatchHeartReference(maximum: sent.maximum, resting: sent.resting, revision: sent.revision),
              checked == sent else { return nil }
        return checked
    }

    public var data: Data? { try? JSONEncoder().encode(self) }

    public var scale: CardioXP.HeartRateReference { .init(maximumHeartRate: maximum, restingHeartRate: resting) }
}
