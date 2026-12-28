import Foundation

/// The ID of an exercise a player made in Ironroad: "own-" and a lowercase UUID
/// that their device makes, so that sending it again is the same exercise.
/// Hevy's list, which every player shares, never holds one.
public enum OwnExerciseID {
    public static let prefix = "own-"

    /// By its beginning alone, for telling whose list to look in.
    public static func isOwn(_ templateID: String) -> Bool { templateID.hasPrefix(prefix) }

    public static func new() -> String { prefix + UUID().uuidString.lowercased() }

    /// Whether the server may keep an exercise under it.
    public static func isWhole(_ templateID: String) -> Bool {
        guard isOwn(templateID) else { return false }
        let rest = String(templateID.dropFirst(prefix.count))
        return UUID(uuidString: rest)?.uuidString.lowercased() == rest
    }
}
