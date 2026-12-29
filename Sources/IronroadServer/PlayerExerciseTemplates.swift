import Foundation
import HevyKit
import IronroadCore

/// Exercises looked up for one player: the list everybody shares, and those the
/// player made in Ironroad. Scoring, the forecast and a live workout's figures
/// all ask here, so an exercise means the same to each of them.
public struct PlayerExerciseTemplates: Sendable {
    public typealias Own = @Sendable (_ ids: [String], _ user: UserID) async throws -> [String: HevyExerciseTemplate]

    /// Nil for a player whose own Hevy is not being read.
    public typealias Theirs = @Sendable (_ user: UserID) async throws -> (any ExerciseTemplateProviding)?

    private let library: any ExerciseTemplateProviding
    private let own: Own
    private var theirs: Theirs?

    /// `own` is the one place that answers for a player's own exercises.
    public init(library: any ExerciseTemplateProviding, own: @escaping Own = { _, _ in [:] }) {
        self.library = library
        self.own = own
    }

    /// The same, except that each player with a Hevy of their own is given the
    /// list as that has it, so that nobody's page is waited for from another's.
    public func reading(_ theirs: @escaping Theirs) -> PlayerExerciseTemplates {
        var templates = self
        templates.theirs = theirs
        return templates
    }

    /// An ID nobody knows is absent.
    public func templates(forIDs ids: [String], for user: UserID) async throws -> [String: HevyExerciseTemplate] {
        try await templates(forIDs: ids, for: user) { try await $0.templates(forIDs: $1) }
    }

    /// The same for a page that is only read (`knownTemplates(forIDs:)`).
    public func knownTemplates(forIDs ids: [String], for user: UserID) async throws -> [String: HevyExerciseTemplate] {
        try await templates(forIDs: ids, for: user) { try await $0.knownTemplates(forIDs: $1) }
    }

    private func templates(
        forIDs ids: [String], for user: UserID,
        _ look: (any ExerciseTemplateProviding, [String]) async throws -> [String: HevyExerciseTemplate]
    ) async throws -> [String: HevyExerciseTemplate] {
        // The shared list reads every exercise from Hevy again when it is asked
        // for one it lacks, and Hevy never has these.
        let ownIDs = ids.filter(OwnExerciseID.isOwn)
        let sharedIDs = ids.filter { !OwnExerciseID.isOwn($0) }
        let shared = sharedIDs.isEmpty ? [:] : try await look(try await theirs?(user) ?? library, sharedIDs)
        return ownIDs.isEmpty ? shared : try await own(ownIDs, user).merging(shared) { _, shared in shared }
    }

    /// Those of `found` that a page may name to this player. One that somebody
    /// made up in Hevy is theirs alone, as in the list of exercises
    /// (`SQLiteLiftRecordsStore.isVisibleTemplate`). The list from a player's own
    /// Hevy has nobody else's in it, and all of theirs, lifted yet or not.
    func shown(_ found: [String: HevyExerciseTemplate], lifted: Set<String>, to user: UserID) async throws
        -> [String: HevyExerciseTemplate] {
        guard user != .owner, try await theirs?(user) == nil else { return found }
        return found.filter { $0.value.isCustom == false || lifted.contains($0.key) }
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
    public var playerTemplates: PlayerExerciseTemplates {
        PlayerExerciseTemplates(library: exerciseTemplates, own: { [ownExercises] in try await ownExercises?.templates(ids: $0, for: $1) ?? [:] })
    }
}
