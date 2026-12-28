import Foundation
import IronroadCore
import Observation

/// Every exercise a workout may take, with what was last done of each. The
/// phone's own copy opens first, so the list is there with no signal.
@MainActor @Observable
final class TrainExerciseListStore {
    private(set) var exercises: [TrainExerciseListing] = []
    @ObservationIgnored private let services: LiveWorkoutStore.Services
    /// Whose list it is, or was.
    @ObservationIgnored private var scope: String?
    @ObservationIgnored private var readAt: Date?

    /// It hardly changes but for what a saved workout adds.
    private static let isFresh: TimeInterval = 600

    init(_ services: LiveWorkoutStore.Services) { self.services = services }

    /// This player's copy, if it is not the one already here.
    func load() {
        let now = services.scope()
        guard services.isReady, services.canLog, now != scope else { return }
        scope = now
        readAt = nil
        exercises = services.files.keptExercises(scope: now)?.exercises ?? []
    }

    /// A server that has no such list, or no signal, leaves what is here.
    func refresh(isStale: Bool = false) async {
        load()
        guard services.isReady, services.canLog, let client = services.client(), let asked = scope else { return }
        if !isStale, let readAt, abs(services.now().timeIntervalSince(readAt)) < Self.isFresh { return }
        guard let read = try? await client.trainExercises(), asked == services.scope(), asked == scope else { return }
        readAt = services.now()
        services.files.keep(exercises: read, scope: asked)
        if exercises != read.exercises { exercises = read.exercises }
    }

    #if DEBUG
    /// What a board shows, for its photograph.
    func adopt(_ exercises: [TrainExerciseListing]) {
        scope = services.scope()
        readAt = services.now()
        self.exercises = exercises
    }
    #endif
}
