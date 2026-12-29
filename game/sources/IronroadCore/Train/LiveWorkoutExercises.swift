import Foundation

// Another exercise in place of one, and more of them, while the workout goes on.
// Neither needs a signal: the list on the phone says what was last done, and the
// server's figures follow (`price`).

extension LiveWorkout {
    public enum SwapOutcome: Equatable, Sendable {
        case replaced(block: UUID)
        /// `done` keeps the sets already logged.
        case split(done: UUID, next: UUID)
        /// It was to come later today, and now it is in hand.
        case changedPlaces
    }

    /// A workout with nothing in it yet. `player` prices what joins it.
    public init(title: String, player: TrainPlayerFigures, id: UUID, at instant: Date) {
        self.init(TrainStartPayload(schemaVersion: 1, routineID: "", title: title, exercises: [], figures: .init(player: player, exercises: []),
                                    lastXP: nil), id: id, at: instant)
    }

    /// Whether another may be done from the place of `block`: until every set of
    /// the workout is done, also beside an exercise that is finished.
    public func canSwap(_ block: UUID) -> Bool { self.block(block) != nil && current != nil }

    /// The sets already logged stay where they are. As many as are still to do,
    /// warm-ups apart, are done with `listing`, which is then in hand. From an
    /// exercise that is finished it comes next, with all of last time's sets. A
    /// rest goes on, and a hold or a run that was going ends and logs nothing.
    @discardableResult
    public mutating func swap(block id: UUID, for listing: TrainExerciseListing, makeID: () -> UUID = UUID.init) throws -> SwapOutcome {
        guard canSwap(id), let index = blocks.firstIndex(where: { $0.id == id }) else { throw LiveWorkoutError.cannotChange }
        let old = blocks[index], isFinished = old.isFinished
        if let later = blocks.lastIndex(where: { $0.templateID == listing.id && $0.id != id && $0.loggedCount == 0 }) {
            let other = blocks[later]
            // Of a finished one nothing is left to do later.
            if !isFinished {
                blocks[index] = other.with(supersetID: old.supersetID)
                blocks[later] = old.with(supersetID: other.supersetID)
            }
            bringForward(other.id)
            return .changedPlaces
        }
        guard old.loggedCount == 0 || blocks.count < LoggedWorkoutLimits.exercises else { throw LiveWorkoutError.noRoom }
        let left = old.rows.filter { $0.loggedAt == nil && !$0.set.isWarmUp }.map(\.set)
        let last = listing.lastWorkingSets
        let planned = (left.isEmpty ? [LoggedSet(kind: "normal")] : left).enumerated().map { place, set in
            guard let same = place < last.count ? last[place] : last.last else {
                return LoggedSet(kind: set.kind, repetitions: listing.entryKind.countsRepetitions ? set.repetitions ?? Self.usualRepetitions : nil)
            }
            return same.with { $0.kind = set.kind }
        }
        // The rest was planned for this place, whatever is done in it.
        var new = join(listing, sets: isFinished ? Self.usualSets(of: listing) : planned, supersetID: old.supersetID, makeID: makeID).with(supersetID: old.supersetID, restSeconds: old.restSeconds)
        if old.loggedCount == 0 {
            new.planned = old.planned
            blocks[index] = new
        } else {
            new.doneBefore = old.round
            if !isFinished, let planned = old.planned {
                blocks[index].planned = min(planned, old.workingSetsDone)
                new.planned = max(0, planned - old.workingSetsDone)
            }
            blocks[index].rows.removeAll { $0.loggedAt == nil }
            blocks.insert(new, at: index + 1)
        }
        bringForward(new.id)
        return old.loggedCount == 0 ? .replaced(block: new.id) : .split(done: id, next: new.id)
    }

    /// At the end, in the order chosen, each with the sets it had last time.
    @discardableResult
    public mutating func add(_ listings: [TrainExerciseListing], makeID: () -> UUID = UUID.init) throws -> [UUID] {
        guard blocks.count + listings.count <= LoggedWorkoutLimits.exercises else { throw LiveWorkoutError.noRoom }
        let wasDone = current == nil
        let added = listings.map { listing in
            var block = join(listing, sets: Self.usualSets(of: listing), supersetID: nil, makeID: makeID)
            if unpriced?.contains(listing.id) == true { block.awaitsRest = true }
            return block
        }
        blocks += added
        // With nothing else left to do, the first of them is next.
        if wasDone, let first = added.first { bringForward(first.id) }
        return added.map(\.id)
    }

    /// Takes out an exercise with nothing logged in it.
    public mutating func remove(block id: UUID) throws {
        guard let index = blocks.firstIndex(where: { $0.id == id }), blocks[index].loggedCount == 0 else { throw LiveWorkoutError.cannotChange }
        let gone = blocks.remove(at: index)
        if let planned = gone.planned, planned > 0 {
            takenOut = (takenOut ?? []) + [LeftOutLift(templateID: gone.templateID, title: gone.title, done: 0, planned: planned)]
        }
        if distanceClock?.row.block == id { distanceClock = nil }
        if hold?.row.block == id { hold = nil }
        if reopened?.block == id { reopened = nil }
        if front == id || opened == id {
            let near = blocks.indices.contains(index) ? blocks[index] : blocks.last
            front = near?.id
            opened = nil
        }
        if current == nil { endRest() }
    }

    /// The server's figures for one that joined on the day. What the player has
    /// been shown to lift stays: only what its sets pay is new, and its rest.
    public mutating func price(_ figures: TrainExerciseFigures) {
        guard unpriced?.contains(figures.templateID) == true,
              let place = self.figures.exercises.firstIndex(where: { $0.templateID == figures.templateID }) else { return }
        unpriced?.remove(figures.templateID)
        if unpriced?.isEmpty == true { unpriced = nil }
        var exercises = self.figures.exercises
        // The counted history knows more of last time than the Log does.
        exercises[place] = figures.lastSets.isEmpty ? figures.with(last: exercises[place]) : figures
        self.figures = TrainFiguresPayload(player: self.figures.player, exercises: exercises)
        guard let rest = figures.restSeconds else { return }
        for index in blocks.indices where blocks[index].templateID == figures.templateID && blocks[index].awaitsRest == true {
            blocks[index] = blocks[index].with(supersetID: blocks[index].supersetID, restSeconds: rest)
        }
    }

    private static let usualRepetitions = 10

    private static func usualSets(of listing: TrainExerciseListing) -> [LoggedSet] {
        usualSets(last: listing.last?.sets ?? [], kind: listing.entryKind)
    }

    /// An exercise's sets where no routine says them: all of last time's, or
    /// three with no weight for one never done.
    public static func usualSets(last: [LoggedSet], kind: LiftEntryKind) -> [LoggedSet] {
        guard last.isEmpty else { return last }
        let new = LoggedSet(kind: "normal", repetitions: kind.countsRepetitions ? usualRepetitions : nil)
        return Array(repeating: new, count: kind == .distance ? 1 : 3)
    }

    private mutating func join(_ listing: TrainExerciseListing, sets: [LoggedSet], supersetID: Int?, makeID: () -> UUID) -> Block {
        var known = figures.exercises.first { $0.templateID == listing.id }
        if known == nil {
            // Until the server has said more its sets are "XP waiting".
            let stand = TrainExerciseFigures(templateID: listing.id, title: listing.title, shortName: listing.shortName, mark: listing.mark,
                                             entryKind: listing.entryKind, shares: [], lastSets: listing.last?.sets ?? [], lastDoneAt: listing.last?.at)
            figures = TrainFiguresPayload(player: figures.player, exercises: figures.exercises + [stand])
            unpriced = (unpriced ?? []).union([listing.id])
            known = stand
        }
        return Block(id: makeID(), templateID: listing.id, title: listing.title, notes: nil, supersetID: supersetID,
                     restSeconds: known?.restSeconds ?? Self.usualRest,
                     rows: sets.prefix(LoggedWorkoutLimits.setsPerExercise).map { set in
                         let target = set.possible
                         // A time on a distance still to do means a typed one.
                         return SetRow(id: makeID(), target: target,
                                       set: listing.entryKind == .distance ? target.with { $0.durationSeconds = nil } : target)
                     })
    }
}

extension TrainExerciseListing {
    var lastWorkingSets: [LoggedSet] { (last?.sets ?? []).filter { !$0.isWarmUp } }
}

private extension LiftEntryKind {
    var countsRepetitions: Bool { self != .timed && self != .distance }
}

private extension LiveWorkout.Block {
    /// A superset's number belongs to the place, not to the exercise in it.
    func with(supersetID: Int?, restSeconds: Int? = nil) -> Self {
        var block = Self(id: id, templateID: templateID, title: title, notes: notes, supersetID: supersetID,
                         restSeconds: restSeconds ?? self.restSeconds, rows: rows)
        block.doneBefore = doneBefore
        block.planned = planned
        // One that still waits for its rest goes on waiting, unless this is it.
        if restSeconds == nil { block.awaitsRest = awaitsRest }
        return block
    }
}

private extension TrainExerciseFigures {
    func with(last other: Self) -> Self {
        Self(templateID: templateID, title: title, shortName: shortName, mark: mark, entryKind: entryKind, activity: activity,
             needsWeight: needsWeight, equipment: equipment, shares: shares, rollingBest: rollingBest, modifiers: modifiers,
             lastSets: other.lastSets, lastDoneAt: other.lastDoneAt, restSeconds: restSeconds, marks: marks)
    }
}
