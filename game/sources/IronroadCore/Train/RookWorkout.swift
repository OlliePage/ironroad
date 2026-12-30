import Foundation

/// Rook goes first. Keep his lifts beside the draft, never among the player's sets.
public struct RookLift: Codable, Equatable, Sendable {
    public let kilograms: Double
    public let reps: Int

    public init(kilograms: Double, reps: Int) {
        self.kilograms = kilograms
        self.reps = reps
    }
}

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

    public mutating func trainSolo() {
        guard rookWagerID == nil, pendingRookDecision == nil else { return }
        rookLifts = nil
        rookMatch = nil
    }

    public func rookLift(_ reference: RowReference) -> RookLift? {
        guard rookMatch?.accepted != false, let lift = rookLifts?[reference.row.uuidString],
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
}

extension RookLift {
    fileprivate var set: LoggedSet { LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: reps) }
}

extension LiveWorkout {
    /// Keep the original comparison visit when the scoring figures aren't ready.
    /// Once offered, the row identities and the scoring snapshot stay in the draft.
    public mutating func offerRookMatch() {
        guard rookMatch == nil, !hasLoggedSets else { return }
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

    public var rookWagerID: String? { rookMatch?.wagerID }

    /// Check the server's schedule before committing. Added sets never take a
    /// missing original's place. The working-set ordinal excludes warm-ups.
    public func canBindRookWager(_ wager: RookWager) -> Bool {
        wagerBinding(wager) != nil
    }

    private func wagerBinding(_ wager: RookWager) -> (RookMatch, [String: RookLift])? {
        guard wager.workoutID == id.uuidString.lowercased(), wager.routineID == routineID, planID == nil,
              !wager.id.isEmpty, !wager.sets.isEmpty, wager.receipt == nil,
              pendingRookDecision == nil || pendingRookDecision == wager.id,
              wager.state == .offered || wager.state == .accepted else { return nil }
        if let match = rookMatch, let bound = match.wagerID {
            // A retried response must not reindex rows after a skip, swap or correction.
            guard bound == wager.id, wager.state == .accepted, let scheduled = match.scheduled,
                  let lifts = rookLifts, scheduled.count == wager.sets.count else { return nil }
            for (slot, sent) in zip(scheduled, wager.sets) {
                guard slot.templateID == sent.templateID, let lift = lifts[slot.row.uuidString], lift == sent.lift else { return nil }
            }
            return (match, lifts)
        }
        guard finishedAt == nil, !blocks.contains(where: { $0.workingSetsDone > 0 }) else { return nil }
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
                if wager.state == .accepted {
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
        rookLifts = lifts
        return true
    }

    /// Parallel to the flattened submission, retaining original offsets even
    /// when the workout order changes. Never attach this key on an ordinary log.
    var submittedRookSlots: [Int]? {
        guard rookWagerID != nil, let schedule = rookMatch?.scheduled else { return nil }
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
        guard let match = rookMatch, match.accepted, let lifts = rookLifts,
              let scorer = LiveWorkoutScorer(match.figures) else { return nil }
        // A server wager is estimated on the local snapshot until its receipt arrives.
        let scoringInstant = match.wagerID == nil ? startedAt : match.figures.player.instant
        var ids: [UUID] = []
        var yours: [LiveWorkoutScorer.MatchSet] = [], theirs: [LiveWorkoutScorer.MatchSet] = []
        for block in blocks {
            for row in block.rows where row.loggedAt != nil && row.set.kind == "normal" {
                guard let rival = lifts[row.id.uuidString] else { continue }
                yours.append((block.templateID, row.set))
                ids.append(row.id)
                theirs.append((block.templateID, rival.set))
            }
        }
        guard let you = scorer.matchXP(yours, at: scoringInstant),
              let rook = scorer.matchXP(theirs, at: scoringInstant) else { return nil }

        // Look for a change of lead within a rep of last time. Never alter the
        // planned count or imply that going further would win the workout.
        func leadAt() -> Int? {
            guard you <= rook, correcting == nil, let current, let row = row(current),
                  row.loggedAt == nil, row.set.kind == "normal", let block = block(current.block),
                  let last = match.previous[current.row.uuidString], let rival = lifts[current.row.uuidString],
                  let target = scorer.matchXP(theirs + [(block.templateID, rival.set)], at: scoringInstant) else { return nil }
            let low = max(1, last.reps - 1), high = min(30, last.reps + 1)
            guard low <= high else { return nil }
            for reps in max(1, low - 1)...high {
                let candidate = row.set.with { $0.repetitions = reps }
                guard let score = scorer.matchXP(yours + [(block.templateID, candidate)], at: scoringInstant) else { return nil }
                if score > target { return reps >= low ? reps : nil }
            }
            return nil
        }
        // Use changes in the rounded whole score. Independently rounding each
        // lift can make the visible breakdown disagree with the match result.
        var gains: [UUID: Int] = [:]
        if includingRows {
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
    public let transfer: Int?
    public let yourBefore, rookBefore, yourAfter, rookAfter: Int64?

    fileprivate init(receipt: RookWager.Receipt, count: Int) {
        you = receipt.you
        rook = receipt.rook
        self.count = count
        transfer = receipt.transfer
        yourBefore = receipt.yourBefore
        rookBefore = receipt.rookBefore
        yourAfter = receipt.yourAfter
        rookAfter = receipt.rookAfter
    }

    init(you: Int, rook: Int, count: Int) {
        self.you = you
        self.rook = rook
        self.count = count
        transfer = nil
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
        guard rookWagerID == nil, let match = rookMatch, match.accepted, let lifts = rookLifts,
              let scorer = LiveWorkoutScorer(match.figures) else { return nil }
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
              (4...6).contains(yourStake), (4...6).contains(rookStake), yourStake + rookStake == 10,
              min(receipt.yourBefore, receipt.yourAfter, receipt.rookBefore, receipt.rookAfter) >= 0 else { return nil }
        let outcome: State = receipt.you == receipt.rook ? .draw : receipt.you > receipt.rook ? .won : .lost
        let transfer = outcome == .draw ? 0 : outcome == .won ? rookStake : -yourStake
        let change = Int64(transfer) * Kinetics.thousandthsPerCoin
        guard state == outcome, receipt.transfer == transfer,
              receipt.yourAfter - receipt.yourBefore == change,
              receipt.rookBefore - receipt.rookAfter == change else { return nil }
        return RookResult(receipt: receipt, count: sets.count)
    }
}
