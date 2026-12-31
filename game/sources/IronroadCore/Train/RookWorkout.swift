import Foundation

extension LiveWorkout {
    /// Called only when starting a saved routine. Independent random bytes of the
    /// session and row UUIDs choose the visit, the day's form and individual sets.
    public mutating func inviteRook() {
        guard routineID != nil, rookLifts == nil, id.uuid.15 < 64 else { return }
        let form = Int(id.uuid.14) / 4 - 32
        var lifts: [String: RookLift] = [:]
        for block in blocks {
            guard let known = figures.exercises.first(where: { $0.templateID == block.templateID }),
                  known.entryKind == .weighted else { continue }
            let planned = block.rows.map(\.set)
            for (index, row) in block.rows.enumerated() {
                guard row.target?.kind == "normal",
                      let last = LastTime.set(index, of: planned, in: known.lastSets), last.kind == "normal",
                      let kg = last.weightKilograms, kg > 0, kg <= LoggedWorkoutLimits.kilograms,
                      let reps = last.repetitions, (1...50).contains(reps),
                      let today = row.set.weightKilograms, abs(today - kg) <= kg * 0.1 else { continue }
                // Keep last time's load. On a good day he's more likely to get
                // another rep, but even then he can drop one on the last set.
                let roll = Int(row.id.uuid.15) + form
                let adjustment = roll < 64 ? -1 : roll >= 192 ? 1 : 0
                lifts[row.id.uuidString] = RookLift(kilograms: kg, reps: min(50, max(1, reps + adjustment)))
            }
        }
        if !lifts.isEmpty { rookLifts = lifts }
    }

    public mutating func trainSolo() { rookLifts = nil; rivalMatch = nil }

    public func rookLift(_ reference: RowReference) -> RookLift? {
        if rivalMatch != nil { return rivalTurn(reference)?.lift }
        guard let lift = rookLifts?[reference.row.uuidString],
              let row = row(reference), row.set.kind == "normal",
              row.loggedAt != nil || reference == current else { return nil }
        return lift
    }

    /// A different load isn't a win or loss on reps alone.
    public func repsAheadOfRook(_ reference: RowReference) -> Int? {
        guard let lift = rookLift(reference), let row = row(reference), row.loggedAt != nil,
              row.set.weightKilograms == lift.kilograms, let reps = row.set.repetitions else { return nil }
        return reps - lift.reps
    }
}

/// Freeze last time's working sets at the meeting. Never input today's weight
/// to the draw. Only the server picks dice and only real lifts enter the log.
public struct RivalMatch: Codable, Sendable, Equatable {
    public struct Turn: Codable, Sendable, Equatable {
        public let templateID: String
        public let baseline: RookLift
        public let roll, sides, xp: Int
        public let lift: RookLift
    }
    public let name: String
    public let routineID: String
    public let figures: TrainFiguresPayload
    public private(set) var turns: [Turn]

    private static func draw(id: String, last: RookLift, difficulty: RivalDifficulty, scorer: LiveWorkoutScorer) -> Turn? {
        let faces = RivalRoll.faces(last: last, maximum: LoggedWorkoutLimits.kilograms) { candidate in
            let set = LoggedSet(kind: "normal", weightKilograms: candidate.kilograms, repetitions: candidate.reps)
            return try? scorer.rivalXP([(id, set)])
        }
        guard let first = faces.indices.randomElement(), let second = faces.indices.randomElement() else { return nil }
        // Difficulty changes the odds, never the value of a face.
        let index: Int
        switch difficulty {
        case .easy: index = Bool.random() ? min(first, second) : first
        case .normal: index = Int.random(in: 0..<4) == 0 ? max(first, second) : first
        case .hardcore: index = max(first, second)
        }
        return Turn(templateID: id, baseline: last, roll: index + 1, sides: faces.count,
                    xp: faces[index].xp, lift: faces[index].lift)
    }

    public init?(_ start: TrainStartPayload, settings: RivalSettings) {
        guard let scorer = LiveWorkoutScorer(start.figures) else { return nil }
        var drawn: [Turn] = []
        var seen = Set<String>()
        for exercise in start.exercises where seen.insert(exercise.templateID).inserted {
            let id = exercise.templateID
            guard let known = start.figures.exercises.first(where: { $0.templateID == id }),
                  known.entryKind == .weighted, known.rollingBest != nil else { continue }
            for (i, target) in exercise.targets.enumerated() where target.kind == "normal" {
                guard let last = LastTime.set(i, of: exercise.targets, in: known.lastSets), last.kind == "normal",
                      let kg = last.weightKilograms, kg >= 0.5, kg <= LoggedWorkoutLimits.kilograms,
                      let reps = last.repetitions, (1...50).contains(reps) else { break }
                let lastLift = RookLift(kilograms: kg, reps: reps)
                if let turn = Self.draw(id: id, last: lastLift, difficulty: settings.difficulty, scorer: scorer) {
                    drawn.append(turn)
                } else {
                    // Keep sets aligned if a later set can be scored but this one cannot.
                    break
                }
            }
        }
        guard !drawn.isEmpty else { return nil }
        self.name = settings.name
        self.routineID = start.routineID
        self.figures = start.figures
        self.turns = drawn
    }

    public func redrawn(difficulty: RivalDifficulty) -> RivalMatch {
        var fresh = self
        guard let scorer = LiveWorkoutScorer(figures) else { return self }
        fresh.turns = turns.map { turn in
            Self.draw(id: turn.templateID, last: turn.baseline, difficulty: difficulty, scorer: scorer) ?? turn
        }
        return fresh
    }

    public func scores(_ exercises: [LoggedWorkoutSubmission.Exercise], finished: Bool) throws -> (player: Int, rival: Int) {
        guard let scorer = LiveWorkoutScorer(figures) else { throw LoggedWorkoutError.invalid("rival") }
        var yours = 0, theirs = 0
        var byID: [String: [LoggedSet]] = [:]
        for exercise in exercises {
            for set in exercise.sets where set.kind == "normal" && (set.weightKilograms ?? 0) > 0 && (set.repetitions ?? 0) > 0 {
                byID[exercise.templateID, default: []].append(set)
            }
        }
        var used: [String: Int] = [:]
        for turn in turns {
            let id = turn.templateID, i = used[id, default: 0]
            if let sets = byID[id], sets.indices.contains(i) {
                yours += try scorer.rivalXP([(id, sets[i])])
                used[id] = i + 1
            } else if !finished { continue }
            theirs += turn.xp
        }
        return (yours, theirs)
    }
}

extension LiveWorkout {
    public mutating func join(_ match: RivalMatch) {
        guard routineID == match.routineID else { return }
        rivalMatch = match
    }

    public func rivalTurn(_ reference: RowReference) -> RivalMatch.Turn? {
        guard let match = rivalMatch, let block = block(reference.block),
              let row = row(reference), row.loggedAt != nil, row.set.kind == "normal",
              (row.set.weightKilograms ?? 0) > 0, (row.set.repetitions ?? 0) > 0 else { return nil }
        let logged = blocks.filter { $0.templateID == block.templateID }.flatMap(\.rows).filter {
            $0.loggedAt != nil && $0.set.kind == "normal" && ($0.set.weightKilograms ?? 0) > 0 && ($0.set.repetitions ?? 0) > 0
        }
        guard let index = logged.firstIndex(where: { $0.id == reference.row }) else { return nil }
        let turns = match.turns.filter { $0.templateID == block.templateID }
        return turns.indices.contains(index) ? turns[index] : nil
    }
}
