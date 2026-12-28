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
        /// The medals were switched here, which the iPhone's Watch goes by as well.
        var switched: () -> Void = {}
    }

    /// Enough for the medals to be right: the quickest may be years old.
    private static let mostRuns = 1_000

    private struct Kept: Codable {
        var version = 1
        var runs: [RunHistoryItem] = []
        var tracks: [String: ActivityTrackPayload] = [:]
    }

    let activity: ActivityType
    /// The distance, the time or neither that is set, which the offers and the medals go by.
    var target: WorkoutTarget
    /// Nobody outdoors is raced by a run on a treadmill, nor the other way round.
    var isIndoor = false {
        didSet { if isIndoor != oldValue { settle() } }
    }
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

    init(activity: ActivityType, target: WorkoutTarget, services: Services) {
        self.activity = activity
        self.target = target
        self.services = services
        medalsOn = Set((services.defaults.stringArray(forKey: Self.medalsKey(activity, services.scope())) ?? []).compactMap(Medal.init(rawValue:)))
        if let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode(Kept.self, from: data), kept.version == 1 { self.kept = kept }
        settle()
    }

    #if DEBUG
    /// Made-up runs, for looking at the screens.
    convenience init(activity: ActivityType, target: WorkoutTarget, written: [RunHistoryItem], now: Date) {
        self.init(activity: activity, target: target, services: .init(
            client: { nil }, scope: { "written" }, directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            defaults: UserDefaults(suiteName: "written-runs")!, now: { now }))
        kept.runs = written
        set(medals: [])
        settle()
    }
    #endif

    var runs: [RunHistoryItem] { kept.runs }
    /// Those done where this one is about to be. The medals of a run go by them all.
    var alike: [RunHistoryItem] { ExercisePageCopy.own(.init(activity: activity, isIndoor: isIndoor), in: kept.runs) }

    /// Seconds a kilometre, by the last ten. Nil before there are two.
    var usualPace: Double? { GhostChoices.usual(alike) }

    var offers: [GhostOffer] {
        GhostChoices.offers(from: alike, target: target, activity: activity, isIndoor: isIndoor, pace: pace, picked: pickedID, now: services.now(),
                            calendar: .current)
    }

    /// Whoever runs from START, with the track there is by now: START waits for nothing.
    var ghost: Ghost? { offers.first { $0.row == chosen }.flatMap(ghost(for:)) }

    func ghost(for offer: GhostOffer) -> Ghost? {
        guard var ghost = GhostChoices.ghost(for: offer, track: offer.item.flatMap { kept.tracks[$0.id] }, activity: activity) else { return nil }
        ghost.medal = MedalGhosts.withYou(medals?.holders ?? [], ghost: ghost)
        return ghost
    }

    // MARK: - Medals

    /// What they are won at.
    var medalKind: MedalKind? { MedalKind(activity, isIndoor: isIndoor) }

    /// The medals at today's distance, or at the nearest that has any. Nil before the first run.
    var medals: MedalOffer? {
        medalKind.flatMap { GhostChoices.medals(from: activity == .cycling ? alike : kept.runs, plannedMetres: target.metres, kind: $0) }
    }

    /// Those that are switched on, ready to run from START.
    var medalGhosts: [MedalGhost] { medalGhosts(medalsOn) }

    func medalGhosts(_ on: Set<Medal>) -> [MedalGhost] { MedalGhosts.make(medals?.holders ?? [], on: on, tracks: kept.tracks) }

    func set(medals: Set<Medal>) {
        medalsOn = medals
        let (defaults, scope) = (services.defaults, services.scope())
        defaults.set(Medal.allCases.filter(medals.contains).map(\.rawValue), forKey: Self.medalsKey(activity, scope))
        let revision = WatchMedalSwitches.revision(after: Self.medalsRevision(in: defaults, scope), at: services.now())
        defaults.set(NSNumber(value: revision), forKey: Self.medalsRevisionKey(scope))
        services.switched()
        Task { await readTracks() }
    }

    /// The switches of every kind of outing, as this device keeps them for one player.
    static func switches(in defaults: UserDefaults, scope: String) -> WatchMedalSwitches? {
        let kept: [(ActivityType, Set<Medal>)] = ActivityType.allCases.compactMap { activity in
            defaults.stringArray(forKey: medalsKey(activity, scope)).map { (activity, Set($0.compactMap(Medal.init(rawValue:)))) }
        }
        return WatchMedalSwitches(Dictionary(uniqueKeysWithValues: kept), revision: medalsRevision(in: defaults, scope))
    }

    /// Of the last switch of any kind. Nil if none was touched since they were first numbered.
    private static func medalsRevision(in defaults: UserDefaults, _ scope: String) -> Int64? {
        (defaults.object(forKey: medalsRevisionKey(scope)) as? NSNumber)?.int64Value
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
        } while next != nil && runs.count < Self.mostRuns
        kept.runs = runs
        let known = Set(runs.map(\.id))
        kept.tracks = kept.tracks.filter { known.contains($0.key) }
        settle()
        keep()
        await readTracks()
    }

    private func settle() {
        let alike = alike
        if pickedID.map({ id in !alike.contains { $0.id == id } }) == true { pickedID = nil }
        if !hasChosen { openPace = GhostChoices.openingPace(lastSet: lastPace, history: alike.isEmpty ? kept.runs : alike, activity: activity) }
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

    private var paceKey: String { "ironroad.train.ghost-pace.\(Self.name(services.scope())).\(activity.rawValue)" }
    private var lastPace: Double? { services.defaults.object(forKey: paceKey) as? Double }

    private static func medalsKey(_ activity: ActivityType, _ scope: String) -> String { "ironroad.train.medal-ghosts.\(name(scope)).\(activity.rawValue)" }

    private static func medalsRevisionKey(_ scope: String) -> String { "ironroad.train.medal-ghosts.\(name(scope)).revision" }

    private static func name(_ scope: String) -> String { SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined() }

    private var file: URL { services.directory.appendingPathComponent("\(Self.name(services.scope()))-\(activity.rawValue).json") }

    /// Only a copy of what the server has, so losing it costs one read.
    private func keep() {
        try? FileManager.default.createDirectory(at: services.directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(kept).write(to: file, options: .atomic)
    }
}
