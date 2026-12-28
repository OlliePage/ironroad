import Foundation
import IronroadCore
import Observation

/// Every exercise a workout may take, with what was last done of each. The
/// phone's own copy opens first, so the list is there with no signal.
@MainActor @Observable
final class TrainExerciseListStore {
    private(set) var exercises: [TrainExerciseListing] = []
    /// One of the player's own just removed, while it can be brought back.
    private(set) var removed: Removed?

    struct Removed: Equatable {
        let id = UUID()
        let listing: TrainExerciseListing
    }
    @ObservationIgnored private let services: LiveWorkoutStore.Services
    /// Whose list it is, or was.
    @ObservationIgnored private var scope: String?
    @ObservationIgnored private var readAt: Date?
    @ObservationIgnored private var fading: Task<Void, Never>?

    /// It hardly changes but for what a saved workout adds.
    private static let isFresh: TimeInterval = 600

    init(_ services: LiveWorkoutStore.Services) { self.services = services }

    /// This player's copy, if it is not the one already here.
    func load() {
        let now = services.scope()
        guard services.isReady, services.canLog, now != scope else { return }
        scope = now
        readAt = nil
        clearRemoved()
        exercises = services.files.keptExercises(scope: now)?.exercises ?? []
    }

    /// A server that has no such list, or no signal, leaves what is here.
    func refresh(isStale: Bool = false) async {
        load()
        guard services.isReady, services.canLog, let client = services.client(), let asked = scope else { return }
        if !isStale, let readAt, abs(services.now().timeIntervalSince(readAt)) < Self.isFresh { return }
        guard let read = try? await client.trainExercises(), asked == services.scope(), asked == scope else { return }
        readAt = services.now()
        keep(read.exercises)
    }

    private func keep(_ exercises: [TrainExerciseListing]) {
        guard let scope else { return }
        services.files.keep(exercises: TrainExerciseListPayload(schemaVersion: 1, exercises: exercises), scope: scope)
        if self.exercises != exercises { self.exercises = exercises }
    }

    // MARK: - The player's own

    enum Answer: Equatable {
        case kept(TrainExerciseListing)
        case problem(OwnExerciseProblem)
    }

    /// Nothing joins a workout before the server has it, or a workout could
    /// name an exercise nobody can look up.
    func save(_ exercise: OwnExercise) async -> Answer {
        guard let client = services.client(), let asked = scope else { return .problem(.serverBusy) }
        do {
            let saved = try await client.saveOwnExercise(exercise)
            guard asked == scope else { return .problem(.serverBusy) }
            let old = exercises.first { $0.id == saved.id }
            let listing = TrainExerciseListing(saved, madeAt: old?.madeAt ?? services.now(), last: old?.last)
            keep([listing] + exercises.filter { $0.id != listing.id })
            return .kept(listing)
        } catch SkillsAPIError.transport {
            return .problem(.noSignal)
        } catch OwnExerciseRefusal.tooMany {
            return .problem(.tooMany)
        } catch is OwnExerciseRefusal {
            return .problem(.refused)
        } catch {
            return .problem(.serverBusy)
        }
    }

    /// Out of the list. What was done with it stays as it was. Gives back why
    /// it was not removed.
    func remove(id: String) async -> OwnExerciseProblem? {
        guard let client = services.client(), let asked = scope, let listing = exercises.first(where: { $0.id == id }) else { return .serverBusy }
        do { try await client.removeOwnExercise(id: id) } catch SkillsAPIError.transport { return .noSignal } catch { return .serverBusy }
        guard asked == scope else { return nil }
        keep(exercises.filter { $0.id != id })
        removed = Removed(listing: listing)
        fade()
        return nil
    }

    /// Without a signal its Undo stays a while longer.
    func undoRemove() async {
        guard let removed, let own = removed.listing.own else { return }
        fading?.cancel()
        guard case .kept = await save(own) else {
            if self.removed == removed { fade() }
            return
        }
        guard self.removed == removed else { return }
        // With what was last done of it, which went with its row.
        keep(exercises.map { $0.id == own.id ? removed.listing : $0 })
        clearRemoved()
    }

    private func fade() {
        fading?.cancel()
        fading = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.clearRemoved()
        }
    }

    private func clearRemoved() {
        fading?.cancel()
        removed = nil
    }

    #if DEBUG
    /// What a board shows, for its photograph.
    func adopt(_ exercises: [TrainExerciseListing], removed: TrainExerciseListing? = nil) {
        scope = services.scope()
        readAt = services.now()
        self.exercises = exercises
        self.removed = removed.map(Removed.init)
    }
    #endif
}
