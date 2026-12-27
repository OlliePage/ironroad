import Foundation
import IronroadCore
import Observation

enum TrainBuild {
    /// Whether this build has a TRAIN tab at all, whatever the server has
    /// switched on. True since the first look (`sh-train-first-look`).
    static let isReady = true
    /// Whether a set can be logged. Until Save is finished START only shows the
    /// workout: nothing is kept, sent or paid, and no permission is asked for.
    static let canLog = false
}

/// The workout in progress and what the TRAIN page shows. It has no screen:
/// the page, the bar, the Lock Screen and the Watch all read this one store.
@MainActor @Observable
final class LiveWorkoutStore {
    struct Services {
        /// Nil while no server is connected.
        var client: () -> SkillsAPIClient?
        /// `ConnectionSettings.accountScope`: whose workout this is.
        var scope: () -> String
        var energy: () -> RecoveryEnergyXPTier?
        var now: () -> Date = Date.init
        var isReady = TrainBuild.isReady
        var canLog = TrainBuild.canLog
        var defaults = UserDefaults.standard
    }

    enum HomeProblem: Equatable {
        case noSignal, notConnected, server
    }

    private(set) var workout: LiveWorkout?
    private(set) var home: TrainHomePayload?
    private(set) var homeProblem: HomeProblem?
    /// The routine open on its own page (iPad), as START would begin it.
    private(set) var opened: TrainStartPayload?
    /// The parts of Train the server has switched on, as last read for this account.
    private(set) var parts: TrainParts
    /// Routines nobody has read from Hevy yet are read once without being asked for.
    @ObservationIgnored private var hasAskedForRoutines = false
    @ObservationIgnored private var scope: String
    @ObservationIgnored private let services: Services

    init(_ services: Services) {
        self.services = services
        scope = services.scope()
        parts = Self.keptParts(scope, in: services.defaults)
    }

    /// Whether there is a TRAIN tab. What was last read decides, so a phone
    /// with no signal keeps its tab, and nobody's tab comes and goes.
    var showsTrain: Bool {
        services.isReady && (workout != nil || TrainPart.allCases.contains { parts[$0] })
    }

    /// Everything that keeps, sends or prices a set, or asks for a permission
    /// on the way, asks this first.
    var canLog: Bool { services.canLog }

    func refreshHome() async {
        guard services.isReady else { return }
        guard let client = services.client() else {
            homeProblem = .notConnected
            return
        }
        let asked = scope
        do {
            let read = try await client.trainHome(energy: services.energy(), timeZone: TimeZone.current.identifier)
            guard asked == scope else { return }
            home = read
            homeProblem = nil
            parts = read.parts
            services.defaults.set(try? JSONEncoder().encode(read.parts), forKey: Self.partsKey(asked))
            if read.problem == "library_unavailable", !hasAskedForRoutines { await refreshRoutines() }
        } catch {
            guard asked == scope, !Task.isCancelled else { return }
            note(error)
        }
    }

    /// The player pulled the page down: the routines are read from Hevy again,
    /// and then the page.
    func refreshRoutines() async {
        guard services.isReady else { return }
        hasAskedForRoutines = true
        if let client = services.client() {
            // Whether or not Hevy answers, the page is read again and says what is wrong.
            _ = try? await client.xpForecastRoutines(plannedAt: nil, weekStart: nil, weekEnd: nil,
                                                     timeZone: TimeZone.current.identifier, energy: services.energy(),
                                                     refresh: true)
        }
        await refreshHome()
    }

    private func note(_ error: any Error) {
        switch error {
        case SkillsAPIError.transport: homeProblem = .noSignal
        case SkillsAPIError.notConfigured, SkillsAPIError.unauthorised: homeProblem = .notConnected
        default: homeProblem = .server
        }
    }

    /// Reads a routine for its own page. The last one stays until this one is in.
    func read(routineID: String) async {
        _ = try? await payload(routineID: routineID)
    }

    private func payload(routineID: String) async throws -> TrainStartPayload {
        let asked = scope
        do {
            guard let client = services.client() else { throw SkillsAPIError.notConfigured }
            let payload = try await client.trainStart(routineID: routineID, energy: services.energy())
            // Another player's now, or a routine nobody waits for any more.
            guard asked == scope, !Task.isCancelled else { throw CancellationError() }
            opened = payload
            return payload
        } catch {
            guard asked == scope, !Task.isCancelled else { throw error }
            // It has been deleted in Hevy, or lifting is switched off for this
            // player, so the page is out of date and is read again.
            if error is XPForecastRoutineIsGone || error as? SkillsAPIError == .unauthorised { await refreshHome() }
            else { note(error) }
            throw error
        }
    }

    /// Starts `routineID`. A workout already going is never replaced, but one only
    /// looked at makes way for another routine's. Once this returns there is a
    /// workout to open; otherwise it throws.
    func start(routineID: String) async throws {
        func isGoing() -> Bool { workout.map { canLog || $0.routineID == routineID } ?? false }
        guard !isGoing() else { return }
        let payload = try await payload(routineID: routineID)
        guard !isGoing() else { return }
        workout = LiveWorkout(payload, id: UUID(), at: services.now())
    }

    /// Closes a workout that was only looked at. One whose sets can be logged is
    /// never dropped this way: that is Finish's to do, or Discard's.
    func leave() {
        guard !canLog else { return }
        workout = nil
    }

    #if DEBUG
    /// What a board shows, for its photograph.
    func adopt(home: TrainHomePayload, opened: TrainStartPayload?, workout: LiveWorkout?, problem: HomeProblem?) {
        self.home = home
        self.opened = opened
        self.workout = workout
        homeProblem = problem
        parts = home.parts
    }
    #endif

    /// Another player, or another server, may be connected. A new key for the
    /// same player changes nothing here.
    func accountChanged() {
        let now = services.scope()
        guard now != scope else { return }
        scope = now
        hasAskedForRoutines = false
        workout = nil
        home = nil
        homeProblem = nil
        opened = nil
        parts = Self.keptParts(now, in: services.defaults)
    }

    private static func partsKey(_ scope: String) -> String { "ironroad.train.parts.\(scope)" }

    private static func keptParts(_ scope: String, in defaults: UserDefaults) -> TrainParts {
        defaults.data(forKey: partsKey(scope)).flatMap { try? JSONDecoder().decode(TrainParts.self, from: $0) } ?? .init([])
    }
}
