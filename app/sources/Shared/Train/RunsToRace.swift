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
        /// When the runs began that this device has still to send. Nil while it cannot say.
        var stillToSend: () -> [Date]? = { [] }
    }

    /// Enough for the medals to be right: the quickest may be years old.
    private static let mostRuns = 1_000

    private struct Kept: Codable {
        var version = 1
        var runs: [RunHistoryItem] = []
        var tracks: [String: ActivityTrackPayload] = [:]
        /// Who won the runs that ended here, the newest last, until the server's list says it. Missing in a file that an older app wrote.
        var raced: [RacedRun]?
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
            forgetRematch()
            services.defaults.set(newValue, forKey: paceKey)
        }
    }
    private var openPace = 0.0
    private(set) var pickedID: String?
    /// The medals that run along as well. None until one is switched on, and
    /// then kept on the device for each player and each kind of workout.
    private(set) var medalsOn = Set<Medal>()
    private var kept = Kept()
    /// RACE IT AGAIN was pressed: whoever it is waits here until the next START, or until somebody else is chosen.
    private(set) var rematch: Rematch?
    /// Whether the player has said who, so that runs still arriving do not change it.
    private var hasChosen = false
    @ObservationIgnored private let services: Services

    init(activity: ActivityType, target: WorkoutTarget, services: Services) {
        self.activity = activity
        self.target = target
        self.services = services
        rematch = services.defaults.data(forKey: rematchKey).flatMap { try? JSONDecoder().decode(Rematch.self, from: $0) }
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

    /// The medals at today's distance, or that today's time stands for, or at the nearest that has any. Nil before the first run.
    var medals: MedalOffer? {
        medalKind.flatMap { GhostChoices.medals(from: ranked, target: target, kind: $0) }
    }

    /// Runs indoors and out share their medals, and rides do not.
    private var ranked: [RunHistoryItem] { activity == .cycling ? alike : kept.runs }

    /// The medals that newer runs took, by the run that had them.
    var lostMedals: [String: MedalLost] { medalKind.map { GhostChoices.lost(in: ranked, kind: $0) } ?? [:] }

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
        forgetRematch()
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
        // Asked before the list is: what is saved while it is on its way cannot be in it.
        let sent = services.stillToSend().map { waiting in (kept.raced ?? []).filter { race in !waiting.contains(where: race.isOf) } } ?? []
        var runs: [RunHistoryItem] = [], next: String?
        repeat {
            guard let page = try? await client.activityHistory(kind: activity, limit: RunHistoryPayload.limits.upperBound, before: next) else { return }
            runs += page.items
            next = page.next
        } while next != nil && runs.count < Self.mostRuns
        kept.runs = runs
        let known = Set(runs.map(\.id))
        kept.tracks = kept.tracks.filter { known.contains($0.key) }
        // The list has the last word. It says who won, or a run that was sent is no longer in it: deleted, and its race with it.
        kept.raced = kept.raced?.filter { race in runs.first { race.isOf($0.startedAt) }.map { $0.wonBy == nil } ?? !sent.contains(race) }
        settle()
        keep()
        await tellWhoWon(client)
        await readTracks()
    }

    /// Runs that the server had before it could keep who won them. Until it takes that, this device goes by its own word.
    private func tellWhoWon(_ client: SkillsAPIClient) async {
        var told: [RacedRun] = [], races: [RaceWinnersSubmission.Race] = []
        for race in (kept.raced ?? []).prefix(RaceWinnersSubmission.most) {
            guard let recordID = kept.runs.first(where: { race.isOf($0.startedAt) })?.recordID else { continue }
            told.append(race)
            races.append(.init(recordID: recordID, wonBy: race.wonBy))
        }
        guard !races.isEmpty, await client.keepRaces(races) else { return }
        for race in told {
            guard let index = kept.runs.firstIndex(where: { race.isOf($0.startedAt) }) else { continue }
            kept.runs[index].wonBy = race.wonBy
        }
        kept.raced?.removeAll(where: told.contains)
        keep()
    }

    private func settle() {
        let alike = alike
        if pickedID.map({ id in !alike.contains { $0.id == id } }) == true { pickedID = nil }
        if !hasChosen { openPace = GhostChoices.openingPace(lastSet: lastPace, history: alike.isEmpty ? kept.runs : alike, activity: activity) }
        // Whoever is to be raced again comes before last time, and their runs may still be on the way.
        let again = hasChosen || rematch?.kind.isIndoor != isIndoor ? nil : rematch
        if let runID = again?.runID, alike.contains(where: { $0.id == runID }) { pickedID = runID }
        if let pace = again?.pace { openPace = pace }
        let offers = offers
        if let again, let row = Self.row(of: again, in: offers) { return chosen = row }
        // A run that was chosen may have been deleted since.
        if !hasChosen || !offers.contains(where: { $0.row == chosen }) || chosen == .history && pickedID == nil { chosen = GhostChoices.first(of: offers) }
    }

    // MARK: - The race as it ended

    /// Written down as a run is saved.
    func keep(raceOf body: RunBody, at now: Date) {
        var raced = (kept.raced ?? []).filter { !$0.isOf(body.clock.startedAt) }
        raced.append(RacedRun(startedAt: body.clock.startedAt, isIndoor: body.isIndoor, wonBy: body.raceWinner(at: now)))
        kept.raced = Array(raced.suffix(Self.mostRuns))
        keep()
    }

    /// Who won, and the score with this run in it. Nil with nobody raced.
    func end(of body: RunBody, at now: Date) -> RaceEnd? {
        let own = ExercisePageCopy.own(body.kind, in: kept.runs), raced = (kept.raced ?? []).filter { $0.isIndoor == body.isIndoor }
        return RaceEnd(body.raceResults(at: now), before: GhostScore(own, raced: raced, before: body.clock.startedAt))
    }

    /// The day the ghost's own run was.
    func day(of ghost: Ghost) -> Date? { ghost.runID.flatMap { id in kept.runs.first { $0.id == id }?.startedAt } }

    /// Where a run with no medal stands. Nil before there is anything to set it beside.
    func standing(of body: RunBody, at now: Date) -> MedalStanding? {
        guard !kept.runs.isEmpty, body.hasDistance, let metres = body.distance, let kind = MedalKind(body.activity, isIndoor: body.isIndoor) else { return nil }
        return GhostChoices.standing(metres: metres, raceSeconds: body.clock.raceSeconds(at: body.end(at: now)), startedAt: body.clock.startedAt,
                                     among: activity == .cycling ? ExercisePageCopy.own(body.kind, in: kept.runs) : kept.runs, kind: kind)
    }

    func raceAgain(_ next: Rematch) {
        rematch = next
        services.defaults.set(try? JSONEncoder().encode(next), forKey: rematchKey)
        hasChosen = false
        settle()
        Task { await readTracks() }
    }

    /// It has begun, or somebody else was chosen.
    func forgetRematch() {
        guard rematch != nil else { return }
        rematch = nil
        services.defaults.removeObject(forKey: rematchKey)
    }

    private static func row(of next: Rematch, in offers: [GhostOffer]) -> GhostOffer.Row? {
        if let runID = next.runID { return offers.first { [.lastTime, .history].contains($0.row) && $0.item?.id == runID }?.row }
        return next.pace == nil ? offers.first { $0.row == .usual }?.row : .setPace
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

    // MARK: - Rook’s pennant

    /// The row that won this device's pennant. A receipt arriving off-screen still counts.
    var pennantRow: UUID? {
        activity == .rowing ? Self.pennantRow(for: services.scope(), in: services.defaults) : nil
    }

    static func pennantRow(for scope: String, in defaults: UserDefaults) -> UUID? {
        guard !scope.isEmpty, let id = defaults.string(forKey: pennantKey(scope)) else { return nil }
        return UUID(uuidString: id)
    }

    /// One chance in eight on a measured win. A different UUID byte decides whether Rook
    /// entered the race. Retries always give the same answer and cannot replace a prize.
    static func awardPennant(for body: RunBody, receipt: HealthActivityReceiptPayload, scope: String, defaults: UserDefaults) {
        // A deleted outing also gets a receipt on retry, with no XP. A pending or linked
        // copy can carry another outing's ID. Only count this row's own award.
        guard !scope.isEmpty, body.activity == .rowing, case .accepted(let id) = body.save,
              receipt.submissionID == id, receipt.activityID == ActivityAwards.activityID(foundingRecordID: id),
              receipt.linkState == .founding || receipt.linkState == .separated,
              receipt.baseXP.contains(where: { $0.xp > 0 }), body.runID.uuid.14 < 32,
              let end = body.finishPressedAt, body.rivalResult(at: end)?.canRoll == true else { return }
        let key = pennantKey(scope)
        if defaults.string(forKey: key) == nil { defaults.set(body.runID.uuidString, forKey: key) }
    }

    private static func pennantKey(_ scope: String) -> String { "ironroad.train.rook-pennant.\(name(scope))" }

    // MARK: - On the device

    private var paceKey: String { "ironroad.train.ghost-pace.\(Self.name(services.scope())).\(activity.rawValue)" }
    private var lastPace: Double? { services.defaults.object(forKey: paceKey) as? Double }

    private var rematchKey: String { "ironroad.train.rematch.\(Self.name(services.scope())).\(activity.rawValue)" }

    private static func medalsKey(_ activity: ActivityType, _ scope: String) -> String { "ironroad.train.medal-ghosts.\(name(scope)).\(activity.rawValue)" }

    private static func medalsRevisionKey(_ scope: String) -> String { "ironroad.train.medal-ghosts.\(name(scope)).revision" }

    private static func name(_ scope: String) -> String { SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined() }

    private var file: URL { services.directory.appendingPathComponent("\(Self.name(services.scope()))-\(activity.rawValue).json") }

    /// Only a copy of what the server has, and who won the runs it has not heard of yet.
    private func keep() {
        try? OutOfBackups.makeFolder(services.directory)
        try? JSONEncoder().encode(kept).write(to: file, options: .atomic)
    }
}
