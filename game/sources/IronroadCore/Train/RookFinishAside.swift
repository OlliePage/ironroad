import Foundation

/// A line in the existing Finish review. Never an instruction to the logger.
/// A paid opponent's draw is sealed, even when the phone can price your lift.
public enum RookFinishAside: Equatable, Sendable {
    case stake(Int, until: Date)
    case gear
    case possibleCoin
    case possibleXP(Int)

    public var expiresAt: Date? {
        if case .stake(_, let expiry) = self { return expiry }
        return nil
    }

    public func line(at now: Date) -> String? {
        if let expiresAt, now >= expiresAt { return nil }
        return line
    }

    private var line: String {
        switch self {
        case .stake(let amount, _):
            "\(amount) Kinetics at stake. Even I don’t get a peek at the score."
        case .gear:
            "Gear on the line. I’ve hardly thought about it. Hardly."
        case .possibleCoin:
            "That next set could forge a Kinetic. I can almost hear the hammer."
        case .possibleXP(let xp):
            "About \(XPFormat.whole(xp)) XP in that next set. I’d hoped you hadn’t noticed."
        }
    }

    /// Price the same draft twice, with a single additional planned set on a copy.
    /// Only compare like lifts. A changed load or missed target ends the banter.
    public static func review(_ workout: LiveWorkout, figures: TrainFiguresPayload, now: Date,
                              wallet: KineticsWallet? = nil, observedAt: Date? = nil) -> Self? {
        guard let end = workout.finishedAt, (0...120).contains(now.timeIntervalSince(end)),
              let match = workout.rookMatch, match.accepted,
              workout.pendingRookDecision == nil, workout.pendingGearDecision == nil,
              let ref = workout.current, let block = workout.block(ref.block),
              match.scheduled?.contains(.init(templateID: block.templateID, row: ref.row)) == true,
              let row = workout.row(ref), let plan = row.target, row.set == plan, plan.kind == "normal",
              let load = plan.weightKilograms, load > 0, let reps = plan.repetitions, (1...50).contains(reps),
              let last = workout.newestLogged, last.block == ref.block, let previous = workout.row(last),
              previous.set.kind == "normal",
              previous.set.weightKilograms == load, let achieved = previous.set.repetitions,
              let target = previous.target, target.kind == "normal", target.weightKilograms == load,
              let aim = target.repetitions, achieved >= aim else { return nil }

        if let id = workout.rookWagerID {
            guard let wager = workout.rookAgreement, wager.id == id, wager.state == .accepted,
                  wager.workoutID == workout.id.uuidString.lowercased(), wager.routineID == workout.routineID,
                  wager.expiresAt > now, wager.receipt == nil, let terms = wager.validTerms else { return nil }
            return .stake(terms.risk, until: wager.expiresAt)
        }
        if workout.rookGearLocked { return .gear }

        let instant = workout.endedAt(finishedAt: end)
        guard abs(figures.player.instant.timeIntervalSince(instant)) < 1,
              figures.player.bodyMassKilograms != nil, workout.unpriced?.isEmpty != false,
              let lift = figures.exercises.first(where: { $0.templateID == block.templateID }),
              lift.entryKind == .weighted, lift.rollingBest != nil, !lift.shares.isEmpty,
              let scorer = LiveWorkoutScorer(figures),
              let before = try? scorer.read(workout, at: instant, isFinishing: true),
              before.distanceXP == 0, !before.rows.values.contains(.waiting) else { return nil }
        var copy = workout
        copy.finishedAt = nil
        do { try copy.log(.repetitions(reps), at: instant) } catch { return nil }
        copy.finishedAt = instant
        guard let after = try? scorer.read(copy, at: instant, isFinishing: true),
              case .xp? = after.rows[row.id], !after.rows.values.contains(.waiting),
              let gain = Int(exactly: (after.total - before.total).rounded(.toNearestOrEven)), gain > 0 else { return nil }
        if let observedAt, observedAt >= workout.startedAt, (0...120).contains(now.timeIntervalSince(observedAt)),
           let wallet, crossesCoin(before: before.total, after: after.total, remainder: wallet.remainderUnits) {
            return .possibleCoin
        }
        return .possibleXP(gain)
    }

    static func crossesCoin(before: Double, after: Double, remainder: Int64) -> Bool {
        guard (0..<Kinetics.unitsPerCoin).contains(remainder),
              let first = try? Kinetics.forge(xp: before, bankedUnits: remainder),
              let next = try? Kinetics.forge(xp: after, bankedUnits: remainder) else { return false }
        return next.forged > first.forged
    }
}

extension RookVoice {
    /// Scoped to the same account as the rest of the notebook. Returning to
    /// Finish, including after resuming a draft, must not repeat the appeal.
    public mutating func claimFinishAside(for id: UUID) -> Bool {
        guard finishAsideID != id else { return false }
        finishAsideID = id
        return true
    }
}
