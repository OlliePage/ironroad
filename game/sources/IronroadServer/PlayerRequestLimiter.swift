import Foundation
import IronroadCore

/// What a request counts as towards its player's limits.
public enum RequestCost: Sendable {
    case ordinary
    /// Replays the player's whole history while it holds the database's one
    /// write slot.
    case replay
}

/// What a request with a Watch's own key counts as. A route without one is shut
/// to it (`PlayerRoutes`).
public enum WatchCost: Sendable {
    case ordinary
    case replay
    /// Reads every page of the player's plans from Hevy.
    case hevy
}

/// Keeps one player's faulty app, or a copied key, from holding up everybody
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 10).
///
/// The counts are in memory, so they start again with the server. A request
/// that is refused is not counted: an app that keeps retrying a replay loses
/// nothing else.
actor PlayerRequestLimiter {
    /// The numbers are a first guess. Step 11 of the design checks them against
    /// a busy launch, before anyone but Ollie signs in.
    private struct Counts {
        var all = Count(limit: 300, seconds: 60)
        var replays = Count(limit: 30, seconds: 60)
        var replaysInADay = Count(limit: 300, seconds: 24 * 60 * 60)

        // What their Watch's own key may do of that. A copied one can then not
        // use up the iPhone's day.
        var watch = Count(limit: 60, seconds: 60)
        var watchReplays = Count(limit: 10, seconds: 60)
        var watchReplaysInADay = Count(limit: 60, seconds: 24 * 60 * 60)
        var watchHevyReads = Count(limit: 2, seconds: 60)
        var watchHevyReadsInADay = Count(limit: 30, seconds: 24 * 60 * 60)
    }

    private struct Count {
        let limit: Int
        let seconds: TimeInterval
        private var start = Date.distantPast
        private var made = 0

        init(limit: Int, seconds: TimeInterval) {
            self.limit = limit
            self.seconds = seconds
        }

        func hasRoom(at now: Date) -> Bool { !isRunning(at: now) || made < limit }

        mutating func add(at now: Date) {
            if !isRunning(at: now) { (start, made) = (now, 0) }
            made += 1
        }

        /// A clock put back ends the count too. Otherwise a player at the limit
        /// would be shut out until the clock caught up.
        private func isRunning(at now: Date) -> Bool { (0..<seconds).contains(now.timeIntervalSince(start)) }
    }

    private let now: @Sendable () -> Date
    private var players: [UserID: Counts] = [:]

    init(now: @escaping @Sendable () -> Date) {
        self.now = now
    }

    func allows(_ cost: RequestCost, for user: UserID) -> Bool { take(Self.counted(cost), for: user) }

    /// The same for the player's Watch with its own key, which has to be within
    /// its own limits and the player's.
    func allowsWatch(_ cost: WatchCost, for user: UserID) -> Bool {
        switch cost {
        case .ordinary: take([\.watch] + Self.counted(.ordinary), for: user)
        case .replay: take([\.watch, \.watchReplays, \.watchReplaysInADay] + Self.counted(.replay), for: user)
        case .hevy: take([\.watch, \.watchHevyReads, \.watchHevyReadsInADay] + Self.counted(.ordinary), for: user)
        }
    }

    private static func counted(_ cost: RequestCost) -> [WritableKeyPath<Counts, Count>] {
        switch cost {
        case .ordinary: [\.all]
        case .replay: [\.all, \.replays, \.replaysInADay]
        }
    }

    private func take(_ counted: [WritableKeyPath<Counts, Count>], for user: UserID) -> Bool {
        let now = now()
        var counts = players[user] ?? Counts()
        guard counted.allSatisfy({ counts[keyPath: $0].hasRoom(at: now) }) else { return false }
        for count in counted { counts[keyPath: count].add(at: now) }
        players[user] = counts
        return true
    }
}
