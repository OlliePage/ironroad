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

    /// Whether a made-up exercise in the shared list is one this player may see.
    public typealias MayShow = @Sendable (_ id: String, _ user: UserID) async throws -> Bool

    private let library: any ExerciseTemplateProviding
    private let own: Own
    private let mayShow: MayShow
    private var theirs: Theirs?

    /// `own` is the one place that answers for a player's own exercises. With no
    /// `mayShow`, what was made up in Hevy is the owner's.
    public init(library: any ExerciseTemplateProviding, own: @escaping Own = { _, _ in [:] },
                mayShow: @escaping MayShow = { _, user in user == .owner }) {
        self.library = library
        self.own = own
        self.mayShow = mayShow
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

    /// One exercise, to be shown by its name because a player asked for it. One
    /// that was made up in Hevy is for the player whose Hevy it is in, or who has
    /// done it, and for nobody else: its name is something they typed.
    public func shown(_ id: String, to user: UserID) async throws -> HevyExerciseTemplate? {
        guard let template = try await knownTemplates(forIDs: [id], for: user)[id] else { return nil }
        if template.isCustom == false || OwnExerciseID.isOwn(id) { return template }
        return try await mayShow(id, user) ? template : nil
    }

    /// The same for several that have been found already.
    func shown(_ found: [String: HevyExerciseTemplate], to user: UserID) async throws -> [String: HevyExerciseTemplate] {
        var shown = found
        for (id, template) in found where template.isCustom != false && !OwnExerciseID.isOwn(id) {
            if try await !mayShow(id, user) { shown[id] = nil }
        }
        return shown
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
        PlayerExerciseTemplates(
            library: exerciseTemplates,
            own: { [ownExercises] in try await ownExercises?.templates(ids: $0, for: $1) ?? [:] },
            mayShow: { [trainExercises] in try await trainExercises?.mayShow($0, to: $1) ?? ($1 == .owner) })
    }
}
