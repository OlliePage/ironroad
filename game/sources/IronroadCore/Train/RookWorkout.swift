import Foundation

/// Freeze last time's working sets at the meeting. Never input today's weight
/// to the draw. Only the server picks dice and only real lifts enter the log.
public struct RivalMatch: Codable, Sendable, Equatable {
    public struct Turn: Codable, Sendable, Equatable {
        public let templateID: String
        public let baseline: RookLift
        public let roll, sides, xp: Int
        public let lift: RookLift
    }
    /// A missing value identifies an older saved match.
    public let isFirstSession: Bool?
    public let plannedVisit: RivalPlanVisit?
    /// Frozen by the recording transaction, before any delayed Energy settlement.
    public var savedPlannedPractice: Bool?
    public let name: String
    public let routineID: String
    public let figures: TrainFiguresPayload
    public private(set) var turns: [Turn]

    static func normalIndex(_ first: Int, _ second: Int, _ selector: Int) -> Int {
        selector == 0 ? max(first, second) : first
    }

    static func faces(id: String, last: RookLift, scorer: LiveWorkoutScorer) -> [RivalRoll.Face] {
        RivalRoll.faces(last: last, maximum: LoggedWorkoutLimits.kilograms) { candidate in
            let set = LoggedSet(kind: "normal", weightKilograms: candidate.kilograms, repetitions: candidate.reps)
            return try? scorer.rivalXP([(id, set)])
        }
    }

    private static func draw(id: String, last: RookLift, difficulty: RivalDifficulty, scorer: LiveWorkoutScorer) -> Turn? {
        let faces = faces(id: id, last: last, scorer: scorer)
        guard let first = faces.indices.randomElement(), let second = faces.indices.randomElement() else { return nil }
        // Difficulty changes the odds, never the value of a face.
        let index: Int
        switch difficulty {
        case .easy: index = Bool.random() ? min(first, second) : first
        case .normal: index = normalIndex(first, second, Int.random(in: 0..<4))
        case .hardcore: index = max(first, second)
        }
        return Turn(templateID: id, baseline: last, roll: index + 1, sides: faces.count,
                    xp: faces[index].xp, lift: faces[index].lift)
    }

    public init?(_ start: TrainStartPayload, settings: RivalSettings, sessions: [RivalSession]? = nil,
                 levels: FriendLevels? = nil, plannedVisit: RivalPlanVisit? = nil) {
        guard start.planID == plannedVisit?.plan.id, plannedVisit?.plan == start.rivalLiftPlan,
              plannedVisit?.plan.matches(start) != false else { return nil }
        self.plannedVisit = plannedVisit
        guard let scorer = LiveWorkoutScorer(start.figures) else { return nil }
        var drawn: [Turn] = []
        var practice: [Turn] = []
        let history = sessions?.sorted { $0.date > $1.date }
        var seen = Set<String>()
        for exercise in start.exercises where seen.insert(exercise.templateID).inserted {
            let id = exercise.templateID
            guard let known = start.figures.exercises.first(where: { $0.templateID == id }),
                  known.entryKind == .weighted else { continue }
            if let history {
                let previous = history.lazy.compactMap { $0.lifts?[id] }.first ?? []
                let roles = ExerciseAttributionTable.builtIn.roles(for: id) ?? [:]
                let level = levels?.skills.filter { entry in
                    Skill(rawValue: entry.skill).map { roles[$0] == .main } ?? false
                }.map(\.level).max() ?? 1
                let opening = RookLift(kilograms: RivalWork.openingLoad(for: id, level: level), reps: 8)
                for (i, _) in exercise.targets.filter({ $0.kind == "normal" }).enumerated() {
                    if previous.indices.contains(i), known.rollingBest != nil,
                       let turn = Self.draw(id: id, last: previous[i], difficulty: settings.difficulty, scorer: scorer) {
                        drawn.append(turn)
                    } else {
                        let lift = previous.indices.contains(i) ? previous[i] : previous.last ?? opening
                        practice.append(Turn(templateID: id, baseline: lift, roll: 0, sides: 0, xp: 0, lift: lift))
                    }
                }
                continue
            }
            guard known.rollingBest != nil else { continue }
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
        isFirstSession = drawn.isEmpty && !practice.isEmpty
        if drawn.isEmpty { drawn = practice }
        guard !drawn.isEmpty else { return nil }
        self.name = settings.name
        self.routineID = start.routineID
        self.figures = start.figures
        self.turns = drawn
    }

    public func redrawn(difficulty: RivalDifficulty) -> RivalMatch {
        guard isFirstSession != true else { return self }
        var fresh = self
        guard let scorer = LiveWorkoutScorer(figures) else { return self }
        fresh.turns = turns.map { turn in
            Self.draw(id: turn.templateID, last: turn.baseline, difficulty: difficulty, scorer: scorer) ?? turn
        }
        return fresh
    }

    public func scores(_ exercises: [LoggedWorkoutSubmission.Exercise], finished: Bool, slots: [Int]? = nil) throws -> (player: Int, rival: Int) {
        guard let scorer = LiveWorkoutScorer(figures) else { throw LoggedWorkoutError.invalid("rival") }
        var yours = 0, theirs = 0
        if let slots {
            // Like the workout log, slots include warm-ups, but only original
            // working rows have a non-negative index. An extra cannot fill a skip.
            guard slots.count == exercises.reduce(0, { $0 + $1.sets.count }) else {
                throw LoggedWorkoutError.invalid("rookSlots")
            }
            var used = Set<Int>()
            var index = 0
            for exercise in exercises {
                for set in exercise.sets {
                    let slot = slots[index]
                    index += 1
                    if slot == -1 { continue }
                    guard turns.indices.contains(slot), used.insert(slot).inserted,
                          turns[slot].templateID == exercise.templateID,
                          set.kind == "normal", (set.weightKilograms ?? 0) > 0, (set.repetitions ?? 0) > 0 else {
                        throw LoggedWorkoutError.invalid("rookSlots")
                    }
                    if isFirstSession != true { yours += try scorer.rivalXP([(exercise.templateID, set)]) }
                    theirs += turns[slot].xp
                }
            }
            if finished { theirs = turns.reduce(0) { $0 + $1.xp } }
            return (yours, theirs)
        }
        guard isFirstSession != true else { return (0, 0) }
        // Existing profile drafts predate row identities in the submission.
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
    /// Called only when starting a saved routine. Independent random bytes of the
    /// session and row UUIDs choose the visit, the day's form and individual sets.
    public mutating func inviteRook() {
        guard planID == nil, routineID != nil, declinedRook != true, rivalMatch == nil, rookLifts == nil, id.uuid.15 < 64 else { return }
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

    public mutating func trainSolo() {
        guard rookWagerID == nil, pendingRookDecision == nil, !rookGearLocked else { return }
        declinedRook = true
        rivalMatch = nil
        rivalBody = nil
        rookLifts = nil
        rookMatch = nil
    }

    public func rookLift(_ reference: RowReference) -> RookLift? {
        if rivalMatch != nil, rookMatch == nil { return rivalTurn(reference)?.lift }
        guard rookMatch?.accepted != false, let lift = rookLifts?[reference.row.uuidString],
              let row = row(reference), row.set.kind == "normal",
              row.loggedAt != nil || reference == current else { return nil }
        return lift
    }

    /// Standalone and paired Watch rests show the same accepted turn.
    /// Do not reveal a wager's next lift or an unanswered invitation.
    public var rookRestLift: RookLift? {
        guard rest != nil, finishedAt == nil, rookWagerID == nil, !rookGearLocked,
              rookAgreement == nil, let current else { return nil }
        return rookLift(current)
    }

    /// A different load isn't a win or loss on reps alone.
    public func repsAheadOfRook(_ reference: RowReference) -> Int? {
        guard let lift = rookLift(reference), let row = row(reference), row.loggedAt != nil,
              row.set.weightKilograms == lift.kilograms, let reps = row.set.repetitions else { return nil }
        return reps - lift.reps
    }
}

public struct RookInvitation: Equatable, Sendable {
    public let last: RookLift
    public let count: Int
}

public struct RookScore: Equatable, Sendable {
    public let you: Int
    public let rook: Int
    public let count: Int
    public let total: Int
    public let leadAt: Int?
    /// The change in the displayed total at each completed pair, keyed by the player's row.
    public let rookByRow: [UUID: Int]
}

struct RookMatch: Codable, Equatable, Sendable {
    let figures: TrainFiguresPayload
    let previous: [String: RookLift]
    /// A later edit can delete an entire exercise. Keep the original order
    /// and template alongside the agreed rows, not just the ones left in view.
    struct Slot: Codable, Equatable, Sendable {
        let templateID: String
        let row: UUID
    }
    var scheduled: [Slot]?
    var accepted = false
    /// Only the server can accept a funded match. The ordered schedule above then holds its slot offsets.
    var wagerID: String?
    var gearLocked: Bool?
}

extension RookLift {
    fileprivate var set: LoggedSet { LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: reps) }
}

extension LiveWorkout {
    /// Keep the original comparison visit when the scoring figures aren't ready.
    /// Once offered, the row identities and the scoring snapshot stay in the draft.
    public mutating func offerRookMatch() {
        guard rookMatch == nil, rivalMatch == nil, declinedRook != true, !hasLoggedSets else { return }
        inviteRook()
        guard let lifts = rookLifts, let scorer = LiveWorkoutScorer(figures) else { return }
        var previous: [String: RookLift] = [:]
        var priced: [LiveWorkoutScorer.MatchSet] = []
        var scheduled: [RookMatch.Slot] = []
        for block in blocks {
            guard let known = figures.exercises.first(where: { $0.templateID == block.templateID }),
                  known.rollingBest != nil, !known.shares.isEmpty else { continue }
            let planned = block.rows.map(\.set)
            for (index, row) in block.rows.enumerated() {
                guard let rival = lifts[row.id.uuidString], row.target?.kind == "normal",
                      let last = LastTime.set(index, of: planned, in: known.lastSets),
                      let kg = last.weightKilograms, let reps = last.repetitions else { continue }
                previous[row.id.uuidString] = RookLift(kilograms: kg, reps: reps)
                priced.append((block.templateID, rival.set))
                scheduled.append(.init(templateID: block.templateID, row: row.id))
            }
        }
        guard !priced.isEmpty, scorer.matchXP(priced, at: startedAt) != nil else { return }
        rookLifts = lifts.filter { previous[$0.key] != nil }
        rookMatch = RookMatch(figures: figures, previous: previous, scheduled: scheduled)
    }

    public func rookInvitation(at reference: RowReference?) -> RookInvitation? {
        guard let match = rookMatch, !match.accepted, let reference, reference == current,
              correcting == nil, row(reference)?.set.kind == "normal",
              let last = match.previous[reference.row.uuidString] else { return nil }
        return RookInvitation(last: last, count: match.previous.count)
    }

    public mutating func acceptRookMatch() {
        guard rookInvitation(at: current) != nil else { return }
        rookMatch?.accepted = true
    }

    /// A paid match needs consent before even a warm-up. Preview the first
    /// working set without advancing the routine or accepting the free match.
    public var rookWagerInvitation: RookInvitation? {
        guard planID == nil, rivalMatch != nil, rivalMatch?.isFirstSession != true, pendingGearDecision == nil, !hasLoggedSets, finishedAt == nil, current != nil, correcting == nil,
              declinedRook != true, !rookGearLocked, let match = rookMatch, !match.accepted,
              let first = match.scheduled?.first, let last = match.previous[first.row.uuidString] else { return nil }
        return RookInvitation(last: last, count: match.previous.count)
    }

    /// A drawn invitation is only a possibility until the player accepts.
    public var trainingWithRival: Bool { rivalMatch != nil && rookMatch?.accepted == true && finishedAt == nil }

    public var rookName: String { rookAgreement?.rivalName ?? rivalMatch?.name ?? "Rook" }
    public var rookGearLocked: Bool { rookMatch?.gearLocked == true }

    /// The server chooses one opponent. Freeze the same turns against row UUIDs
    /// for every comparison, even when a set is removed or the draft resumes.
    public mutating func join(_ match: RivalMatch, gearLocked: Bool = false, season: RivalSeason? = nil) {
        guard routineID == match.routineID, finishedAt == nil, planID == match.plannedVisit?.plan.id,
              rivalLiftPlan == match.plannedVisit?.plan,
              match.plannedVisit.map({ $0.workoutID == id && !gearLocked }) ?? true,
              pendingRookDecision == nil, rookWagerID == nil, !rookGearLocked,
              declinedRook != true, !match.turns.isEmpty,
              gearLocked || (rivalMatch == nil && rookMatch?.accepted != true),
              LiveWorkoutScorer(match.figures) != nil else { return }
        var available: [String: [SetRow]] = [:]
        for block in blocks where available[block.templateID] == nil {
            available[block.templateID] = block.rows.filter { $0.target?.kind == "normal" }.reversed()
        }
        var schedule: [RookMatch.Slot] = []
        var previous: [String: RookLift] = [:], lifts: [String: RookLift] = [:]
        for turn in match.turns {
            guard let row = available[turn.templateID]?.popLast(), row.loggedAt == nil,
                  previous[row.id.uuidString] == nil else { return }
            schedule.append(.init(templateID: turn.templateID, row: row.id))
            previous[row.id.uuidString] = turn.baseline
            lifts[row.id.uuidString] = turn.lift
        }
        rivalMatch = match
        rivalBody = season?.rivalBody
        rookLifts = lifts
        rookMatch = RookMatch(figures: match.figures, previous: previous, scheduled: schedule,
                              accepted: gearLocked, gearLocked: gearLocked)
    }

    public func rivalTurn(_ reference: RowReference) -> RivalMatch.Turn? {
        guard let match = rivalMatch, rookMatch?.accepted != false, let block = block(reference.block),
              let row = row(reference), row.loggedAt != nil, row.set.kind == "normal",
              (row.set.weightKilograms ?? 0) > 0, (row.set.repetitions ?? 0) > 0 else { return nil }
        if let schedule = rookMatch?.scheduled {
            guard let i = schedule.firstIndex(where: { $0.row == reference.row && $0.templateID == block.templateID }),
                  match.turns.indices.contains(i) else { return nil }
            return match.turns[i]
        }
        let logged = blocks.filter { $0.templateID == block.templateID }.flatMap(\.rows).filter {
            $0.loggedAt != nil && $0.set.kind == "normal" && ($0.set.weightKilograms ?? 0) > 0 && ($0.set.repetitions ?? 0) > 0
        }
        guard let index = logged.firstIndex(where: { $0.id == reference.row }) else { return nil }
        let turns = match.turns.filter { $0.templateID == block.templateID }
        return turns.indices.contains(index) ? turns[index] : nil
    }

    public var rookWagerID: String? { rookMatch?.wagerID }

    /// Check the server's schedule before committing. Added sets never take a
    /// missing original's place. The working-set ordinal excludes warm-ups.
    public func canBindRookWager(_ wager: RookWager) -> Bool {
        wagerBinding(wager) != nil
    }

    private func wagerBinding(_ wager: RookWager) -> (RookMatch, [String: RookLift])? {
        guard pendingGearDecision == nil, !rookGearLocked, rivalMatch == nil || (wager.validTerms != nil && rookWagerInvitation != nil),
              declinedRook != true, wager.workoutID == id.uuidString.lowercased(), wager.routineID == routineID, planID == nil,
              !wager.id.isEmpty, !wager.sets.isEmpty, wager.receipt == nil,
              pendingRookDecision == nil || pendingRookDecision == wager.id,
              wager.state == .offered || wager.state == .accepted else { return nil }
        if let agreed = rookAgreement {
            guard agreed.id == wager.id, agreed.validTerms == wager.validTerms, agreed.sets == wager.sets else { return nil }
        }
        if let match = rookMatch, let bound = match.wagerID {
            // A retried response must not reindex rows after a skip, swap or correction.
            guard bound == wager.id, wager.state == .accepted, let scheduled = match.scheduled,
                  let lifts = rookLifts, scheduled.count == wager.sets.count else { return nil }
            for (slot, sent) in zip(scheduled, wager.sets) {
                guard slot.templateID == sent.templateID, lifts[slot.row.uuidString] == sent.lift else { return nil }
            }
            return (match, lifts)
        }
        guard finishedAt == nil, !blocks.contains(where: { $0.workingSetsDone > 0 }) else { return nil }
        if wager.terms != nil {
            guard rookMatch?.accepted != true, wager.validTerms != nil, wager.sets.allSatisfy({ $0.lift == nil }), !hasLoggedSets else { return nil }
        }
        let snapshot = rookMatch?.figures ?? figures
        var seen = Set<String>()
        var previous: [String: RookLift] = [:], lifts: [String: RookLift] = [:]
        var scheduled: [RookMatch.Slot] = []
        for block in blocks {
            let rows = block.rows.filter { $0.target?.kind == "normal" }
            guard !rows.isEmpty, seen.insert(block.templateID).inserted,
                  let known = snapshot.exercises.first(where: { $0.templateID == block.templateID }),
                  known.entryKind == .weighted else { return nil }
            let history = known.lastSets.filter { !$0.isWarmUp }
            for (index, row) in rows.enumerated() {
                guard wager.sets.indices.contains(scheduled.count), row.set.kind == "normal",
                      history.indices.contains(index), let kg = history[index].weightKilograms,
                      let reps = history[index].repetitions, kg > 0, kg <= LoggedWorkoutLimits.kilograms,
                      (1...50).contains(reps), previous[row.id.uuidString] == nil else { return nil }
                let sent = wager.sets[scheduled.count]
                guard sent.templateID == block.templateID, sent.index == index else { return nil }
                if wager.state == .accepted && wager.terms == nil {
                    guard let lift = sent.lift, lift.kilograms > 0, lift.kilograms <= LoggedWorkoutLimits.kilograms,
                          (1...50).contains(lift.reps) else { return nil }
                    lifts[row.id.uuidString] = lift
                }
                previous[row.id.uuidString] = RookLift(kilograms: kg, reps: reps)
                scheduled.append(.init(templateID: block.templateID, row: row.id))
            }
        }
        guard scheduled.count == wager.sets.count else { return nil }
        return (RookMatch(figures: snapshot, previous: previous, scheduled: scheduled, accepted: true, wagerID: wager.id), lifts)
    }

    @discardableResult
    public mutating func bindRookWager(_ wager: RookWager) -> Bool {
        guard wager.state == .accepted, let (match, lifts) = wagerBinding(wager) else { return false }
        rookMatch = match
        if wager.validTerms != nil {
            rivalMatch = nil
            rookAgreement = wager
        }
        rookLifts = lifts
        return true
    }

    /// Parallel to the flattened submission, retaining original offsets even
    /// when the workout order changes. Never attach this key on an ordinary log.
    var submittedRookSlots: [Int]? {
        guard rookWagerID != nil || rookGearLocked, let schedule = rookMatch?.scheduled else { return nil }
        return rookSlotOffsets(schedule)
    }

    var submittedRookPracticeSlots: [Int]? {
        guard rookWagerID == nil, !rookGearLocked, pendingGearDecision == nil, pendingRookDecision == nil,
              let rivalMatch, let match = rookMatch, match.accepted, let schedule = match.scheduled,
              schedule.count == rivalMatch.turns.count else { return nil }
        let slots = rookSlotOffsets(schedule)
        if let visit = rivalMatch.plannedVisit {
            guard visit.workoutID == id, visit.plan.id == planID, visit.plan == rivalLiftPlan,
                  slots.contains(where: { $0 >= 0 }) else { return nil }
        } else if planID != nil { return nil }
        return slots
    }

    private func rookSlotOffsets(_ schedule: [RookMatch.Slot]) -> [Int] {
        var offsets: [UUID: Int] = [:]
        for (index, slot) in schedule.enumerated() { offsets[slot.row] = index }
        return blocks.flatMap { block in
            block.rows.compactMap { row -> Int? in
                guard row.loggedAt != nil else { return nil }
                // A corrected load can be zero or blank. Keep the set in the
                // workout, but the wager only scores weighted repetitions.
                guard row.set.kind == "normal", (row.set.weightKilograms ?? 0) > 0,
                      (row.set.repetitions ?? 0) > 0, let offset = offsets[row.id],
                      schedule[offset].templateID == block.templateID else { return -1 }
                return offset
            }
        }
    }

    /// A live lead counts only completed pairs. Even on rest, when Rook's
    /// next set is visible, that set is only used for the prediction.
    public func rookScore(includingRows: Bool = true) -> RookScore? {
        guard rivalMatch?.isFirstSession != true, let match = rookMatch, match.accepted, let lifts = rookLifts, !lifts.isEmpty,
              let scorer = LiveWorkoutScorer(match.figures) else { return nil }
        // A profile die carries its own rounded score. Use that score both
        // during the turn and at settlement. Local visits and Kinetic wagers
        // instead round the whole workout once.
        var rolled: [UUID: RivalMatch.Turn] = [:]
        if let rivalMatch {
            guard let schedule = match.scheduled, schedule.count == rivalMatch.turns.count else { return nil }
            for (slot, turn) in zip(schedule, rivalMatch.turns) { rolled[slot.row] = turn }
        }
        // A server wager is estimated on the local snapshot until its receipt arrives.
        let scoringInstant = match.wagerID == nil ? startedAt : match.figures.player.instant
        var ids: [UUID] = []
        var yours: [LiveWorkoutScorer.MatchSet] = [], theirs: [LiveWorkoutScorer.MatchSet] = []
        for block in blocks {
            for row in block.rows where row.loggedAt != nil && row.set.kind == "normal" {
                guard let rival = lifts[row.id.uuidString] else { continue }
                if rivalMatch != nil {
                    guard rolled[row.id]?.templateID == block.templateID, (row.set.weightKilograms ?? 0) > 0,
                          (row.set.repetitions ?? 0) > 0 else { continue }
                }
                yours.append((block.templateID, row.set))
                ids.append(row.id)
                theirs.append((block.templateID, rival.set))
            }
        }
        let you: Int, rook: Int
        var gains: [UUID: Int] = [:]
        if rivalMatch != nil {
            var player = 0, opponent = 0
            for (id, set) in zip(ids, yours) {
                guard let turn = rolled[id], let price = try? scorer.rivalXP([set]) else { return nil }
                player += price
                opponent += turn.xp
                if includingRows { gains[id] = turn.xp }
            }
            you = player
            rook = opponent
        } else {
            guard let player = scorer.matchXP(yours, at: scoringInstant),
                  let opponent = scorer.matchXP(theirs, at: scoringInstant) else { return nil }
            you = player
            rook = opponent
        }

        // Look for a change of lead within a rep of last time. Never alter the
        // planned count or imply that going further would win the workout.
        func leadAt() -> Int? {
            guard you <= rook, correcting == nil, let current, let row = row(current),
                  row.loggedAt == nil, row.set.kind == "normal", let block = block(current.block),
                  let last = match.previous[current.row.uuidString], let rival = lifts[current.row.uuidString] else { return nil }
            let target: Int
            if rivalMatch != nil {
                guard let turn = rolled[row.id], turn.templateID == block.templateID else { return nil }
                target = rook + turn.xp
            } else {
                guard let total = scorer.matchXP(theirs + [(block.templateID, rival.set)], at: scoringInstant) else { return nil }
                target = total
            }
            let low = max(1, last.reps - 1), high = min(30, last.reps + 1)
            guard low <= high else { return nil }
            for reps in max(1, low - 1)...high {
                let candidate = row.set.with { $0.repetitions = reps }
                let score: Int
                if rivalMatch != nil {
                    guard let points = try? scorer.rivalXP([(block.templateID, candidate)]) else { return nil }
                    score = you + points
                } else {
                    guard let total = scorer.matchXP(yours + [(block.templateID, candidate)], at: scoringInstant) else { return nil }
                    score = total
                }
                if score > target { return reps >= low ? reps : nil }
            }
            return nil
        }
        // Use changes in the rounded whole score. Independently rounding each
        // lift can make the visible breakdown disagree with the match result.
        if includingRows, rivalMatch == nil {
            var previous = 0
            for (i, id) in ids.enumerated() {
                guard let total = i + 1 == ids.count ? rook : scorer.matchXP(Array(theirs.prefix(i + 1)), at: scoringInstant)
                else { return nil }
                gains[id] = total - previous
                previous = total
            }
        }
        return RookScore(you: you, rook: rook, count: yours.count, total: match.previous.count,
                         leadAt: leadAt(), rookByRow: gains)
    }
}

/// A comparison is never a wallet entry. Only a server receipt can supply
/// a transfer and the balances, all measured after each player's own forge.
public struct RookResult: Equatable, Codable, Sendable {
    public let you, rook, count: Int
    private let rivalName: String?
    public var rookName: String { rivalName ?? "Rook" }
    public let transfer: Int?
    public let terms: RookWager.Terms?
    public let yourBefore, rookBefore, yourAfter, rookAfter: Int64?

    fileprivate init(receipt: RookWager.Receipt, count: Int, terms: RookWager.Terms?, rivalName: String?) {
        self.terms = terms
        self.rivalName = rivalName
        you = receipt.you
        rook = receipt.rook
        self.count = count
        transfer = receipt.transfer
        yourBefore = receipt.yourBefore
        rookBefore = receipt.rookBefore
        yourAfter = receipt.yourAfter
        rookAfter = receipt.rookAfter
    }

    init(you: Int, rook: Int, count: Int, rivalName: String? = nil) {
        self.rivalName = rivalName
        self.you = you
        self.rook = rook
        self.count = count
        transfer = nil
        terms = nil
        yourBefore = nil
        rookBefore = nil
        yourAfter = nil
        rookAfter = nil
    }
}

extension LiveWorkout {
    /// The live comparison stops at pairs. At the finish Rook gets all his
    /// scheduled lifts, even when the player skipped or replaced a set.
    public func rookResult() -> RookResult? {
        guard rivalMatch?.isFirstSession != true, rookWagerID == nil, let match = rookMatch, match.accepted, let lifts = rookLifts,
              let scorer = LiveWorkoutScorer(match.figures) else { return nil }
        if let rivalMatch {
            guard let schedule = match.scheduled, schedule.count == rivalMatch.turns.count else { return nil }
            let exercises = submission(finishedAt: finishedAt ?? startedAt, keepBoth: false)?.exercises ?? []
            guard let score = try? rivalMatch.scores(exercises, finished: true, slots: rookSlotOffsets(schedule)) else { return nil }
            return RookResult(you: score.player, rook: score.rival, count: schedule.count, rivalName: rivalMatch.name)
        }
        var logged: [UUID: LiveWorkoutScorer.MatchSet] = [:]
        var surviving: [RookMatch.Slot] = []
        for block in blocks {
            for row in block.rows where match.previous[row.id.uuidString] != nil {
                surviving.append(.init(templateID: block.templateID, row: row.id))
                if row.loggedAt != nil && row.set.kind == "normal" {
                    logged[row.id] = (block.templateID, row.set)
                }
            }
        }
        // A draft from before scheduled rows were kept is comparable only
        // when its complete plan can still be reconstructed.
        let schedule = match.scheduled ?? surviving
        guard !schedule.isEmpty, schedule.count == match.previous.count,
              Set(schedule.map(\.row)).count == schedule.count else { return nil }
        var yours: [LiveWorkoutScorer.MatchSet] = []
        var theirs: [LiveWorkoutScorer.MatchSet] = []
        for slot in schedule {
            guard let rival = lifts[slot.row.uuidString] else { return nil }
            theirs.append((slot.templateID, rival.set))
            if let entry = logged[slot.row], entry.0 == slot.templateID { yours.append(entry) }
        }
        guard let you = yours.isEmpty ? 0 : scorer.matchXP(yours, at: startedAt),
              let rook = scorer.matchXP(theirs, at: startedAt) else { return nil }
        return RookResult(you: you, rook: rook, count: schedule.count)
    }
}

extension RookWager {
    /// The score, the announced stakes and both wallet movements must agree.
    public func rookResult() -> RookResult? {
        guard let receipt, !sets.isEmpty, receipt.you >= 0, receipt.rook >= 0,
              min(receipt.yourBefore, receipt.yourAfter, receipt.rookBefore, receipt.rookAfter) >= 0 else { return nil }
        let outcome: State = receipt.you == receipt.rook ? .draw : receipt.you > receipt.rook ? .won : .lost
        let transfer: Int
        if terms != nil {
            guard let terms = validTerms else { return nil }
            transfer = terms.transfer(you: receipt.you, rook: receipt.rook)
        } else {
            guard (4...6).contains(yourStake), (4...6).contains(rookStake), yourStake + rookStake == 10 else { return nil }
            transfer = outcome == .draw ? 0 : outcome == .won ? rookStake : -yourStake
        }
        let change = Int64(transfer) * Kinetics.thousandthsPerCoin
        guard state == outcome, receipt.transfer == transfer,
              receipt.yourAfter - receipt.yourBefore == change,
              receipt.rookBefore - receipt.rookAfter == change else { return nil }
        return RookResult(receipt: receipt, count: sets.count, terms: validTerms, rivalName: rivalName)
    }
}
