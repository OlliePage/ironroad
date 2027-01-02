import Foundation

public enum LiveWorkoutError: Error, Equatable {
    /// Every set is logged, or there is none.
    case nothingLeftToLog
    /// A count, a time or a distance the server would refuse.
    case outOfRange
    /// It has as many exercises as the server takes.
    case noRoom
    /// It has logged sets, or is not there to change.
    case cannotChange
}

/// A lifting workout while it is being done: what was planned, what has been
/// logged, and what is running. It is a value with no clock and no screen, so
/// the phone's page, its bar, the Lock Screen and the Watch all change it the
/// same way. Times are handed in; nothing here reads the date.
public struct LiveWorkout: Codable, Sendable, Equatable {
    /// How long a rest is when the routine does not say.
    public static let usualRest = 120
    /// A workout nobody finished is taken to have ended this long after its last set.
    public static let longestTail: TimeInterval = 1_800

    public struct RowReference: Codable, Sendable, Hashable {
        public let block: UUID
        public let row: UUID

        public init(block: UUID, row: UUID) {
            self.block = block
            self.row = row
        }
    }

    public struct SetRow: Codable, Sendable, Equatable, Identifiable {
        public let id: UUID
        /// What the routine planned, or nil for a set added on the day.
        public let target: LoggedSet?
        public var set: LoggedSet
        public var loggedAt: Date?

        public init(id: UUID, target: LoggedSet?, set: LoggedSet, loggedAt: Date? = nil) {
            self.id = id
            self.target = target
            self.set = set
            self.loggedAt = loggedAt
        }
    }

    /// One exercise in its place in the workout. The same exercise may be there
    /// twice, so its template ID never stands for the block.
    public struct Block: Codable, Sendable, Equatable, Identifiable {
        public let id: UUID
        public let templateID: String
        public let title: String
        public let notes: String?
        public let supersetID: Int?
        public let restSeconds: Int
        public var rows: [SetRow]
        /// Sets done in this place before it took over from another exercise,
        /// so that a superset's turns go on. Optional, as older drafts have none.
        var doneBefore: Int?
        /// It joined with no figures, so its rest may still come with them.
        var awaitsRest: Bool?
        /// The working sets this place had at START. Another exercise done in it takes them over, and taking a set out
        /// does not lower them. Nil for one added on the day, and in an older draft.
        var planned: Int?

        public init(id: UUID, templateID: String, title: String, notes: String?, supersetID: Int?, restSeconds: Int,
                    rows: [SetRow]) {
            self.id = id
            self.templateID = templateID
            self.title = title
            self.notes = notes
            self.supersetID = supersetID
            self.restSeconds = restSeconds
            self.rows = rows
        }

        public var loggedCount: Int { rows.count { $0.loggedAt != nil } }
        /// How far it is in its superset.
        var round: Int { loggedCount + (doneBefore ?? 0) }
        var firstLeft: SetRow? { rows.first { $0.loggedAt == nil } }
        var workingSets: Int { rows.count { !$0.set.isWarmUp } }
        var workingSetsDone: Int { rows.count { $0.loggedAt != nil && !$0.set.isWarmUp } }
        /// Nothing in it is left to do, and something was done. One with no
        /// sets at all is not finished.
        public var isFinished: Bool { firstLeft == nil && loggedCount > 0 }
    }

    /// A finished exercise on the page again, and the set of it being put right.
    public struct Reopened: Codable, Sendable, Equatable {
        public let block: UUID
        public internal(set) var row: UUID?
    }

    /// A logged set that was taken out, as it was, and where it stood.
    public struct RemovedSet: Sendable, Equatable {
        public let block: UUID
        public let set: SetRow
        /// The sets that stood before it, by which its place is found again.
        let before: Set<UUID>

        public var reference: RowReference { RowReference(block: block, row: set.id) }
    }

    public struct Rest: Codable, Sendable, Equatable {
        /// The set it follows, so undoing that set ends it.
        public let after: RowReference
        public let startedAt: Date
        public var endsAt: Date

        public init(after: RowReference, startedAt: Date, endsAt: Date) {
            self.after = after
            self.startedAt = startedAt
            self.endsAt = endsAt
        }
    }

    /// START NOW was pressed on this row. A stored start, never a counter, so
    /// it is right after the app has been closed.
    public struct DistanceClock: Codable, Sendable, Equatable {
        public let row: RowReference
        public let startedAt: Date

        public init(row: RowReference, startedAt: Date) {
            self.row = row
            self.startedAt = startedAt
        }
    }

    public enum Entry: Codable, Sendable, Equatable {
        case repetitions(Int)
        case hold(seconds: Double)
        case distance(metres: Double?, seconds: Double)
    }

    public private(set) var id: UUID
    public let routineID: String?
    /// The plan it was started from. Optional, as older drafts have none.
    public let planID: String?
    public let rivalLiftPlan: RivalLiftPlan?
    public let title: String
    public let startedAt: Date
    /// What this routine paid last time.
    public let lastXP: Double?
    public internal(set) var blocks: [Block]
    public private(set) var rest: Rest?
    /// The exercise the player is on. The next set comes from it, or from its
    /// superset, until that is done.
    public internal(set) var front: UUID?
    /// The exercise the player opened by hand, or took a set back in. Until a
    /// set is logged it goes before its superset's turn, or a mistake in the
    /// partner's last set could not be reached. Optional, as a draft of an
    /// earlier version has none.
    public internal(set) var opened: UUID?
    /// A finished exercise the player has opened again. It stands beside `front`
    /// and `opened` and changes neither, nor the rest, so the workout goes on
    /// from where it was. Optional, as a draft of an earlier version has none.
    public internal(set) var reopened: Reopened?
    public internal(set) var distanceClock: DistanceClock?
    /// A hold that is running. Anything else done to the workout ends it, and
    /// logs nothing. Optional, as a draft of an earlier version has none.
    public internal(set) var hold: HoldClock?
    /// Optional, all three, or a draft from before the rest road would not be
    /// read. No face means the road.
    public var restFace: RestFace?
    /// The line for the rest that is running (`chooseRestLine`).
    public internal(set) var restLine: RestLine?
    public internal(set) var rivalMatch: RivalMatch?
    /// The rival who joined this draft, even if the stake later replaces his turns.
    public internal(set) var rivalBody: OwnBody?
    /// A late reply to a request for a meeting must not undo a choice to train alone.
    var declinedRook: Bool?
    var rookLifts: [String: RookLift]?
    /// Nil in older drafts, including those with comparison-only visits.
    var rookMatch: RookMatch?
    /// Keep an explicit acceptance request across a lost response or app restart.
    public var pendingRookDecision: String?
    /// Retain the agreed schedule and payout across an ambiguous decision.
    public var rookAgreement: RookWager?
    /// Reuse the exact pieces and workout ID on retry, including after relaunch.
    public var pendingGearDecision: RivalWagerRequest?
    /// Every line this workout has shown, by its ID, so that none comes twice.
    /// One of the player's past is here by its words too.
    public internal(set) var linesShown: [String]?
    /// The records already said, by set and kind, with their figures. Optional,
    /// as a draft of an earlier version has none.
    var announced: [String: Double]?
    public var figures: TrainFiguresPayload
    /// The XP figure on screen. It falls when what the workout pays falls. Only the sum of a lift never done before,
    /// opened again, is not lost but waited for (`LiveWorkoutStore.change`).
    public var shownXP: Double
    /// The exercises that joined on the day and whose figures have not come from
    /// the server. Optional, as older drafts have none.
    public internal(set) var unpriced: Set<String>?
    /// The exercises planned at START and since taken out, which are left out all the same. Optional, as older drafts have none.
    var takenOut: [LeftOutLift]?
    public var finishedAt: Date? { didSet { if finishedAt != nil { (hold, reopened) = (nil, nil) } } }

    public init(_ start: TrainStartPayload, id: UUID, at: Date, makeID: () -> UUID = UUID.init) {
        self.id = id
        routineID = start.routineID.isEmpty ? nil : start.routineID
        planID = start.planID
        rivalLiftPlan = start.rivalLiftPlan.flatMap { $0.matches(start) ? $0 : nil }
        title = start.title
        startedAt = at
        lastXP = start.lastXP
        figures = start.figures
        shownXP = 0
        blocks = start.exercises.map { exercise in
            let known = start.figures.exercises.first { $0.templateID == exercise.templateID }
            let isDistance = known?.entryKind == .distance
            var block = Block(
                id: makeID(), templateID: exercise.templateID, title: exercise.title, notes: exercise.notes,
                supersetID: exercise.supersetID, restSeconds: exercise.restSeconds ?? Self.usualRest,
                rows: exercise.targets.enumerated().map { index, planned in
                    let target = planned.possible
                    guard isDistance else { return SetRow(id: makeID(), target: target, set: target) }
                    // The routine's distance, else last time's. Its planned time is
                    // not carried over: a time here means the player typed one.
                    let last = known?.lastSets ?? []
                    let metres = target.distanceMetres
                        ?? LastTime.set(index, of: exercise.targets, in: last)?.distanceMetres
                        ?? last.last?.distanceMetres
                    return SetRow(id: makeID(), target: target,
                                  set: target.with { $0.distanceMetres = metres; $0.durationSeconds = nil }.possible)
                })
            block.planned = block.workingSets
            return block
        }
        front = blocks.first?.id
    }

    // MARK: - Where the workout is

    /// The next set to log, or nil once every one is. A finished exercise that
    /// is opened again has one only when a set was added to it.
    public var current: RowReference? {
        if let block = (reopened?.block).flatMap(block), let row = block.firstLeft { return RowReference(block: block.id, row: row.id) }
        if let block = opened.flatMap(block), let row = block.firstLeft { return RowReference(block: block.id, row: row.id) }
        let group = superset(of: front)
        // Within a superset the partner with the fewest sets done is next, so
        // two exercises go A1, B1, A2, B2. The first in the routine breaks a tie.
        let next = group.filter { $0.firstLeft != nil }.min { $0.round < $1.round }
            ?? blocks.first { $0.firstLeft != nil }
        // Moving on into another superset starts it in the same order.
        return next.flatMap { block in block.firstLeft.map { RowReference(block: block.id, row: $0.id) } }
    }

    /// The exercise on the page: the one the next set comes from, or one just
    /// finished, which stays until the player goes on.
    public var inHand: UUID? {
        if let reopened { return reopened.block }
        if let opened { return opened }
        guard let current, superset(of: front).contains(where: { $0.id == current.block }) else { return front }
        return current.block
    }

    /// The exercise to go on to, when the one in hand has nothing left to do.
    public var next: UUID? { correcting == nil ? (current?.block).flatMap { $0 == inHand ? nil : $0 } : nil }

    /// The logged set being put right. It stays logged all the while.
    public var correcting: RowReference? { reopened.flatMap { open in open.row.map { RowReference(block: open.block, row: $0) } } }

    /// A missing response is never a cancellation. Only the new workout can
    /// continue solo. Any existing reservation belongs to the original ID.
    public func soloAfterLostDecision() -> Self? {
        guard pendingRookDecision != nil || pendingGearDecision != nil,
              rookWagerID == nil, !rookGearLocked, finishedAt == nil else { return nil }
        var copy = self
        copy.id = UUID()
        copy.pendingRookDecision = nil
        copy.rookAgreement = nil
        copy.pendingGearDecision = nil
        copy.trainSolo()
        return copy
    }

    public func block(_ id: UUID) -> Block? { blocks.first { $0.id == id } }

    public func row(_ reference: RowReference) -> SetRow? {
        block(reference.block)?.rows.first { $0.id == reference.row }
    }

    public var hasLoggedSets: Bool { blocks.contains { $0.loggedCount > 0 } }

    /// The sets done, as the exercises' own lines count them: warm-ups only
    /// where there is nothing else.
    public var setsDone: Int { Self.countedSets(blocks.flatMap(\.rows).filter { $0.loggedAt != nil }.map(\.set)) }

    static func countedSets(_ done: [LoggedSet]) -> Int {
        let working = done.count { !$0.isWarmUp }
        return working == 0 ? done.count : working
    }

    /// Those and the ones left out.
    public var setsPlanned: Int { setsDone + leftOut.reduce(0) { $0 + $1.sets } }

    /// What was planned at START, or put on the page since, and is not done, by exercise. An exercise or a set the player
    /// took out was planned as much as one they never came to.
    public var leftOut: [LeftOutLift] {
        var order: [String] = [], found: [String: (title: String, done: Int, onPage: Int, planned: Int)] = [:]
        func add(_ id: String, _ title: String, done: Int, onPage: Int, planned: Int) {
            guard let known = found[id] else {
                order.append(id)
                found[id] = (title, done, onPage, planned)
                return
            }
            found[id] = (known.title, known.done + done, known.onPage + onPage, known.planned + planned)
        }
        for block in blocks {
            add(block.templateID, block.title, done: block.workingSetsDone, onPage: block.workingSets, planned: block.planned ?? 0)
        }
        for lift in takenOut ?? [] { add(lift.templateID, lift.title, done: 0, onPage: 0, planned: lift.planned) }
        return order.compactMap { id in
            guard let lift = found[id] else { return nil }
            let left = LeftOutLift(templateID: id, title: lift.title, done: lift.done, planned: max(lift.onPage, lift.planned))
            return left.sets > 0 ? left : nil
        }
    }

    var lastLoggedAt: Date? { blocks.flatMap(\.rows).compactMap(\.loggedAt).max() }

    /// The set logged last of all, whichever exercise it is in.
    public var newestLogged: RowReference? {
        var newest: (row: RowReference, at: Date)?
        for block in blocks {
            for row in block.rows {
                guard let at = row.loggedAt else { continue }
                if let newest, newest.at > at { continue }
                newest = (RowReference(block: block.id, row: row.id), at)
            }
        }
        return newest?.row
    }

    /// The neighbouring exercises that share this one's superset number, itself
    /// included. Hevy may use a number again further down, which is another one.
    public func superset(of id: UUID?) -> [Block] {
        guard let index = blocks.firstIndex(where: { $0.id == id }) else { return [] }
        guard let number = blocks[index].supersetID else { return [blocks[index]] }
        var first = index, last = index
        while first > 0, blocks[first - 1].supersetID == number { first -= 1 }
        while last + 1 < blocks.count, blocks[last + 1].supersetID == number { last += 1 }
        return Array(blocks[first...last])
    }

    private func isDistance(_ block: Block) -> Bool {
        figures.exercises.first { $0.templateID == block.templateID }?.entryKind == .distance
    }

    private mutating func change(_ reference: RowReference, _ body: (inout SetRow) -> Void) {
        guard let block = blocks.firstIndex(where: { $0.id == reference.block }),
              let row = blocks[block].rows.firstIndex(where: { $0.id == reference.row }) else { return }
        body(&blocks[block].rows[row])
    }

    // MARK: - Logging

    /// Logs the current set and starts its rest.
    public mutating func log(_ entry: Entry, at instant: Date) throws {
        guard let current else { throw LiveWorkoutError.nothingLeftToLog }
        try log(entry, in: current, at: instant)
    }

    /// Logs one set of the player's own choosing, whatever comes next in the workout.
    public mutating func log(_ entry: Entry, in reference: RowReference, at instant: Date) throws {
        try fill(reference, with: entry)
        if rookMatch?.accepted == false, rookLifts?[reference.row.uuidString] != nil,
           row(reference)?.set.kind == "normal" { trainSolo() }
        change(reference) { $0.loggedAt = instant }
        if distanceClock?.row == reference { distanceClock = nil }
        hold = nil
        if reopened?.block == reference.block {
            // A set added to a finished exercise. The workout goes on from where it was.
            reopened?.row = nil
        } else {
            // The next set is looked for from here.
            front = reference.block
            opened = nil
            reopened = nil
        }
        startRest(after: reference, at: instant)
    }

    /// What was done, if the server would take it.
    private mutating func fill(_ reference: RowReference, with entry: Entry) throws {
        func holds(_ seconds: Double) -> Bool { seconds >= LoggedWorkoutLimits.shortest && seconds <= LoggedWorkoutLimits.length }
        switch entry {
        case .repetitions(let count):
            guard (1...LoggedWorkoutLimits.repetitions).contains(count) else { throw LiveWorkoutError.outOfRange }
            change(reference) { $0.set = $0.set.with { $0.repetitions = count } }
        case .hold(let seconds):
            guard holds(seconds) else { throw LiveWorkoutError.outOfRange }
            change(reference) { $0.set = $0.set.with { $0.durationSeconds = seconds } }
        case .distance(let metres, let seconds):
            guard holds(seconds), metres.map({ $0 > 0 && $0 <= LoggedWorkoutLimits.metres }) ?? true else { throw LiveWorkoutError.outOfRange }
            change(reference) { $0.set = $0.set.with { $0.distanceMetres = metres; $0.durationSeconds = seconds } }
        }
    }

    /// Rest follows a set, but not one whose superset partner has still to do
    /// its set of the same round, and not the workout's last.
    private mutating func startRest(after reference: RowReference, at instant: Date) {
        rest = nil
        guard current != nil, let done = block(reference.block) else { return }
        let roundGoesOn = superset(of: done.id).contains {
            $0.id != done.id && $0.firstLeft != nil && $0.round < done.round
        }
        guard !roundGoesOn, done.restSeconds > 0 else { return }
        rest = Rest(after: reference, startedAt: instant,
                    endsAt: instant.addingTimeInterval(TimeInterval(done.restSeconds)))
    }

    /// START NOW on the current row, when that is a distance.
    public mutating func startClock(at instant: Date) {
        guard let current, let block = block(current.block), isDistance(block), distanceClock?.row != current else { return }
        // A second press of DONE lands here once the row has moved on, and must
        // not start the next one.
        if let lastLoggedAt, instant.timeIntervalSince(lastLoggedAt) < 1 { return }
        rest = nil
        hold = nil
        // Started from the rest road, it may be the exercise after the one in hand.
        if let next { bringForward(next) }
        distanceClock = DistanceClock(row: current, startedAt: instant)
    }

    /// DONE: the time the player typed, else the clock's whole seconds.
    public mutating func logDistance(_ reference: RowReference, at instant: Date) throws {
        guard let row = row(reference), row.loggedAt == nil else { return }
        let clocked = distanceClock.flatMap {
            $0.row == reference ? instant.timeIntervalSince($0.startedAt).rounded(.down) : nil
        }
        guard let seconds = row.set.durationSeconds ?? clocked, seconds >= 1 else { return }
        try log(.distance(metres: row.set.distanceMetres, seconds: seconds), in: reference, at: instant)
    }

    // MARK: - Changing what is there

    /// The count a set still to do will be logged with, unless it is changed
    /// again. A logged one is changed by taking it back.
    public mutating func setRepetitions(_ count: Int, _ reference: RowReference) {
        guard row(reference)?.loggedAt == nil else { return }
        change(reference) { $0.set = $0.set.with { $0.repetitions = count } }
    }

    public mutating func setDistance(_ metres: Double?, _ reference: RowReference) {
        change(reference) { $0.set = $0.set.with { $0.distanceMetres = metres } }
    }

    /// A typed time ends the clock and stands.
    public mutating func setTime(_ seconds: Double?, _ reference: RowReference) {
        change(reference) { $0.set = $0.set.with { $0.durationSeconds = seconds } }
        if seconds != nil, distanceClock?.row == reference { distanceClock = nil }
    }

    public mutating func setKind(_ kind: String, _ reference: RowReference) {
        if hold?.row == reference { hold = nil }
        change(reference) { $0.set = $0.set.with { $0.kind = kind } }
    }

    /// The sets after this one, still to do, that hold its weight.
    public func following(_ reference: RowReference) -> Set<UUID> {
        guard let rows = block(reference.block)?.rows, let index = rows.firstIndex(where: { $0.id == reference.row }) else { return [] }
        return Set(rows[(index + 1)...].filter { $0.loggedAt == nil && $0.set.weightKilograms == rows[index].set.weightKilograms }.map(\.id))
    }

    /// The sets still to come that held the same weight follow it. A weight
    /// typed or stepped changes many times on its way: hand in those that held
    /// it at the start, or it would pick up another set's weight as it passes it.
    public mutating func setWeight(_ kilograms: Double?, _ reference: RowReference, following: Set<UUID>? = nil) {
        for row in (following ?? self.following(reference)).union([reference.row]) {
            change(RowReference(block: reference.block, row: row)) { $0.set = $0.set.with { $0.weightKilograms = kilograms } }
        }
    }

    /// Takes back that exercise's last logged set.
    public mutating func undoLast(in id: UUID) {
        guard let row = block(id)?.rows.last(where: { $0.loggedAt != nil }) else { return }
        undo(RowReference(block: id, row: row.id))
    }

    /// Takes back a logged set, and the rest it began, and the workout goes on
    /// from it. The set keeps its figures, ready to be logged again.
    public mutating func undo(_ reference: RowReference) {
        guard row(reference)?.loggedAt != nil else { return }
        let id = reference.block, wasDistance = block(id).map(isDistance) ?? false
        change(reference) {
            $0.loggedAt = nil
            // A time on a distance still to do means a typed one.
            if wasDistance { $0.set = $0.set.with { $0.durationSeconds = nil } }
        }
        if rest?.after == reference { rest = nil }
        hold = nil
        front = id
        opened = id
        reopened = nil
    }

    public mutating func addSet(to id: UUID, id rowID: UUID) {
        guard let block = blocks.firstIndex(where: { $0.id == id }),
              blocks[block].rows.count < LoggedWorkoutLimits.setsPerExercise else { return }
        let wasDistance = isDistance(blocks[block])
        let copy = (blocks[block].rows.last?.set ?? LoggedSet(kind: "normal")).with {
            if wasDistance { $0.durationSeconds = nil }
        }
        blocks[block].rows.append(SetRow(id: rowID, target: nil, set: copy))
        if reopened?.block == id { reopened?.row = nil }
    }

    /// Takes a set out. Of a logged one it gives what `putBack` needs.
    @discardableResult
    public mutating func removeSet(_ reference: RowReference) -> RemovedSet? {
        guard let block = blocks.firstIndex(where: { $0.id == reference.block }),
              let place = blocks[block].rows.firstIndex(where: { $0.id == reference.row }) else { return nil }
        let set = blocks[block].rows.remove(at: place)
        // Nothing is left to rest for once every set is done.
        if rest?.after == reference || current == nil { rest = nil }
        if distanceClock?.row == reference { distanceClock = nil }
        if hold?.row == reference { hold = nil }
        if correcting == reference { reopened?.row = nil }
        guard set.loggedAt != nil else { return nil }
        return RemovedSet(block: reference.block, set: set, before: Set(blocks[block].rows[..<place].map(\.id)))
    }

    /// The same set in its place again, with its figures and its time. It was
    /// done when it was done: no rest follows it, and nothing else moves.
    public mutating func putBack(_ removed: RemovedSet) {
        guard let block = blocks.firstIndex(where: { $0.id == removed.block }), row(removed.reference) == nil,
              blocks[block].rows.count < LoggedWorkoutLimits.setsPerExercise else { return }
        let place = blocks[block].rows.lastIndex { removed.before.contains($0.id) }.map { $0 + 1 } ?? 0
        blocks[block].rows.insert(removed.set, at: place)
    }

    /// The player goes to an exercise. The workout goes on from there, unless it
    /// is finished: then it is only opened again, and a run's clock goes on too.
    public mutating func bringForward(_ id: UUID) {
        guard let block = block(id) else { return }
        if hold?.row.block != id { hold = nil }
        guard !block.isFinished else {
            reopened = Reopened(block: id)
            return
        }
        front = id
        opened = id
        reopened = nil
        if distanceClock?.row.block != id { distanceClock = nil }
    }

    // MARK: - A finished exercise opened again

    /// Opens a logged set of it, to be put right. Its weight and its kind change
    /// where it stands, as those of a set still to do.
    public mutating func correct(_ reference: RowReference) {
        guard reopened?.block == reference.block, row(reference)?.loggedAt != nil else { return }
        reopened?.row = reference.row
    }

    /// What the set should have said, or nil when its weight, distance or time
    /// has been changed already. It was logged when it was logged: it is not
    /// logged again, no rest follows it, and the next set stays the next.
    public mutating func putRight(_ entry: Entry? = nil) throws {
        guard let correcting else { return }
        if let entry { try fill(correcting, with: entry) }
        reopened?.row = nil
    }

    /// Back to where the workout is.
    public mutating func closeReopened() { reopened = nil }

    /// Below now it ends now, as any other rest does. What is put on one already
    /// over counts from now, and nothing can be taken off it.
    public mutating func moveRest(by seconds: TimeInterval, now: Date) {
        guard let rest, seconds > 0 || rest.endsAt > now else { return }
        self.rest?.endsAt = max(now, max(rest.endsAt, now).addingTimeInterval(seconds))
    }

    /// How long the rest was to be, whatever has since been put on it or taken off.
    public var restLength: TimeInterval? { rest.flatMap { block($0.after.block) }.map { TimeInterval($0.restSeconds) } }

    public mutating func endRest() { rest = nil }

    // MARK: - Finishing

    /// Finish, or half an hour after the last set when that is earlier: a
    /// workout left open all evening did not last all evening. Never longer than
    /// the server takes, or one gone on with the next night could not be saved.
    public func endedAt(finishedAt: Date) -> Date {
        min(finishedAt, startedAt.addingTimeInterval(LoggedWorkoutLimits.length),
            lastLoggedAt?.addingTimeInterval(Self.longestTail) ?? finishedAt)
    }

    /// START, unless the phone's clock was put back past it since. Then the
    /// first set logged by the clock put right is the best that is known: a
    /// workout that ends before it starts is one the server never takes.
    public func startedAt(finishedAt: Date) -> Date {
        let end = endedAt(finishedAt: finishedAt)
        guard startedAt > end else { return startedAt }
        return min(end, blocks.flatMap(\.rows).compactMap(\.loggedAt).min() ?? end)
    }

    /// Only what was logged, in the workout's order. Nil when nothing was.
    public func submission(finishedAt: Date, keepBoth: Bool) -> LoggedWorkoutSubmission? {
        let exercises = blocks.compactMap { block -> LoggedWorkoutSubmission.Exercise? in
            let sets = block.rows.filter { $0.loggedAt != nil }.map(\.set)
            return sets.isEmpty ? nil : .init(templateID: block.templateID, title: block.title,
                                              supersetID: block.supersetID, sets: sets)
        }
        guard !exercises.isEmpty else { return nil }
        let leftOut = leftOut
        return LoggedWorkoutSubmission(
            schemaVersion: LoggedWorkouts.schemaVersion, id: id.uuidString.lowercased(), routineID: routineID, title: title,
            startedAt: startedAt(finishedAt: finishedAt), endedAt: endedAt(finishedAt: finishedAt), keepBoth: keepBoth, exercises: exercises,
            planID: planID, leftOut: leftOut.isEmpty ? nil : Array(leftOut.prefix(LoggedWorkoutLimits.exercises)),
            rookSlots: submittedRookSlots, rookPracticeSlots: submittedRookPracticeSlots,
            rookPlanReceipt: submittedRookPracticeSlots == nil ? nil : rivalMatch?.plannedVisit?.receipt)
    }
}

extension LoggedSet {
    /// Its own fields, open to change. The payload's stay fixed, because it is
    /// also what is planned and what was done last time.
    struct Fields {
        var kind: String
        var weightKilograms: Double?
        var repetitions: Int?
        var durationSeconds: Double?
        var distanceMetres: Double?
    }

    /// Without the figures no set can have. The server refuses the whole
    /// workout for one, and these come from a routine or from last time, where
    /// a nought says only that nothing was filled in.
    var possible: LoggedSet {
        with { set in
            if let count = set.repetitions, !(1...LoggedWorkoutLimits.repetitions).contains(count) { set.repetitions = nil }
            if let seconds = set.durationSeconds, !(LoggedWorkoutLimits.shortest...LoggedWorkoutLimits.length).contains(seconds) { set.durationSeconds = nil }
            if let metres = set.distanceMetres, !(metres > 0 && metres <= LoggedWorkoutLimits.metres) { set.distanceMetres = nil }
            if let weight = set.weightKilograms, !(0...LoggedWorkoutLimits.kilograms).contains(weight) { set.weightKilograms = nil }
        }
    }

    func with(_ change: (inout Fields) -> Void) -> LoggedSet {
        var fields = Fields(kind: kind, weightKilograms: weightKilograms, repetitions: repetitions,
                            durationSeconds: durationSeconds, distanceMetres: distanceMetres)
        change(&fields)
        return LoggedSet(kind: fields.kind, weightKilograms: fields.weightKilograms, repetitions: fields.repetitions,
                         durationSeconds: fields.durationSeconds, distanceMetres: fields.distanceMetres)
    }
}
