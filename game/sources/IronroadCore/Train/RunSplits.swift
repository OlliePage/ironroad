import Foundation

/// One whole kilometre, or five of a ride, by the active time it took.
public struct RunSplit: Codable, Sendable, Equatable {
    /// The one it ended at: 1 for the first, and 5 of a ride.
    public let kilometre: Int
    public let seconds: Double

    public init(kilometre: Int, seconds: Double) {
        self.kilometre = kilometre
        self.seconds = seconds
    }
}

/// The kilometres of a run and its pace just now, from its readings in turn.
public struct RunSplits: Codable, Sendable, Equatable {
    private struct Reading: Codable, Sendable, Equatable {
        let metres: Double
        let seconds: Double
    }

    public static let paceWindowSeconds = 30.0

    public private(set) var done: [RunSplit] = []
    /// Active seconds at the last whole kilometre.
    private var markedAt = 0.0
    /// The last thirty seconds and the reading before them, the newest last.
    private var recent = [Reading(metres: 0, seconds: 0)]
    /// Nil for 1,000, as in a run that an older app began.
    private var splitMetres: Double?
    private var length: Double { splitMetres ?? 1_000 }

    public init(splitMetres: Double = 1_000) { self.splitMetres = splitMetres == 1_000 ? nil : splitMetres }

    /// The total and the active time as they stand. A crossing between two
    /// readings is placed on the straight line between them.
    public mutating func add(metres: Double, activeSeconds: Double) {
        guard let last = recent.last, metres >= last.metres, activeSeconds >= last.seconds else { return }
        while metres >= Double(done.count + 1) * length, metres > last.metres {
            let share = (Double(done.count + 1) * length - last.metres) / (metres - last.metres)
            let crossed = last.seconds + share * (activeSeconds - last.seconds)
            done.append(.init(kilometre: Int(Double(done.count + 1) * length / 1_000), seconds: crossed - markedAt))
            markedAt = crossed
        }
        recent.append(.init(metres: metres, seconds: activeSeconds))
        while recent.count > 2, recent[1].seconds <= activeSeconds - Self.paceWindowSeconds { recent.removeFirst() }
    }

    /// Seconds for a kilometre at the speed of the last thirty active seconds.
    /// Nil until there are 15 seconds and 50 metres to judge it by, and while
    /// standing still.
    public var pace: Double? {
        guard let last = recent.last, let first = recent.first, last.seconds >= 15, last.metres >= 50 else { return nil }
        let from = max(first.seconds, last.seconds - Self.paceWindowSeconds)
        // The oldest reading may be from before the window.
        let next = recent.count > 1 ? recent[1] : last
        let share = next.seconds > first.seconds ? (from - first.seconds) / (next.seconds - first.seconds) : 0
        let covered = last.metres - (first.metres + share * (next.metres - first.metres))
        guard covered >= 1, last.seconds > from else { return nil }
        return (last.seconds - from) / covered * 1_000
    }
}
