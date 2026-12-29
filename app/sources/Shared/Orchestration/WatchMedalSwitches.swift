import Foundation
import IronroadCore

/// Which medals run along, as they were last set on the iPhone for each kind of
/// outing. The Watch has no switches of its own: the iPhone sends it these
/// beside the connection, and an older one sends nothing. The server is never
/// told.
public struct WatchMedalSwitches: WatchFigures {
    public static let contextKey = "medalGhosts"

    /// By their names, so that a kind or a metal this Watch has never heard of spoils nothing.
    private let on: [String: [String]]
    public let revision: Int64?

    /// Nil while no switch was ever touched.
    public init?(_ on: [ActivityType: Set<Medal>], revision: Int64? = nil) {
        guard !on.isEmpty else { return nil }
        self.revision = revision
        self.on = Dictionary(uniqueKeysWithValues: on.map { activity, medals in
            (activity.rawValue, Medal.allCases.filter(medals.contains).map(\.rawValue))
        })
    }

    public func medals(_ activity: ActivityType) -> Set<Medal> { Set((on[activity.rawValue] ?? []).compactMap(Medal.init(rawValue:))) }

    /// As the iPhone sent it. Anything else counts as nothing sent.
    public static func parse(_ data: Any?) -> WatchMedalSwitches? {
        (data as? Data).flatMap { try? JSONDecoder().decode(WatchMedalSwitches.self, from: $0) }
    }

    public var data: Data? { try? JSONEncoder().encode(self) }
}
