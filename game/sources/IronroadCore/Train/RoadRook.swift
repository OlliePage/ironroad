/// A brief word at halfway and each change of lead. The gap belongs to Rook, never to the personal ghost.
public struct RoadRook: Sendable {
    let join: String
    let wrist: String
    let passed: String
    let fell: String

    public static func forFigure(_ figure: JourneyKit.Figure) -> Self? {
        switch figure {
        case .runner: .running
        case .walker: .walking
        case .bicycle: .cycling
        case .boat: nil
        }
    }

    public func speech(_ rival: RowRivalInstant, onWrist: Bool = false) -> String? {
        if rival.passedFor != nil, rival.gap > 0 { return passed }
        if rival.fellFor != nil, rival.gap < 0 { return fell }
        guard rival.joinedFor < RowRivalInstant.momentSeconds else { return nil }
        return onWrist ? wrist : join
    }

    public static func gap(_ metres: Double) -> String {
        let whole = metres.rounded()
        guard whole != 0 else { return "level" }
        let distance = DiaryFormat.count(abs(whole)) + " m"
        return distance + (whole < 0 ? " ahead" : " behind")
    }
}

extension RivalProfile {
    public var canMeetForCardio: Bool {
        settings.state == .active && meetingsThisWeek < effectiveLimit
    }

    /// The server reserves the visit. Only a reply for the same settings and week
    /// can supply a name and pace to an ordinary race or swimming target.
    public func confirmsCardioVisit(_ reply: RivalProfile) -> Bool {
        canMeetForCardio && reply.settings == settings && reply.weekStart == weekStart &&
        reply.meetingsThisWeek > 0 && reply.meetingsThisWeek <= reply.effectiveLimit &&
        reply.match == nil && reply.rowMeeting == nil
    }
}

extension RunBody {
    /// Step estimates and manually entered totals cannot establish a crossing.
    /// A machine must be paired to this workout, including when it is resumed.
    var measuresRoadRace: Bool {
        guard [.running, .walking, .cycling].contains(activity), typedMetres == nil else { return false }
        switch distanceSource {
        case .gps, .watch: return true
        case .machine: return machine != nil
        case .steps, .typed: return false
        }
    }
}

extension RowRivalResult {
    public var roadFinish: String { roadFinish(name: RowRivalInstant.name) }

    public func roadFinish(name: String) -> String {
        let margin = abs(gapSeconds)
        if margin < 0.05 { return "\(name) wins the tie" }
        let lead = youWon ? "You beat \(name)" : "\(name) won"
        if margin < 1 { return lead + " by under 1 s" }
        return lead + " by " + (margin < 60 ? "\(Int(margin.rounded())) s" : RaceWords.time(margin))
    }
}

/// A swim has no measured halfway crossing. Offer a target from the previous
/// swim's pace, never a race result. Recalculate when the entered distance changes.
public struct SwimChallenge: Equatable, Sendable {
    public let metres: Double
    public let elapsed: Double
    public let target: Double

    public init?(_ swim: RunBody, previous: RunHistoryItem?) {
        guard swim.activity == .swimming, swim.runID.uuid.15 < 64,
              let finish = swim.finishPressedAt, let distance = swim.typedMetres,
              (500...20_000).contains(distance),
              let previous, previous.startedAt < swim.clock.startedAt, previous.isIndoor == swim.isIndoor,
              (0.9...1.1).contains(previous.distanceMetres / distance) else { return nil }
        let pace = previous.raceSeconds * 1_000 / previous.distanceMetres
        let seconds = swim.clock.raceSeconds(at: finish)
        guard PaceUnit.per100Metres.range.contains(pace),
              PaceUnit.per100Metres.range.contains(seconds * 1_000 / distance) else { return nil }
        metres = distance
        elapsed = seconds.rounded()
        // Rook's usual five per cent speed advantage, over the entered distance.
        target = (pace * distance / 1_000 / 1.05).rounded()
    }

    public var comparison: String {
        let gap = abs(elapsed - target)
        guard gap > 0 else { return "On target" }
        let margin = gap < 60 ? "\(Int(gap)) s" : RaceWords.time(gap)
        return margin + (elapsed < target ? " under target" : " over target")
    }

    public var reply: String {
        if elapsed == target { return "Did you borrow my clock?" }
        if elapsed > target { return "I’ll save you a lane." }
        return target - elapsed == 1 ? "A second. Unbelievable." : "I’ll need a faster turn."
    }
}

/// An enabled medal's recorded finish time and its current lead on this road.
public struct RoadMedalTime: Identifiable, Sendable {
    public let id: Medal
    public let seconds: Double
    public let isMain: Bool
    public let gap: Double

    public static func rows(_ race: RaceState, at seconds: Double) -> [Self] {
        guard !race.isPaused, [.running, .walking, .cycling].contains(race.activity),
              let plan = race.plannedMetres, plan > 0, plan.isFinite, !race.medals.isEmpty else { return [] }
        let instant = race.instant(atRaceSeconds: seconds)
        guard instant.rival != nil else { return [] }
        // Medal offers can come from the nearest distance. Never put a time
        // from that other distance beside the clock for today's plan.
        return race.medals.compactMap { entry in
            let effort = entry.ghost
            guard case .past(let id) = effort.kind, !id.isEmpty, effort.runID == id,
                  effort.distanceMetres.rounded() == plan.rounded(),
                  effort.raceSeconds.isFinite, effort.raceSeconds > 0,
                  let runner = instant.ghosts.first(where: { $0.medal == entry.medal }),
                  !runner.isMain || race.race.ghost?.runID == id else { return nil }
            return Self(id: entry.medal, seconds: effort.raceSeconds, isMain: runner.isMain,
                        gap: runner.isMain ? instant.gap : instant.gap(to: runner))
        }
    }
}
