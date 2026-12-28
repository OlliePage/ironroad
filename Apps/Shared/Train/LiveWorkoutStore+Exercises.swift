import Foundation
import IronroadCore

/// Another exercise in place of one, and more of them. Each joins at once and is
/// on the disk; what its sets pay follows when the server has said.
extension LiveWorkoutStore {
    func swap(block: UUID, for listing: TrainExerciseListing) { try? change { try $0.swap(block: block, for: listing) } }

    func add(_ listings: [TrainExerciseListing]) { try? change { try $0.add(listings) } }

    func remove(block: UUID) { try? change { try $0.remove(block: block) } }

    /// Asks for the figures of whatever joined without them. False when there
    /// was no answer, and then it is worth asking again.
    func priceNew() async -> Bool {
        guard let asking = workout, let ids = asking.unpriced?.sorted(), !ids.isEmpty else { return true }
        let asked = services.scope()
        guard let read = try? await services.client()?.trainFigures(ids: ids, startedAt: asking.startedAt, at: now, energy: services.energy()),
              asked == services.scope(), workout?.id == asking.id else { return false }
        // Only the exercises' own: the player's part stays as it was at START until Finish.
        change { workout in read.exercises.forEach { workout.price($0) } }
        return true
    }

    /// Starts a workout with nothing in it.
    func startEmpty() async throws { try await start(titled: WorkoutLogCopy.workout, with: []) }

    /// Starts one exercise, which is the whole workout and gives it its name.
    func start(only listing: TrainExerciseListing) async throws { try await start(titled: listing.title, with: [listing]) }

    /// What a set pays depends on the player, so with no signal it goes by
    /// what was last read for a routine.
    private func start(titled title: String, with listings: [TrainExerciseListing]) async throws {
        guard canLog, try mayStart() else { return }
        let asked = services.scope()
        let read = try? await services.client()?.trainFigures(ids: listings.map(\.id), startedAt: now, at: now, energy: services.energy())
        guard asked == services.scope(), try mayStart() else { return }
        guard let player = read?.player ?? services.files.keptPlayer(scope: asked) else {
            await refreshHome()
            throw SkillsAPIError.transport
        }
        var workout = LiveWorkout(title: title, player: player, id: UUID(), at: now)
        try workout.add(listings)
        read?.exercises.forEach { workout.price($0) }
        begin(workout)
    }
}
