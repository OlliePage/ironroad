import CryptoKit
import Foundation
import IronroadCore
import Observation

/// Past runs, walks or rides and whoever is chosen from them to run with. What the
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
        /// The Watch keeps fewer.
        var mostRuns = 1_000
    }

    private struct Kept: Codable {
        var version = 1
        var runs: [RunHistoryItem] = []
        var tracks: [String: ActivityTrackPayload] = [:]
    }

    let activity: ActivityType
    /// Of rides, those indoors or those outdoors. Nil for every run there is.
    let isIndoor: Bool?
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
    /// The medals that run along as well. None until one is switched on, and
    /// then kept on the device for each player and each kind of workout.
    private(set) var medalsOn = Set<Medal>()
    private var kept = Kept()
    /// Whether the player has said who, so that runs still arriving do not change it.
    private var hasChosen = false
    @ObservationIgnored private let services: Services

    init(activity: ActivityType, isIndoor: Bool? = nil, plannedMetres: Double?, services: Services) {
        self.activity = activity
        self.isIndoor = isIndoor
        self.plannedMetres = plannedMetres
        self.services = services
        medalsOn = Set((services.defaults.stringArray(forKey: Self.medalsKey(Self.sort(activity, isIndoor), services.scope())) ?? []).compactMap(Medal.init(rawValue:)))
        if let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode(Kept.self, from: data), kept.version == 1 { self.kept = kept }
        settle()
    }

    #if DEBUG
    /// Made-up runs, for looking at the screens.
    convenience init(activity: ActivityType, isIndoor: Bool? = nil, plannedMetres: Double?, written: [RunHistoryItem], now: Date) {
        self.init(activity: activity, isIndoor: isIndoor, plannedMetres: plannedMetres, services: .init(
            client: { nil }, scope: { "written" }, directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            defaults: UserDefaults(suiteName: "written-runs")!, now: { now }))
        kept.runs = written
        set(medals: [])
        settle()
    }
    #endif

    var runs: [RunHistoryItem] { GhostChoices.among(kept.runs, isIndoor: isIndoor) }
    /// What its medals are won at.
    var medalKind: MedalKind? { MedalKind(activity, isIndoor: isIndoor == true) }

    var offers: [GhostOffer] {
        GhostChoices.offers(from: kept.runs, plannedMetres: plannedMetres, activity: activity, isIndoor: isIndoor, pace: pace, picked: pickedID, now: services.now(),
                            calendar: .current)
    }

    /// Whoever runs from START, with the track there is by now: START waits for nothing.
    var ghost: Ghost? { offers.first { $0.row == chosen }.flatMap(ghost(for:)) }

    func ghost(for offer: GhostOffer) -> Ghost? {
        GhostChoices.ghost(for: offer, track: offer.item.flatMap { kept.tracks[$0.id] }, activity: activity)
    }

    // MARK: - Medals

    /// The medals at today's distance, or at the nearest that has any. Nil before the first run.
    var medals: MedalOffer? {
        medalKind.flatMap { GhostChoices.medals(from: runs, plannedMetres: plannedMetres, kind: $0) }
    }

    /// Those that are switched on, ready to run from START.
    var medalGhosts: [MedalGhost] { medalGhosts(medalsOn) }

    func medalGhosts(_ on: Set<Medal>) -> [MedalGhost] { MedalGhosts.make(medals?.holders ?? [], on: on, tracks: kept.tracks) }

    func set(medals: Set<Medal>) {
        medalsOn = medals
        services.defaults.set(Medal.allCases.filter(medals.contains).map(\.rawValue), forKey: Self.medalsKey(Self.sort(activity, isIndoor), services.scope()))
        Task { await readTracks() }
    }

    // MARK: - Who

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
            guard let page = try? await client.activityHistory(kind: activity, limit: RunHistoryPayload.limits.upperBound, before: next) else { return }
            runs += page.items
            next = page.next
        } while next != nil && runs.count < services.mostRuns
        kept.runs = runs
        let known = Set(runs.map(\.id))
        kept.tracks = kept.tracks.filter { known.contains($0.key) }
        settle()
        keep()
        await readTracks()
    }

    private func settle() {
        if pickedID.map({ id in !kept.runs.contains { $0.id == id } }) == true { pickedID = nil }
        if !hasChosen { openPace = GhostChoices.openingPace(lastSet: lastPace, history: runs, activity: activity) }
        let offers = offers
        // A run that was chosen may have been deleted since.
        if !hasChosen || !offers.contains(where: { $0.row == chosen }) || chosen == .history && pickedID == nil { chosen = GhostChoices.first(of: offers) }
    }

    private func readTracks() async {
        // All three medals, because one can still be switched on where there is no signal.
        let holders = Set((medals?.holders ?? []).map(\.effort.id))
        for run in offers.compactMap(\.item) + kept.runs.filter({ holders.contains($0.id) }) where kept.tracks[run.id] == nil {
            var track: ActivityTrackPayload?
            if run.hasTrack, let recordID = run.recordID { track = try? await services.client()?.activityTrack(recordID: recordID) }
            if track == nil, !run.hasTrack { track = await services.health(run) }
            guard let track else { continue }
            kept.tracks[run.id] = track
            keep()
        }
    }

    // MARK: - On the device

    /// Rides indoors keep a pace, medals and a file of their own.
    private static func sort(_ activity: ActivityType, _ isIndoor: Bool?) -> String { activity.rawValue + (isIndoor == true ? "-indoor" : "") }

    private var paceKey: String { "ironroad.train.ghost-pace.\(Self.sort(activity, isIndoor))" }
    private var lastPace: Double? { services.defaults.object(forKey: paceKey) as? Double }

    private static func medalsKey(_ sort: String, _ scope: String) -> String { "ironroad.train.medal-ghosts.\(name(scope)).\(sort)" }

    private static func name(_ scope: String) -> String { SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined() }

    private var file: URL { services.directory.appendingPathComponent("\(Self.name(services.scope()))-\(Self.sort(activity, isIndoor)).json") }

    /// Only a copy of what the server has, so losing it costs one read.
    private func keep() {
        try? FileManager.default.createDirectory(at: services.directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(kept).write(to: file, options: .atomic)
    }
}
