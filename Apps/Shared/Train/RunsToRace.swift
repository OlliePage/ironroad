import CryptoKit
import Foundation
import IronroadCore
import Observation

/// Past runs or walks and whoever is chosen from them to run with. What the
/// server said last is kept on the device, because a run often starts where
/// there is no signal.
@MainActor @Observable
final class RunsToRace {
    @MainActor struct Services {
        /// Nil while no server is connected.
        var client: () -> SkillsAPIClient?
        /// `ConnectionSettings.accountScope`: whose runs these are.
        var scope: () -> String
        /// The distances Apple Health has for a run that Ironroad did not record. Nil where there are none.
        var health: (RunHistoryItem) async -> ActivityTrackPayload? = { _ in nil }
        var directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ironroad/RunsToRace", isDirectory: true)
        var defaults = UserDefaults.standard
        var now: () -> Date = Date.init
    }

    private struct Kept: Codable {
        var version = 1
        var runs: [RunHistoryItem] = []
        var tracks: [String: ActivityTrackPayload] = [:]
    }

    static let mostRuns = 1_000

    let activity: ActivityType
    /// Nil for "No distance".
    var plannedMetres: Double?
    private(set) var chosen = GhostOffer.Row.setPace
    /// Of "Set a pace". Pressing it is a choice, and it is there next time.
    var pace: Double {
        get { openPace }
        set {
            (openPace, hasChosen) = (newValue, true)
            services.defaults.set(newValue, forKey: paceKey)
        }
    }
    private var openPace = 0.0
    private(set) var pickedID: String?
    private var kept = Kept()
    /// Whether the player has said who, so that runs still arriving do not change it.
    private var hasChosen = false
    @ObservationIgnored private let services: Services

    init(activity: ActivityType, plannedMetres: Double?, services: Services) {
        self.activity = activity
        self.plannedMetres = plannedMetres
        self.services = services
        if let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode(Kept.self, from: data), kept.version == 1 { self.kept = kept }
        settle()
    }

    #if DEBUG
    /// Made-up runs, for looking at the screens.
    convenience init(activity: ActivityType, plannedMetres: Double?, written: [RunHistoryItem], now: Date) {
        self.init(activity: activity, plannedMetres: plannedMetres, services: .init(
            client: { nil }, scope: { "written" }, directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            defaults: UserDefaults(suiteName: "written-runs")!, now: { now }))
        kept.runs = written
        settle()
    }
    #endif

    var runs: [RunHistoryItem] { kept.runs }

    var offers: [GhostOffer] {
        GhostChoices.offers(from: kept.runs, plannedMetres: plannedMetres, activity: activity, pace: pace, picked: pickedID, now: services.now(),
                            calendar: .current)
    }

    /// Whoever runs from START, with the track there is by now: START waits for nothing.
    var ghost: Ghost? { offers.first { $0.row == chosen }.flatMap(ghost(for:)) }

    func ghost(for offer: GhostOffer) -> Ghost? {
        GhostChoices.ghost(for: offer, track: offer.item.flatMap { kept.tracks[$0.id] }, activity: activity)
    }

    func choose(_ row: GhostOffer.Row) {
        (chosen, hasChosen) = (row, true)
        Task { await readTracks() }
    }

    func pick(_ run: RunHistoryItem) {
        pickedID = run.id
        choose(.history)
    }

    /// Asks the server for every run, and then for the tracks of those who may
    /// be raced. What was kept stands until the whole answer is here.
    func refresh() async {
        guard let client = services.client() else { return }
        var runs: [RunHistoryItem] = [], next: String?
        repeat {
            guard let page = try? await client.runHistory(activity, before: next) else { return }
            runs += page.items
            next = page.next
        } while next != nil && runs.count < Self.mostRuns
        kept.runs = runs
        let known = Set(runs.map(\.id))
        kept.tracks = kept.tracks.filter { known.contains($0.key) }
        settle()
        keep()
        await readTracks()
    }

    private func settle() {
        if pickedID.map({ id in !kept.runs.contains { $0.id == id } }) == true { pickedID = nil }
        if !hasChosen { openPace = GhostChoices.openingPace(lastSet: lastPace, history: kept.runs, activity: activity) }
        let offers = offers
        // A run that was chosen may have been deleted since.
        if !hasChosen || !offers.contains(where: { $0.row == chosen }) || chosen == .history && pickedID == nil { chosen = GhostChoices.first(of: offers) }
    }

    private func readTracks() async {
        for run in offers.compactMap(\.item) where kept.tracks[run.id] == nil {
            var track: ActivityTrackPayload?
            if run.hasTrack, let recordID = run.recordID { track = try? await services.client()?.activityTrack(recordID) }
            if track == nil, !run.hasTrack { track = await services.health(run) }
            guard let track else { continue }
            kept.tracks[run.id] = track
            keep()
        }
    }

    // MARK: - On the device

    private var paceKey: String { "ironroad.train.ghost-pace.\(activity.rawValue)" }
    private var lastPace: Double? { services.defaults.object(forKey: paceKey) as? Double }

    private var file: URL {
        let name = SHA256.hash(data: Data(services.scope().utf8)).map { String(format: "%02x", $0) }.joined()
        return services.directory.appendingPathComponent("\(name)-\(activity.rawValue).json")
    }

    /// Only a copy of what the server has, so losing it costs one read.
    private func keep() {
        try? FileManager.default.createDirectory(at: services.directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(kept).write(to: file, options: .atomic)
    }
}

extension SkillsAPIClient {
    func runHistory(_ activity: ActivityType, before: String? = nil) async throws -> RunHistoryPayload {
        var request = readRequest(path: ["activities", "history"])
        request.url?.append(queryItems: [.init(name: "kind", value: activity.rawValue), .init(name: "limit", value: "\(RunHistoryPayload.limits.upperBound)")]
            + (before.map { [.init(name: "before", value: $0)] } ?? []))
        return try await sendAPI(request, as: RunHistoryPayload.self)
    }

    func activityTrack(_ recordID: String) async throws -> ActivityTrackPayload {
        try await sendAPI(readRequest(path: ["activities", "track", recordID]), as: ActivityTrackPayload.self)
    }
}
