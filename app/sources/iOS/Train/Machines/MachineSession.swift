import Foundation
import IronroadCore
import Observation

/// The machine beside the player: the list to pick it from, the link to it, and
/// how far it says they have gone. There is one for the whole app, because one
/// machine takes one app at a time and must be let go of.
@MainActor @Observable
final class MachineSession {
    private(set) var state = MachineLinkState.idle
    private(set) var rows: [NearbyMachines.Row] = []
    private(set) var note: MachineMiss?
    /// It has looked for ten seconds and found none to offer.
    private(set) var hasFoundNothing = false
    // Neither is watched by a view: they change four times a second, and a page is drawn once.
    /// What the machine last said, all its messages together.
    @ObservationIgnored private(set) var reading: MachineReading?
    /// This workout's own count. Nil until START.
    @ObservationIgnored private(set) var odometer: MachineOdometer?
    /// Metres that were on it before START, for the question on the page.
    private(set) var offer: MachineFigures?
    /// The player says that those are theirs. Never taken for granted.
    private(set) var isOurs = false
    /// The row that was picked, for its name on the page.
    private(set) var picked: NearbyMachines.Row?
    /// What the player is about to do, or is doing.
    private(set) var wanted = MachineKind.rowing

    /// Whether a heart can be heard here, which moves the player where no machine does (`HeartRace`).
    @ObservationIgnored var movesByHeart: () -> Bool = { false }
    @ObservationIgnored private let link: any MachineLink
    @ObservationIgnored private let known: KnownMachines
    @ObservationIgnored private let log: MachineRawLogFile?
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var nearby = NearbyMachines()
    @ObservationIgnored private var merger = MachineMerger()
    @ObservationIgnored private var readingAt: Date?
    // Each comes in a message of its own on some machines, and a machine has no time of its own.
    @ObservationIgnored private var beatsNow: HeartRateReading?
    @ObservationIgnored private var cadenceNow: (perMinute: Double, at: Date)?
    @ObservationIgnored private var isListOpen = false
    /// The page before START is in sight, and looks without being asked.
    @ObservationIgnored private var isPageOpen = false
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var voice: AsyncStream<DistanceReading>.Continuation?
    /// Who is told of the watts and the turns.
    @ObservationIgnored private var effort: ((MachineReading, Date) -> Void)?
    @ObservationIgnored private var said: DistanceReading?
    @ObservationIgnored private var round: Task<Void, Never>?
    /// False in a test, which moves the time on itself (`tick`).
    @ObservationIgnored private let followsTime: Bool

    private static let sayEvery = 0.45
    /// A page left open does not look for ever.
    private static let pagePatience = 120.0

    init(link: any MachineLink, known: KnownMachines, log: MachineRawLogFile? = nil, followsTime: Bool = true, now: @escaping () -> Date = Date.init) {
        self.link = link
        self.known = known
        self.log = log
        self.followsTime = followsTime
        clock = now
        link.onInput = { [weak self] in self?.send($0) }
        link.onHeard = { [weak self] in self?.hear($0) }
        link.onPacket = { [weak self] in self?.take($0) }
    }

    /// One is joined, or on its way back, or about to be.
    var isHeld: Bool { machine != nil }
    /// The same, and it is for this.
    func isHeld(for kind: MachineKind?) -> Bool { isHeld && kind == wanted }

    /// Its figures can come.
    var isJoined: Bool { if case .joined = state { true } else { false } }
    /// It is joined, and it is the sort of machine that was asked for.
    private(set) var isRight = false

    var blockedBy: MachineBlock? { if case .blocked(let block) = state { block } else { nil } }

    /// Those that could be the player's. The list has the others too.
    var offered: [NearbyMachines.Row] { rows.filter { $0.doubt == nil } }

    /// One is near and none is joined, so START asks first (`MachineStartQuestion`).
    var isOneNear: Bool { if case .looking = state { !offered.isEmpty } else { false } }

    func isPicking(_ id: UUID) -> Bool { machine == id }

    var noteWords: String? { note.map { MachineCopy.words($0, byHeart: movesByHeart()) } }
    /// It has looked and found none to offer, and what moves the player then.
    var nothingYet: String { MachineCopy.nothingYet(wanted, byHeart: movesByHeart()) }

    private var machine: UUID? {
        switch state {
        case .joining(let id, _), .joined(let id), .reconnecting(let id, _): id
        case .idle, .looking, .blocked: nil
        }
    }

    // MARK: - The list

    /// The page of something done on a machine has come into sight. It looks by itself (Ollie, 29 December 2026), and joins nothing.
    func look(for kind: MachineKind) {
        guard startedAt == nil else { return }
        isPageOpen = true
        if !isHeld { begin(kind) }
    }

    /// The page is out of sight.
    func stopLooking() {
        isPageOpen = false
        guard startedAt == nil, !isListOpen else { return }
        send(.close)
    }

    /// Opens the list. One that is joined already is let go of first, because it
    /// answers nobody while it is.
    func open(for kind: MachineKind) {
        guard startedAt == nil else { return }
        if isHeld { release() }
        (isListOpen, note) = (true, nil)
        begin(kind)
    }

    /// What the page has found already is in the list from the first.
    private func begin(_ kind: MachineKind) {
        if case .looking = state, wanted == kind { return }
        (wanted, link.kind) = (kind, kind)
        (note, hasFoundNothing, rows, nearby) = (nil, false, [], NearbyMachines())
        send(.open)
    }

    /// One that is being joined goes on being joined, and the page says so.
    func close() {
        isListOpen = false
        guard startedAt == nil, !isPageOpen else { return }
        send(.close)
    }

    /// What the page says of those nearby, while it looks.
    var nearWords: String? {
        switch state {
        case .looking: return foundWords ?? (hasFoundNothing ? nil : MachineCopy.lookingNear)
        case .blocked(.bluetoothOff): return MachineCopy.words(.bluetoothOff)
        case .blocked, .idle, .joining, .joined, .reconnecting: return nil
        }
    }

    /// Of those that could be the player's. Nil with none.
    var foundWords: String? {
        let offered = self.offered
        guard let first = offered.first else { return nil }
        let name = [first.title, first.digits].compactMap { $0 }.joined(separator: " ")
        return first.isKnown ? MachineCopy.nearAgain(name) : offered.count == 1 ? MachineCopy.near(name) : MachineCopy.near(offered.count)
    }

    func pick(_ id: UUID) {
        guard case .looking = state else { return }
        (note, isOurs, offer) = (nil, false, nil)
        picked = rows.first { $0.id == id }
        send(.picked(id))
    }

    func say(isOurs: Bool) { self.isOurs = isOurs && offer != nil }

    /// The player goes on without one. A workout that has begun keeps its machine
    /// until it is saved or discarded (`stop`).
    func letGo() {
        guard startedAt == nil else { return }
        (isListOpen, isPageOpen, note) = (false, false, nil)
        release()
    }

    private func release() {
        send(.letGo)
        forget()
    }

    /// The app was opened again part way through a workout on this machine.
    func resume(_ saved: SavedMachine, for kind: MachineKind) {
        guard !isHeld else { return }
        (wanted, link.kind) = (kind, kind)
        odometer = saved.odometer
        picked = nil
        send(.resume(saved.id))
    }

    /// Where to write down what the machine sends.
    func record(besideRoute file: URL) { log?.begin(besideRoute: file) }

    /// To send for a fault.
    var records: [URL] { log?.files ?? [] }

    private func forget() {
        (reading, odometer, offer, isOurs, picked, readingAt, isRight) = (nil, nil, nil, false, nil, nil, false)
        (beatsNow, cadenceNow) = (nil, nil)
        merger = MachineMerger()
    }

    // MARK: - The link

    private func send(_ input: MachineLinkInput) {
        let was = state, (next, commands) = MachineLinkRules.step(state, input, now: clock())
        state = next
        var why = MachineMiss.noAnswer
        if case .failed(_, let miss) = input { why = miss }
        let hasFailed = next != was && changed(from: was, why)
        for command in commands { link.perform(command) }
        // After the commands, or it would be told to look for one that nobody wants.
        if hasFailed { giveUp() }
        follow()
    }

    /// True when the machine that was picked will not be joined.
    private func changed(from was: MachineLinkState, _ why: MachineMiss) -> Bool {
        switch (was, state) {
        case (_, .joined):
            merger = MachineMerger()
            note = nil
        case (.joining, .looking):
            note = why == .noAnswer && picked?.doubt == .isFar ? .noAnswerFromAfar : why
            return true
        case (.joining, .blocked): return true
        case (.joined, .reconnecting): sayLost()
        case (.blocked, .looking): (hasFoundNothing, note) = (false, nil)
        default: break
        }
        return false
    }

    /// It will not be joined. A workout that has begun goes on without it, and
    /// the player says how far at the end.
    private func giveUp() {
        if startedAt != nil {
            tell(DistanceReading(metres: 0, at: clock(), signal: .notShared))
            release()
        } else {
            forget()
            if !isListOpen, !isPageOpen { send(.close) }
        }
    }

    private func hear(_ machine: HeardMachine) {
        // Concept2 makes no treadmill.
        if wanted == .running, machine.isConcept2 || machine.name?.hasPrefix("PM5") == true { return }
        // A Concept2 is asked what it is once it is joined.
        let isOther = machine.isConcept2 ? nil : machine.kinds.map { !$0.contains(wanted) }
        nearby.heard(id: machine.id, name: machine.name, isConcept2: machine.isConcept2, signal: machine.signal, isOtherSort: isOther, at: clock())
        if rows.isEmpty { list() }
    }

    private func list() {
        let near = nearby.rows(known: known.ids(for: wanted), now: clock())
        if near != rows { rows = near }
        if !offered.isEmpty { hasFoundNothing = false }
    }

    /// Once a second while there is anything to follow.
    private func follow() {
        guard followsTime else { return }
        guard state != .idle else {
            round?.cancel()
            round = nil
            return
        }
        guard round == nil else { return }
        round = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }
    }

    func tick() {
        let now = clock()
        send(.tick)
        if case .looking(let since) = state {
            list()
            let waited = abs(now.timeIntervalSince(since))
            hasFoundNothing = offered.isEmpty && waited >= MachineLinkRules.patienceSeconds
            if waited >= Self.pagePatience { stopLooking() }
        }
        guard startedAt != nil, let odometer else { return }
        if odometer.sharesNoDistance(at: now) { goWithoutDistance() } else if odometer.isStale(at: now) { sayLost() }
    }

    /// A bike is kept for its watts, which are what a ride indoors is paid by. Any other is let go of.
    private func goWithoutDistance() {
        guard wanted == .cycling else { return giveUp() }
        if said?.signal != .notShared { tell(DistanceReading(metres: 0, at: clock(), signal: .notShared)) }
    }

    // MARK: - What it says

    private func take(_ packet: MachinePacket) {
        guard isJoined, let part = try? PM5Parser.read(packet) else { return }
        let now = clock()
        if let startedAt { log?.add(packet, at: now.timeIntervalSince(startedAt)) }
        guard part.kind == nil || part.kind == wanted else { return refuse() }
        // An old monitor does not say what it is, and a new one can be of a sort not known here. Then the player's word stands.
        if part.kind != nil || packet.from == .pm5Status1, !isRight {
            isRight = true
            if let machine { known.joined(machine, as: wanted) }
        }
        if let beats = part.beatsPerMinute { beatsNow = HeartRateReading(beats: Double(beats), at: now) }
        if let cadence = part.cadence { cadenceNow = (cadence, now) }
        let whole = merger.take(part, at: now)
        if let whole { (reading, readingAt) = (whole, now) }
        guard let startedAt else { return ask(now) }
        if odometer == nil { odometer = MachineOdometer(kind: wanted, secondsAlready: now.timeIntervalSince(startedAt)) }
        odometer?.take(whole ?? part, at: now)
        // With no total there is nothing to wait for.
        if let all = whole ?? (odometer?.figure == nil ? part : nil) { effort?(all, now) }
        // A Concept2 sends its strokes and then its metres at one moment. The first must not
        // take the turn of the second, or the workout is a message behind all the way. And once
        // the player has been told that it shares no distance, none is begun part way.
        guard part.metres != nil, let metres = odometer?.metres, odometer?.figure != nil, said?.signal != .notShared else { return }
        let isDue = said.map { $0.signal != .good || now.timeIntervalSince($0.at) >= Self.sayEvery } ?? true
        if isDue { tell(DistanceReading(metres: metres, at: now, signal: .good)) }
    }

    /// Before START: whether what stands on it could be the player's.
    private func ask(_ now: Date) {
        guard let reading, let machine else { return }
        let found = MachineOdometer.underWay(reading, kind: wanted, now: now, counted: known.counted(on: machine, at: now))
        if found != offer { offer = found }
        // A new piece was begun on it, so there is nothing of the old to count.
        if found == nil, isOurs { isOurs = false }
    }

    /// A bike or a ski machine answers in the same words.
    private func refuse() {
        if startedAt == nil { release() } else { giveUp() }
        note = .otherKind
        if isListOpen || isPageOpen { send(.open) }
    }

    private func sayLost() {
        guard startedAt != nil, let odometer, said?.signal != .lost, said?.signal != .notShared else { return }
        // The last of them can have come too soon after the one before to be told.
        if let said, said.metres < odometer.metres { tell(DistanceReading(metres: odometer.metres, at: odometer.heardAt ?? clock(), signal: .good)) }
        tell(DistanceReading(metres: odometer.metres, at: odometer.heardAt ?? clock(), signal: .lost))
    }

    private func tell(_ reading: DistanceReading) {
        said = reading
        voice?.yield(reading)
    }
}

extension MachineSession: RaceDistanceSource {
    var kind: ActivityDistanceSource { .machine }

    func onEffort(_ hear: @escaping (MachineReading, Date) -> Void) { effort = hear }

    func readings() -> AsyncStream<DistanceReading> {
        voice?.finish()
        let (stream, voice) = AsyncStream.makeStream(of: DistanceReading.self)
        self.voice = voice
        return stream
    }

    /// Counting begins with what the machine said last, or with what it says first
    /// from now on.
    func start(from metres: Double, at: Date) async {
        (startedAt, isListOpen, isPageOpen) = (at, false, false)
        // Taken up again, it is not joined yet.
        if odometer?.hasNoTotal == true { goWithoutDistance() } else if odometer != nil { sayLost() }
        if odometer == nil, let reading, let readingAt, isOurs || abs(at.timeIntervalSince(readingAt)) < 3 {
            odometer = MachineOdometer(kind: wanted, isOurs: isOurs)
            odometer?.take(reading, at: readingAt)
            if let odometer { tell(DistanceReading(metres: odometer.metres, at: at, signal: .good)) }
        }
        // It could not be joined between the press and now.
        if !isHeld { giveUp() }
    }

    /// The player steps off a belt that runs on. A rower or a bike stands still by itself, and
    /// LiveRun says what of its metres is paused.
    func pause(at: Date) { if wanted == .running { odometer?.setAside(true) } }
    func resume(at: Date) { odometer?.setAside(false) }

    func pressed(at now: Date) { odometer?.press(at: now) }
    var isInDoubt: Bool { odometer?.isInDoubt == true }
    var unclaimed: Double? { odometer.flatMap { $0.isInDoubt || $0.held > 0 ? $0.held : nil } }
    func settle(isOurs: Bool, at now: Date) { odometer?.settle(isOurs: isOurs, at: now) }

    /// Save, or Discard: the next person can join it.
    func stop() {
        keepCount()
        startedAt = nil
        said = nil
        voice?.finish()
        (voice, effort) = (nil, nil)
        log?.end()
        release()
    }

    var beforeStart: MachineFigures? {
        guard isOurs, let offer, let readingAt else { return nil }
        return MachineFigures(metres: offer.metres, seconds: offer.seconds + max(0, clock().timeIntervalSince(readingAt)))
    }

    func keep() -> SavedMachine? {
        guard let machine, let odometer else { return nil }
        keepCount()
        return SavedMachine(id: machine, odometer: odometer)
    }

    private func keepCount() {
        if let machine, let figures = odometer?.figures { known.count(figures, on: machine, at: clock()) }
    }

    var newest: DistanceReading? {
        guard let odometer, odometer.figure != nil, let readingAt, !odometer.isStale(at: clock()) else { return nil }
        return DistanceReading(metres: odometer.metres, at: readingAt, signal: .good)
    }

    var beats: HeartRateReading? { beatsNow }

    var cadence: Double? {
        guard let cadenceNow, abs(clock().timeIntervalSince(cadenceNow.at)) < 3 else { return nil }
        return cadenceNow.perMinute
    }
}
