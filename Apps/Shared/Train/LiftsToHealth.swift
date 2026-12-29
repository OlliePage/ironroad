import Foundation
import IronroadCore

/// A lift the server has, on its way to Apple Health. It is on the disk from
/// the moment the server took it until Health holds it.
struct LiftForHealth: Codable, Sendable, Equatable {
    /// Ironroad's own ID for the lift, which Health keeps with it.
    let id: String
    let startedAt: Date
    let endedAt: Date
}

/// Apple Health, as far as a lift goes.
@MainActor
protocol LiftHealthKeeping: AnyObject {
    /// Nil until the player has been asked.
    var isAllowed: Bool? { get }
    func ask() async
    /// Whether Health has this lift from Ironroad. Throws while the device is locked.
    func holds(_ id: String) async throws -> Bool
    func save(_ lift: LiftForHealth) async throws
}

/// Puts each lift into Apple Health once. Whatever goes wrong here the lift is
/// already in the Log and paid, so nothing is said and it is tried again later.
@MainActor
final class LiftsToHealth {
    private let health: any LiftHealthKeeping
    private let files: LiveWorkoutFiles
    /// How long Health is given for each.
    private let wait: Duration
    private var saving: Task<Void, Never>?
    /// Those it has not answered about. None is asked about twice at once, or Health would have it twice.
    private var unanswered: Set<String> = []

    init(health: any LiftHealthKeeping, files: LiveWorkoutFiles, wait: Duration = .seconds(10)) {
        self.health = health
        self.files = files
        self.wait = wait
    }

    /// START of a lift: the one time the player is asked.
    func askOnce() async {
        if health.isAllowed == nil { await health.ask() }
    }

    /// The server has this one.
    func add(_ unsent: UnsentWorkout, scope: String) {
        try? files.write(LiftForHealth(id: unsent.id, startedAt: unsent.startedAt, endedAt: unsent.endedAt), scope: scope)
    }

    /// One at a time: two savings side by side would each find Health without it.
    func save(scope: String) async {
        let before = saving
        let task = Task {
            await before?.value
            await saveAll(scope)
        }
        saving = task
        await task.value
    }

    private func saveAll(_ scope: String) async {
        for lift in files.liftsForHealth(scope: scope) where !unanswered.contains(lift.id) {
            switch health.isAllowed {
            case nil: return
            case false?: break
            case true?:
                unanswered.insert(lift.id)
                let isThere = await RunSender.first(within: wait) { [self] () async -> Bool in
                    defer { unanswered.remove(lift.id) }
                    do {
                        // It may be there already: the app can close between the
                        // saving and the next line, and a lost answer sends a lift twice.
                        if try await !health.holds(lift.id) { try await health.save(lift) }
                        return true
                    } catch {
                        return false
                    }
                }
                guard isThere == true else { continue }
            }
            files.removeLiftForHealth(id: lift.id, scope: scope)
        }
    }
}
