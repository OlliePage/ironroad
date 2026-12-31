import Foundation
import IronroadCore
import Observation

/// The Watch as a helper of a workout that is going on the iPhone.
@MainActor
protocol BesideHelping: AnyObject {
    /// START on the iPhone. False, with nothing begun, when somebody else plays there,
    /// the Watch has a workout of its own, or Health gives it no session. Nil is a lift.
    @discardableResult func asked(_ kind: WorkoutRecordingKind?) async -> Bool
    func received(_ data: Data)
    func linkLost(at: Date)
    func tick(now: Date)
}

/// Lends the iPhone's workout this Watch's heart rate, and taps the wrist for it.
///
/// It has a session of Apple's to itself, which is thrown away in every way that
/// it can end: the workout is the iPhone's to save, and Health must not hold two.
/// It has no server, no file and no list of workouts to put one in.
@MainActor @Observable
final class WatchBesideSession: BesideHelping {
    @MainActor struct Services {
        var now: () -> Date = Date.init
        var sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        /// False while the Watch has a workout of its own, or may have.
        var isFree: () async -> Bool = { false }
        /// Whether a workout is of this Watch's player, by the mark that came with it, if one did.
        var isThisPlayers: (_ mark: String?) -> Bool = { _ in true }
        var haptic: (WatchOutcomeHaptic) -> Void = { _ in }
        /// Of so many beats a minute, 1 to 5. Nil until the player's own figures are known.
        var zone: (Double) -> Int? = { _ in nil }
        var trial: TrialRecordFile?
        /// The other way to the iPhone, for when Apple's shared session carries nothing.
        var wire: (any BesideWire)?
        /// The way to an iPad, which may have no iPhone near it.
        var pad: (any BesideWire)?
    }

    /// Without a word from the iPhone. It may have been switched off, or left at home.
    static let givesUpAfter: TimeInterval = 900
    /// While the iPhone cannot be heard.
    static let looksEvery: TimeInterval = 15
    /// Before the iPhone is asked the other way, and between two askings.
    static let asksOnWireAfter: TimeInterval = 3, asksOnWireEvery: TimeInterval = 5
    /// Of a race the iPhone says something every second. After this long without a word it is asked the other way.
    static let raceIsQuietAfter: TimeInterval = 8
    /// A heart that has not been read by then will not be: Health may have been told no.
    static let heartIsLateAfter: TimeInterval = 30

    private(set) var isHelping = false
    /// Since when the iPhone cannot be heard, as Apple says. Silence alone is
    /// nothing: a locked iPhone has nothing to say during a set.
    private(set) var lostAt: Date?
    var rowReturns: WatchRowReturns?
    private var reader = BesideReader()
    private(set) var beganAt = Date.distantPast
    /// What the iPhone asked for help with. Nil is a lift.
    private var askedFor: WorkoutRecordingKind?
    /// Which way the last word came, and so which way the heart goes back.
    @ObservationIgnored private var isOnWire = false
    /// The workout is on an iPad, and no iPhone has a part in it.
    private(set) var helpsPad = false
    private var wire: (any BesideWire)? { helpsPad ? services.pad : services.wire }
    @ObservationIgnored private var wireAskedAt = Date.distantPast
    private var hasHeart = false
    /// The race of a row or a ride, which is drawn on between messages.
    private(set) var road = BesideRoad()
    /// Time in each zone, by this Watch's own heart rate. It is shown, and goes nowhere.
    private var zones = HeartZoneClock()
    /// The clock when the Watch came, if it was late. What went before that is in no zone.
    private var zonesFrom: Double?

    @ObservationIgnored private let session: any WatchWorkoutKeeping
    @ObservationIgnored private let services: Services
    /// Goes up with every beginning and every end, so that an answer about one never settles another.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var heardAt = Date.distantPast
    @ObservationIgnored private var lookedAt = Date.distantPast
    @ObservationIgnored private var toldAt: Date?
    /// The end of the last rest that is done with, tapped or slept through.
    @ObservationIgnored private var restTapped: Date?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var leaving = Task<Void, Never> {}

    /// The session is this one's alone. The player's own workout has another.
    init(session: any WatchWorkoutKeeping, services: Services) {
        self.session = session
        self.services = services
        session.stateChanged = { [weak self] in self?.sessionChanged() }
        services.wire?.listen { [weak self] in if self?.helpsPad == false { self?.hear($0, onWire: true) } }
        services.pad?.listen { [weak self] in if self?.helpsPad == true { self?.hear($0, onWire: true) } }
    }

    private var now: Date { services.now() }

    /// The workout on the iPhone, as it last said. Nil until it has, and when there is none.
    var state: BesideState? { isHelping ? reader.state : nil }
    /// What it is, from the moment it is asked.
    var activity: ActivityType? { isHelping ? state.map(\.activity) ?? askedFor?.activity : nil }
    func pulse(at now: Date) -> Int? { isHelping ? session.pulse(at: now) : nil }
    /// Health gives no heart rate, and never says why.
    func heartIsMissing(at now: Date) -> Bool { isHelping && !hasHeart && now.timeIntervalSince(beganAt) >= Self.heartIsLateAfter }
    /// The five add up to the clock, or to the time since the Watch came if that was late.
    func zoneSeconds(at now: Date) -> [Double] { counted(to: now).seconds }

    // MARK: - From beginning to end

    @discardableResult
    func asked(_ kind: WorkoutRecordingKind?) async -> Bool { await asked(kind, byPad: false) }

    /// An iPad's word opened with the player's own key, so it needs no mark.
    func asked(_ kind: WorkoutRecordingKind?, byPad: Bool) async -> Bool {
        // The iPhone calls for the iPad as well, which this Watch may have joined already.
        if isHelping, helpsPad != byPad, lostAt == nil { return false }
        guard byPad || services.isThisPlayers(nil), await services.isFree() else { return false }
        // Asked again, it begins afresh, whatever became of the last one.
        await letGo().value
        // The player may have pressed START here meanwhile.
        guard await services.isFree() else { return false }
        guard !isHelping else { return true }
        turn += 1
        let own = turn, began = now
        (isHelping, reader, lostAt, hasHeart, toldAt) = (true, BesideReader(), nil, false, nil)
        (beganAt, heardAt, lookedAt) = (began, began, began)
        (road, zones, zonesFrom) = (BesideRoad(), HeartZoneClock(), nil)
        (askedFor, helpsPad, isOnWire, wireAskedAt) = (kind, byPad, byPad, .distantPast)
        let readings = session.pulses()
        listening = Task { [weak self] in
            for await reading in readings {
                self?.count(reading)
                self?.tell(reading)
            }
        }
        await session.help(kind, at: began)
        // Let go meanwhile: the player began a workout here, or Health said no.
        guard own == turn else { return false }
        guard session.state == .running else {
            letGo()
            return false
        }
        // Health's question may have been open for minutes, and only now is there a heart to wait for.
        // The clock runs before Apple answers, because it has been seen never to.
        let runs = now
        (beganAt, heardAt, lookedAt) = (runs, runs, runs)
        follow()
        let isShown = byPad ? true : await mirror()
        guard own == turn else { return false }
        guard isShown || wire != nil else {
            letGo()
            return false
        }
        note(.link(.helping))
        return true
    }

    private func mirror() async -> Bool {
        do {
            try await session.mirror(received: { [weak self] in self?.received($0) }, lost: { [weak self] in
                guard let self, !isOnWire else { return }
                linkLost(at: now)
            })
            return true
        } catch { return false }
    }

    /// Ends it and leaves nothing in Health: once, however many reasons come
    /// together. What it gives back is over when the session is.
    @discardableResult
    func letGo() -> Task<Void, Never> {
        guard isHelping else { return leaving }
        turn += 1
        note(.link(.ended))
        (isHelping, reader, lostAt, road) = (false, BesideReader(), nil, BesideRoad())
        listening?.cancel()
        clock?.cancel()
        leaving = Task { [session] in await session.discard() }
        rowReturns?.check()
        return leaving
    }

    /// Apple opened the app again because a session was still going, and it is
    /// of no workout of this Watch's. The iPhone can ask again.
    func openedAgain() async {
        guard !isHelping else { return }
        await session.discardHelper()
    }

    /// Refused, failed, or another app has begun a workout.
    private func sessionChanged() {
        switch session.state {
        case .idle, .running: break
        case .refused, .takenByAnotherApp, .failed: letGo()
        }
    }

    // MARK: - What the iPhone says

    func received(_ data: Data) { if !helpsPad { hear(data, onWire: false) } }

    /// Bluetooth to the iPad has gone.
    func padLost() { if helpsPad { linkLost(at: now) } }

    private func hear(_ data: Data, onWire: Bool) {
        guard isHelping else { return }
        // Before anything of it is shown or felt, and before a heartbeat has gone out for it.
        if !helpsPad, let told = BesideState(data), !services.isThisPlayers(told.player) {
            letGo()
            return
        }
        lostAt = nil
        isOnWire = onWire
        let before = reader.state, isFirst = before == nil
        let taps = reader.take(data)
        if let accepted = reader.state, accepted != before { rowReturns?.observe(accepted) }
        if let tap = rivalTap(before: before, after: reader.state) {
            // Two boats passed in one stroke should feel like one pass.
            services.haptic(tap)
        } else {
            play(taps)
        }
        // One of another workout, or of an app too new to read, is no word about this one.
        if reader.state != before { heardAt = now }
        road.take(reader.state, at: now)
        if isFirst, let state = reader.state {
            let gone = state.activeSeconds(at: now)
            // It is asked at START, and takes a moment to come. Those first seconds are in the lowest zone.
            zonesFrom = gone > Self.heartIsLateAfter ? gone : 0
        }
        guard reader.state?.ended != true else {
            letGo()
            return
        }
        // It could not be sent before there was a workout to send it for.
        if isFirst, let pulse = session.latest {
            let reading = HeartRateReading(beats: Double(pulse.beatsPerMinute), at: pulse.at)
            count(reading)
            tell(reading)
        }
        tick(now: now)
    }

    /// A pass lasts several messages on screen but gets one tap. Attaching in the
    /// middle of a race or coming out of a pause must not replay an earlier pass.
    private func rivalTap(before: BesideState?, after: BesideState?) -> WatchOutcomeHaptic? {
        guard let before, let after, after.revision > before.revision, after.kind == .row || after.kind == .ride, !after.ended,
              before.pausedAt == nil, after.pausedAt == nil, let rival = after.race?.rival else { return nil }
        guard let prior = before.race?.rival else {
            return rival.joinedFor < RowRivalInstant.momentSeconds ? .rivalJoined : nil
        }
        if rival.passedFor != nil, prior.passedFor == nil { return .overtake }
        if rival.fellFor != nil, prior.fellFor == nil { return .overtaken }
        return nil
    }

    private func play(_ taps: [BesideReader.Tap]) {
        for tap in taps {
            let haptic: WatchOutcomeHaptic = switch tap {
            case .record: .record
            case .overtake: .overtake
            case .overtaken: .overtaken
            }
            services.haptic(haptic)
        }
    }

    func linkLost(at: Date) {
        guard isHelping, lostAt == nil else { return }
        (lostAt, lookedAt) = (at, at)
        note(.linkDropped)
        follow()
    }

    /// Everything that is due by now. It goes by dates alone, so it may be asked
    /// at any moment, and the rest ends on time with the iPhone out of reach.
    func tick(now: Date) {
        guard isHelping else { return }
        if let rest = reader.state?.rest, now >= rest.endsAt, restTapped != rest.endsAt {
            restTapped = rest.endsAt
            if RestTap.isDue(at: now, endsAt: rest.endsAt) {
                services.haptic(.restOver)
                note(.restIsOver(by: .tap, endsAt: rest.endsAt, now: now))
            }
        }
        guard now.timeIntervalSince(heardAt) < Self.givesUpAfter else {
            note(.link(.silent))
            letGo()
            return
        }
        if isUnheard, now.timeIntervalSince(lookedAt) >= Self.looksEvery {
            lookedAt = now
            // It is back once the iPhone has said something. One look that is never answered does not hold up the next.
            if !helpsPad { Task { _ = await mirror() } }
        }
        if let wire, let due = wireIsDue, now >= due {
            wireAskedAt = now
            Task { try? await wire.tell(BesideState.hello) }
        }
        // Nobody says when the other way is gone.
        if isOnWire, lostAt == nil, isRacing, now.timeIntervalSince(heardAt) >= Self.looksEvery { linkLost(at: now) }
        follow()
    }

    private var isRacing: Bool { reader.state?.race != nil && reader.state?.pausedAt == nil }
    /// When the iPhone is to be asked the other way. Nil while it is heard as it should be.
    private var wireIsDue: Date? {
        guard wire != nil else { return nil }
        let first = isUnheard ? beganAt.addingTimeInterval(Self.asksOnWireAfter) : isRacing ? heardAt.addingTimeInterval(Self.raceIsQuietAfter) : nil
        return first.map { max($0, wireAskedAt.addingTimeInterval(Self.asksOnWireEvery)) }
    }

    /// The iPhone has gone, or has said nothing yet, though it says at once how the workout stands.
    private var isUnheard: Bool { lostAt != nil || reader.state == nil }

    /// Whether it taps for the rest that ends about now. With that rest never heard of, it does not.
    func tapsForRest(at now: Date) -> Bool {
        isHelping && [reader.state?.rest?.endsAt, restTapped].contains { $0.map { abs(now.timeIntervalSince($0)) <= RestTap.within } ?? false }
    }

    /// Sleeps until the next thing is due.
    private func follow() {
        clock?.cancel()
        guard isHelping else { return }
        let now = now
        let rest = reader.state?.rest.flatMap { $0.endsAt == restTapped ? nil : $0.endsAt }
        let look = isUnheard ? lookedAt.addingTimeInterval(Self.looksEvery) : nil
        guard let next = [heardAt.addingTimeInterval(Self.givesUpAfter), rest, look, wireIsDue].compactMap({ $0 }).min() else { return }
        let wait = max(0, next.timeIntervalSince(now)), sleep = services.sleep
        clock = Task { [weak self] in
            // A hair late, never early.
            do { try await sleep(.milliseconds(Int(wait * 1_000) + 20)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            tick(now: self.now)
        }
    }

    /// Send a request back on the same link as the pulse. The host alone
    /// changes the workout, including the final save or discard.
    func requestRow(_ action: BesideRowAction, for shown: BesideState) {
        let command = BesideRowCommand(shown, action: action, at: now)
        guard lostAt == nil, let state, command.applies(to: state, now: now), let data = command.data else { return }
        let via = isOnWire ? wire : nil
        Task {
            guard lostAt == nil, let latest = self.state, command.applies(to: latest, now: now) else { return }
            do {
                if let via { try await via.tell(data) } else { try await session.send(data) }
            } catch {
                if self.state?.workoutID == state.workoutID { services.haptic(.refused) }
            }
        }
    }

    // MARK: - What the heart says

    /// The time up to this beat belongs to the zone before it, as in a run of the Watch's own.
    /// It goes by the beat's own second: a busy Watch may hand it over late.
    private func count(_ reading: HeartRateReading) {
        guard isHelping, reader.state != nil else { return }
        zones = counted(to: min(now, reading.at))
        zones.add(0, zone: services.zone(reading.beats))
    }

    private func counted(to now: Date) -> HeartZoneClock {
        var zones = zones
        if let state = reader.state, let zonesFrom {
            zones.add(state.activeSeconds(at: now) - zonesFrom - zones.seconds.reduce(0, +), zone: nil)
        }
        return zones
    }

    /// Once a second at most. One that is not heard is not sent again: the next is on its way.
    private func tell(_ reading: HeartRateReading) {
        guard isHelping else { return }
        hasHeart = true
        guard let id = reader.state?.workoutID, !id.isEmpty, toldAt.map({ abs(now.timeIntervalSince($0)) >= 1 }) ?? true,
              let data = BesidePulse(workoutID: id, beatsPerMinute: Int(reading.beats.rounded()), at: reading.at).data else { return }
        toldAt = now
        if isOnWire, let wire { Task { try? await wire.tell(data) } } else { Task { [session] in try? await session.send(data) } }
    }

    private func note(_ event: TrialEvent) { services.trial?.add(event, kind: "helping", at: now, of: beganAt) }
}

extension WatchTrain {
    /// Lets this Watch help with the iPhone's workouts, through a session that is
    /// the helper's alone. The player's own comes first: two cannot be on at once.
    func lend(_ helper: any WatchWorkoutKeeping, _ services: WatchBesideSession.Services) {
        var services = services
        services.isFree = { [weak self] in await self?.isFree() ?? false }
        services.zone = { [weak self] in self?.run?.live.zone(of: $0) }
        let beside = WatchBesideSession(session: helper, services: services)
        session.willStart = { [weak beside] in await beside?.letGo().value }
        self.beside = beside
    }

    /// Whether the Watch has no workout of its own, and so may help with the
    /// iPhone's. What is on the disk counts, because Apple may have opened the app
    /// only to ask; and one that will not open yet may be there. A finish that is
    /// saved is only a page.
    func isFree() async -> Bool {
        store.load()
        if let run, !run.live.hasLooked { await run.load() }
        guard !isStarting, !isSaving, store.workout == nil, store.problem != .couldNotOpen, session.state != .running else { return false }
        guard let run else { return true }
        return !run.isStarting && !run.isSaving && run.live.body == nil && run.live.problem != .couldNotOpen
    }

    /// Whether the wrist is tapped for this from here, so that the system's notice of it would be a second tap. The iPhone's
    /// come here as well, and one of something this Watch knows nothing of is the only word of it.
    func taps(for category: String, at now: Date) -> Bool {
        isBusy || category == RestAlert.category && beside?.tapsForRest(at: now) == true
    }

    /// After `recoverSession`. A run that waits to be saved may still need the session that is there.
    func throwAwayHelper() async {
        guard await isFree(), run?.live.unsent.isEmpty != false else { return }
        await beside?.openedAgain()
    }
}

/// The helper disappears as soon as the recorder ends the session. The verified
/// result may arrive much later, especially if the saved row was offline.
/// Keep only the run IDs and acknowledgements locally. A win, a save command
/// and even a matching item in the bag are never proof of a return.
@MainActor @Observable
final class WatchRowReturns {
    private struct Entry: Codable {
        let runID: UUID
        let at: Date
        var done = false
    }

    struct Drop: Equatable {
        let runID: UUID
        let item: ItemDefinition
        fileprivate let owner: ReadRequestIdentity
    }

    private let identity: () -> ReadRequestIdentity?
    private let read: (UUID) async throws -> RivalRowReceipt
    private let received: () -> Void
    private let defaults: UserDefaults
    private let now: () -> Date
    private let sleep: (Duration) async throws -> Void
    @ObservationIgnored private var retry: Task<Void, Never>?
    private var shown: Drop?
    var drop: Drop? { shown?.owner == identity() ? shown : nil }

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init,
         sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         identity: @escaping () -> ReadRequestIdentity?, read: @escaping (UUID) async throws -> RivalRowReceipt,
         received: @escaping () -> Void = {}) {
        self.defaults = defaults
        self.now = now
        self.sleep = sleep
        self.identity = identity
        self.read = read
        self.received = received
    }

    private func key(_ owner: ReadRequestIdentity) -> String { "ironroad.watch.rowReturns." + owner.scope }

    private func entries(_ owner: ReadRequestIdentity) -> [Entry] {
        guard let data = defaults.data(forKey: key(owner)),
              let saved = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        // A discarded finish never settles. Bound how long it can cause reads.
        let cutoff = now().addingTimeInterval(-7 * 86400)
        return saved.filter { $0.at > cutoff }
    }

    private func save(_ entries: [Entry], for owner: ReadRequestIdentity) {
        guard owner == identity(), let data = try? JSONEncoder().encode(Array(entries.prefix(16))) else { return }
        defaults.set(data, forKey: key(owner))
    }

    func observe(_ state: BesideState) {
        guard !state.ended, state.kind == .row, state.row?.phase == .finish,
              state.row?.canReceiveDrop == true, state.rivalResult?.youWon == true,
              let id = UUID(uuidString: state.workoutID), let owner = identity() else { return }
        let queue = entries(owner)
        guard !queue.contains(where: { $0.runID == id }) else { return }
        save([Entry(runID: id, at: now())] + queue, for: owner)
    }

    func stop() {
        retry?.cancel()
        retry = nil
        if shown?.owner != identity() { shown = nil }
    }

    /// Called when the helper leaves, when the wrist wakes and on reconnection.
    /// The recorder sends the track after saving, so allow the two writes to land.
    @discardableResult
    func check() -> Task<Void, Never>? {
        guard let owner = identity(), drop == nil, entries(owner).contains(where: { !$0.done }) else { return nil }
        if let retry { return retry }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { retry = nil } }
            for delay in [0, 2, 8, 20] {
                if delay > 0 {
                    do { try await sleep(.seconds(delay)) } catch { return }
                }
                guard !Task.isCancelled, owner == identity() else { return }
                for entry in entries(owner) where !entry.done {
                    let receipt = try? await read(entry.runID)
                    guard !Task.isCancelled, owner == identity() else { return }
                    guard let receipt, receipt.runID == entry.runID, receipt.settled else { continue }
                    guard let id = receipt.itemID else {
                        acknowledge(entry.runID, for: owner)
                        continue
                    }
                    guard id == "stoker_gauntlets", let item = ItemCatalog.item(ItemID(rawValue: id)),
                          item.kind == .cosmetic, item.slot == .hands else { continue }
                    shown = Drop(runID: entry.runID, item: item, owner: owner)
                    received()
                    return
                }
                if !entries(owner).contains(where: { !$0.done }) { return }
            }
        }
        retry = task
        return task
    }

    private func acknowledge(_ id: UUID, for owner: ReadRequestIdentity) {
        var queue = entries(owner)
        guard let index = queue.firstIndex(where: { $0.runID == id }) else { return }
        queue[index].done = true
        save(queue, for: owner)
    }

    func dismiss(_ result: Drop) {
        guard result == drop else { return }
        acknowledge(result.runID, for: result.owner)
        shown = nil
        check()
    }
}
