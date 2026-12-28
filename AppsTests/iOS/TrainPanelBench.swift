import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// The Lock Screen as the panel's tests have it.
@MainActor
final class ScriptedPanels: TrainPanelPresenting {
    struct Panel {
        let id: String, workoutID: UUID
        var state: TrainPanelState, hasEnded = false
    }

    var isAllowed = true, refuses = false
    private(set) var all: [Panel] = []
    private(set) var starts = 0, updates = 0, alerts: [TrainPanelAlert] = []
    var onUpdate: (() -> Void)?

    func shown() -> [(id: String, workoutID: UUID)] { all.filter { !$0.hasEnded }.map { ($0.id, $0.workoutID) } }

    func start(_ attributes: TrainActivityAttributes, _ state: TrainPanelState) throws -> String {
        starts += 1
        if refuses { throw CocoaError(.featureUnsupported) }
        return add(attributes.workoutID, state)
    }

    func update(_ id: String, _ state: TrainPanelState, alert: TrainPanelAlert?) async {
        onUpdate?()
        updates += 1
        if let alert { alerts.append(alert) }
        if let index = all.firstIndex(where: { $0.id == id }) { all[index].state = state }
    }

    func endAll(except id: String?) async { all.removeAll { $0.id != id } }

    @discardableResult
    func add(_ workoutID: UUID, _ state: TrainPanelState) -> String {
        all.append(Panel(id: UUID().uuidString, workoutID: workoutID, state: state))
        return all[all.count - 1].id
    }

    func swipeAway() { all = [] }
    /// It stays on the Lock Screen for hours, as it was.
    func closedBySystem() { for index in all.indices { all[index].hasEnded = true } }

    var lift: TrainPanelState.Lift? {
        if case .lift(let lift)? = all.first?.state.body { lift } else { nil }
    }
}

/// One iPhone, its disk and its Lock Screen, through as many openings of the app as a test wants.
@MainActor
final class PanelBench {
    nonisolated static let six = Date(timeIntervalSince1970: 1_798_394_400)

    @MainActor final class Notice: RestAlerting {
        struct Shown: Equatable { let endsAt: Date, title: String, body: String }
        private(set) var shown: Shown?, sets = 0
        func set(endsAt: Date, title: String, body: String) {
            sets += 1
            shown = .init(endsAt: endsAt, title: title, body: body)
        }
        func cancel() { shown = nil }
    }

    @MainActor final class Awake: AwakeHolding {
        var secondsLeft = 30.0
        private var expired: (() -> Void)?
        var isHeld: Bool { expired != nil }
        func hold(expired: @escaping () -> Void) { self.expired = expired }
        func release() { expired = nil }
        /// The system wants its time back.
        func expire() {
            expired?()
            release()
        }
    }

    struct App {
        let store: LiveWorkoutStore, host: TrainPanelHost
        /// Nil without a link to a Watch.
        var beside: WatchBeside?
    }

    let panels = ScriptedPanels(), notice = Notice(), awake = Awake()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("panel-\(UUID().uuidString)", isDirectory: true)
    let defaults = UserDefaults(suiteName: "panel-\(UUID().uuidString)")!
    var now = PanelBench.six, alertsAreAllowed = true, mayCall = false
    private(set) var asked = 0
    private var restHasEnded = false

    var files: LiveWorkoutFiles { LiveWorkoutFiles(directory: folder) }
    private var trialFolder: URL { folder.appendingPathComponent("trial", isDirectory: true) }
    /// The trial record as it is on the disk.
    var trialLines: [String] { TrialRecordFile(directory: trialFolder).text.split(separator: "\n").map(String.init) }

    init() throws { defaults.set(try JSONEncoder().encode(TrainParts([.lift, .lockScreen])), forKey: "ironroad.train.parts.one") }

    /// A new process, with no screen yet. It calls nobody: a press must work with no signal.
    func open(run: (any PanelledRun)? = nil, link: ScriptedBesideLink? = nil) -> App {
        let panel = TrainPanelController(panels: panels, defaults: defaults, now: { self.now })
        let announcer = RestEndAnnouncer(notice: notice, panel: panel, awake: awake, now: { self.now }, wait: { _ in
            while !self.restHasEnded { try await Task.sleep(for: .milliseconds(2)) }
        })
        let client = SkillsAPIClient(baseURL: URL(string: "https://panel.invalid")!, readKey: "read", transport: { _ in
            if await !self.mayCall { Issue.record("The server was called") }
            throw URLError(.notConnectedToInternet)
        })
        let store = LiveWorkoutStore(.init(
            client: { client }, scope: { "one" }, energy: { nil }, now: { self.now }, isReady: true, canLog: true, defaults: defaults,
            files: files, restAlert: announcer, askForAlerts: {
                self.asked += 1
                return self.alertsAreAllowed
            }, areAlertsAllowed: { self.alertsAreAllowed }, trial: TrialRecordFile(directory: trialFolder)))
        announcer.said = { [weak store] in store?.note($0, ofRest: $1) }
        let host = TrainPanelHost(store: store, run: run, panel: panel)
        return App(store: store, host: host, beside: link.map {
            WatchBeside(store: store, host: BesideHost(WorkoutInHand(store: store, run: nil), link: $0), restEnd: announcer, panel: host)
        })
    }

    /// On the disk: 80 kg for `sets` of `repetitions` with 150 s of rest, after a hold if one is asked for.
    @discardableResult
    func plant(sets: Int = 4, repetitions: Int = 8, hold: Bool = false, _ change: (inout LiveWorkout) throws -> Void = { _ in }) throws -> LiveWorkout {
        let set = LoggedSet(kind: "normal", weightKilograms: 80, repetitions: repetitions), plank = LoggedSet(kind: "normal", durationSeconds: 45)
        var exercises: [TrainStartPayload.Exercise] = [
            .init(templateID: "press", title: "Press", notes: nil, supersetID: nil, restSeconds: 150, targets: Array(repeating: set, count: sets)),
        ]
        if hold {
            exercises.insert(.init(templateID: "plank", title: "Plank", notes: nil, supersetID: nil, restSeconds: 60, targets: [plank]), at: 0)
        }
        var workout = LiveWorkout(TrainStartPayload(
            schemaVersion: 1, routineID: "push-a", title: "Push A",
            exercises: exercises,
            figures: .init(player: .init(schemaVersion: 1, scoringVersion: 9, instant: Self.six, bodyMassKilograms: 80, energyMultiplier: 1,
                                         trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []),
                           exercises: [
                            .init(templateID: "press", title: "Press", entryKind: .weighted, shares: [.init(skill: "chest", share: 1)],
                                  rollingBest: .init(exerciseID: "press", peak: 100, referenceValue: 100, lastObservation: Self.six - 86_400)),
                            .init(templateID: "plank", title: "Plank", entryKind: .timed, shares: [], rollingBest: nil),
                           ]), lastXP: nil), id: UUID(), at: Self.six)
        try change(&workout)
        try files.write(LiveWorkoutDraft(deviceID: "bench", revision: 1, updatedAt: now, body: workout), scope: "one")
        return workout
    }

    var draft: LiveWorkout? {
        guard case .draft(let draft)? = try? files.readDraft(scope: "one") else { return nil }
        return draft.body
    }

    var draftFile: URL {
        get throws {
            let kept = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
            return try #require(kept.first { $0.lastPathComponent == "draft.json" })
        }
    }

    /// The app in front, its panel drawn and the question about alerts answered.
    func openInFront(link: ScriptedBesideLink? = nil) async -> App {
        let app = open(link: link)
        app.store.isAway = false
        await until { self.panels.all.count == 1 && (app.store.workout?.rest == nil || self.asked > 0) }
        await rest()
        return app
    }

    func restEnds(at instant: Date) {
        now = instant
        restHasEnded = true
    }

    func until(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// For what is on its way to be done.
    func rest() async { try? await Task.sleep(for: .milliseconds(40)) }
}
