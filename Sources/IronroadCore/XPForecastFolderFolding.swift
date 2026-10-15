import Foundation

/// Which routine folders in the planner's "Your routines" sheet the player
/// has opened. Every folder starts folded; a folder the player opens stays
/// open across sheet openings and relaunches until they fold it again.
public struct XPForecastFolderFolding: Equatable {
    public static let noFolderKey = "none"
    /// The "Past sessions" group folds like a folder.
    public static let pastSessionsKey = "past"

    public private(set) var expandedKeys: Set<String>
    private let defaults: UserDefaults?
    private let storageKey: String?

    /// Pass `nil` for `storageKey` when no player is connected: nothing is
    /// read or written then.
    public init(defaults: UserDefaults, storageKey: String?) {
        self.defaults = defaults
        self.storageKey = storageKey
        let stored = storageKey.flatMap { defaults.stringArray(forKey: $0) } ?? []
        self.expandedKeys = Set(stored)
    }

    /// Hevy folder ids are the stable identity (titles can repeat); routines
    /// outside any folder share one key.
    public static func key(forFolderID folderID: Int?) -> String {
        folderID.map { "f\($0)" } ?? noFolderKey
    }

    public func isExpanded(_ key: String) -> Bool { expandedKeys.contains(key) }

    /// A typed search reveals matches whatever the fold state; clearing it
    /// returns each folder to its remembered state.
    public func showsRoutines(forKey key: String, searching: Bool) -> Bool {
        searching || isExpanded(key)
    }

    public mutating func toggle(_ key: String) {
        if expandedKeys.contains(key) { expandedKeys.remove(key) } else { expandedKeys.insert(key) }
        persist()
    }

    /// Forgets folders that no longer exist in the loaded library.
    public mutating func prune(keeping liveKeys: Set<String>) {
        let kept = expandedKeys.intersection(liveKeys)
        guard kept != expandedKeys else { return }
        expandedKeys = kept
        persist()
    }

    /// "7 routines", or "7 routines · 2 ticked" when any are ticked.
    public static func summary(routineCount: Int, tickedCount: Int) -> String {
        let routines = "\(routineCount) routine\(routineCount == 1 ? "" : "s")"
        return tickedCount > 0 ? "\(routines) · \(tickedCount) ticked" : routines
    }

    /// "4 sessions", or "4 sessions · 1 ticked".
    public static func summary(sessionCount: Int, tickedCount: Int) -> String {
        let sessions = "\(sessionCount) session\(sessionCount == 1 ? "" : "s")"
        return tickedCount > 0 ? "\(sessions) · \(tickedCount) ticked" : sessions
    }

    private func persist() {
        guard let defaults, let storageKey else { return }
        defaults.set(expandedKeys.sorted(), forKey: storageKey)
    }
}
