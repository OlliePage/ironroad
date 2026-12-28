import Foundation

/// A medal to run against, besides whoever you run with. It is an ordinary
/// ghost: it began at START and is wherever its own run had got to by now, also
/// when it is switched on part way through.
public struct MedalGhost: Codable, Sendable, Equatable, Identifiable {
    public let medal: Medal
    public let ghost: Ghost
    public var id: Medal { medal }

    public init(medal: Medal, ghost: Ghost) {
        self.medal = medal
        self.ghost = ghost
    }
}

public enum MedalGhosts {
    /// Those that are switched on, gold first. One whose track is not here yet
    /// keeps to its average pace, for START waits for nothing.
    public static func make(_ holders: [MedalHolder], on: Set<Medal>, tracks: [String: ActivityTrackPayload] = [:]) -> [MedalGhost] {
        holders.filter { on.contains($0.medal) }.map { holder in
            let effort = holder.effort, track = tracks[effort.id]
            return MedalGhost(medal: holder.medal, ghost: Ghost(
                kind: .past(id: effort.id), name: MedalWords.name(holder.medal), track: track?.metres ?? [],
                raceSeconds: track?.raceSeconds ?? effort.raceSeconds, distanceMetres: track?.distanceMetres ?? effort.metres,
                headStartMetres: 0, runID: effort.id))
        }
    }

    /// Which of them you run with already. That is one figure on the road, and not two.
    public static func withYou(_ holders: [MedalHolder], ghost: Ghost?) -> Medal? {
        guard let runID = ghost?.runID else { return nil }
        return holders.first { $0.effort.id == runID }?.medal
    }
}

/// A medal turns over once as you go past it. Nothing is said.
public enum MedalTurn {
    public static let seconds = 0.7

    /// How wide it is drawn, from 0.1 to 1.
    public static func width(at second: Double) -> Double {
        guard second > 0, second < seconds else { return 1 }
        // On its edge at a quarter and at three quarters.
        let quarter = second / seconds * 4, part = quarter.truncatingRemainder(dividingBy: 1)
        return Int(quarter) % 2 == 0 ? 1 - 0.9 * part : 0.1 + 0.9 * part
    }
}
