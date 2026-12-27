import Foundation
import HevyKit
import IronroadCore

/// Exercises looked up for one player: the list everybody shares, and those the
/// player made in Ironroad. Scoring, the forecast and a live workout's figures
/// all ask here, so an exercise means the same to each of them.
public struct PlayerExerciseTemplates: Sendable {
    public typealias Own = @Sendable (_ ids: [String], _ user: UserID) async throws -> [String: HevyExerciseTemplate]

    /// What the ID of an exercise a player made in Ironroad starts with.
    public static let ownPrefix = "own-"

    private let library: any ExerciseTemplateProviding
    private let own: Own

    /// `own` is the one place that answers for a player's own exercises.
    /// Nobody can make one yet, so it finds none.
    public init(library: any ExerciseTemplateProviding, own: @escaping Own = { _, _ in [:] }) {
        self.library = library
        self.own = own
    }

    /// An ID nobody knows is absent.
    public func templates(forIDs ids: [String], for user: UserID) async throws -> [String: HevyExerciseTemplate] {
        try await templates(forIDs: ids, for: user, from: library.templates)
    }

    /// The same for a page that is only read (`knownTemplates(forIDs:)`).
    public func knownTemplates(forIDs ids: [String], for user: UserID) async throws -> [String: HevyExerciseTemplate] {
        try await templates(forIDs: ids, for: user, from: library.knownTemplates)
    }

    private func templates(forIDs ids: [String], for user: UserID,
                           from library: ([String]) async throws -> [String: HevyExerciseTemplate]) async throws
        -> [String: HevyExerciseTemplate] {
        // The shared list reads every exercise from Hevy again when it is asked
        // for one it lacks, and Hevy never has these.
        let ownIDs = ids.filter { $0.hasPrefix(Self.ownPrefix) }
        let sharedIDs = ids.filter { !$0.hasPrefix(Self.ownPrefix) }
        let shared = sharedIDs.isEmpty ? [:] : try await library(sharedIDs)
        return ownIDs.isEmpty ? shared : try await own(ownIDs, user).merging(shared) { _, shared in shared }
    }

    /// The same, for something that looks exercises up for one player only.
    public func provider(for user: UserID) -> any ExerciseTemplateProviding { ForOnePlayer(templates: self, user: user) }

    private struct ForOnePlayer: ExerciseTemplateProviding {
        let templates: PlayerExerciseTemplates
        let user: UserID

        func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
            try await templates.templates(forIDs: ids, for: user)
        }
    }
}

extension ServerStores {
    /// The only place a server's is made.
    public var playerTemplates: PlayerExerciseTemplates { PlayerExerciseTemplates(library: exerciseTemplates) }
}
