import Foundation

/// A second boat, separate from every ghost and medal. A positive gap is your lead.
public struct RowRivalInstant: Codable, Sendable, Equatable {
    public static let name = "Rook"
    public static let momentSeconds = 4.0
    public let metres: Double
    public let gap: Double
    public let metresPerSecond: Double
    public let joinedFor: Double
    public let passedFor: Double?
    public let fellFor: Double?
    public let isStanding: Bool

    public init(metres: Double, gap: Double, metresPerSecond: Double, joinedFor: Double, passedFor: Double? = nil,
                fellFor: Double? = nil, isStanding: Bool = false) {
        self.metres = metres
        self.gap = gap
        self.metresPerSecond = metresPerSecond
        self.joinedFor = joinedFor
        self.passedFor = passedFor.flatMap { (0..<Self.momentSeconds).contains($0) ? $0 : nil }
        self.fellFor = fellFor.flatMap { (0..<Self.momentSeconds).contains($0) ? $0 : nil }
        self.isStanding = isStanding
    }

    // Space for all four level marks in the Watch's 1 KB message.
    private enum CodingKeys: String, CodingKey {
        case metres = "m", gap = "g", metresPerSecond = "s", joinedFor = "j", passedFor = "p", fellFor = "f", isStanding = "e"
    }
}

/// Both times are measured from START, including pauses. The ghost's tie rule applies here too.
public struct RowRivalResult: Codable, Sendable, Equatable {
    public let yourSeconds: Double
    public let rivalSeconds: Double
    public var gapSeconds: Double { rivalSeconds - yourSeconds }
    public var youWon: Bool { gapSeconds >= 0.05 }
    /// Eligibility only. A real find still has to be awarded when this workout is saved.
    public var canRoll: Bool { youWon }

    public init(yourSeconds: Double, rivalSeconds: Double) {
        self.yourSeconds = yourSeconds
        self.rivalSeconds = rivalSeconds
    }
}

/// Stored in the run when the two boats first meet. Neither a reload, a pause nor a change of ghost
/// gets a new draw or changes the pace. Both crossings are interpolated between machine readings.
struct RowRival: Codable, Sendable, Equatable {
    let line: Double
    let joined: Double
    let speed: Double
    private var lead = GhostGap()
    private var passedAt: Double?
    private var fellAt: Double?
    private(set) var result: RowRivalResult?

    private var finish: Double { joined + line / 2 / speed }
    private func metres(at seconds: Double) -> Double { min(line, line / 2 + (seconds - joined) * speed) }

    /// One in four fresh UUIDs. The same run takes the same branch on every device.
    static func invited(_ runID: UUID) -> Bool { runID.uuid.15 < 64 }

    init?(runID: UUID, line: Double, joined: Double, active: Double, ghost: Ghost?, factor: Double? = nil,
          meeting: RivalRowMeeting? = nil, pace: PaceUnit = .per500Metres) {
        guard factor != nil || Self.invited(runID), line.isFinite, line >= 500, joined > 0, active > 0,
              let ghost, ghost.runID != nil, (0.9...1.1).contains(ghost.distanceMetres / line),
              pace.range.contains(ghost.secondsPerKilometre) else { return nil }
        switch ghost.kind {
        case .lastTime, .best, .past: break
        case .setPace, .justAhead, .usual: return nil
        }
        self.line = line
        self.joined = joined
        // The requested track may still have been loading at START. Use the server's frozen
        // average for a bound row and cap it by this row's active first half on both devices.
        if let meeting {
            guard meeting.runID == runID, meeting.line == line, meeting.ghostID == ghost.runID,
                  meeting.factor == factor, Self.invited(runID) else { return nil }
        }
        speed = min(meeting?.ghostSpeed ?? ghost.distanceMetres / ghost.raceSeconds, line / 2 / active) * (factor ?? 1.05)
    }

    mutating func reach(_ you: Double, seconds: Double, crossing: Double?) {
        guard result == nil else { return }
        let before = lead.isInFront
        let at = crossing ?? seconds
        _ = lead.update(gap: min(you, line) - metres(at: at), raceSeconds: at)
        if let before, let now = lead.isInFront, before != now {
            let last = passedAt ?? fellAt
            if last.map({ at - $0 >= RaceState.secondsBetweenTurns }) ?? true {
                (passedAt, fellAt) = now ? (at, nil) : (nil, at)
            }
        }
        if let crossing { result = .init(yourSeconds: crossing, rivalSeconds: finish) }
    }

    func instant(at seconds: Double, pausedAt: Double?) -> RowRivalInstant? {
        guard seconds >= joined else { return nil }
        let gap = pausedAt.map { $0 - metres(at: seconds) } ?? lead.gap
        return RowRivalInstant(metres: metres(at: seconds), gap: gap, metresPerSecond: speed, joinedFor: seconds - joined,
                               passedFor: passedAt.map { seconds - $0 }, fellFor: fellAt.map { seconds - $0 }, isStanding: seconds >= finish)
    }
}

extension RunBody {
    /// Do not spend a weekly visit on a pace setter, a step estimate or a target
    /// too different from the previous effort. The first valid reading confirms the source.
    public var canInviteRaceRival: Bool {
        guard RowRival.invited(runID), typedMetres == nil, finishPressedAt == nil, unclaimed == nil,
              let line = plannedMetres, (500...LoggedWorkoutLimits.metres).contains(line),
              let metres, metres > 0, metres < line / 2, !clock.isPaused,
              let race, race.activity == activity, race.plannedMetres == line, race.rival == nil,
              race.rivalFactor == nil, let ghost = race.race.first, ghost.runID != nil,
              (0.9...1.1).contains(ghost.distanceMetres / line),
              JourneyKit.kit(for: activity).pace.range.contains(ghost.secondsPerKilometre) else { return false }
        switch ghost.kind {
        case .lastTime, .best, .past: break
        case .setPace, .justAhead, .usual: return false
        }
        return activity == .rowing ? isIndoor && distanceSource == .machine : measuresRoadRace
    }

    /// Only a personal activity can name a recorded machine track. Recheck the
    /// original ghost when the answer arrives, even if another one is now visible.
    private var rowChallenge: (ghostID: String, line: Double)? {
        guard activity == .rowing, canInviteRaceRival, let line = plannedMetres, let race,
              race.rowMeeting == nil, let ghost = race.race.first, let id = ghost.runID,
              ActivityAwards.isActivityAwardID(id) else { return nil }
        switch ghost.kind {
        case .lastTime, .best: break
        case .past(let picked) where picked == id: break
        default: return nil
        }
        return (id, line)
    }

    public func rowRivalRequest(_ profile: RivalProfile) -> RivalMeetingRequest? {
        guard profile.rowReturnsEnabled == true, profile.settings.state == .active,
              profile.meetingsThisWeek < profile.effectiveLimit, let rowChallenge else { return nil }
        return .init(workoutID: runID, revision: profile.settings.revision, weekStart: profile.weekStart,
                     rowGhostID: rowChallenge.ghostID, rowMetres: rowChallenge.line)
    }

    public mutating func acceptRowRival(_ reply: RivalProfile, for request: RivalMeetingRequest) -> Bool {
        guard let rowChallenge, request.workoutID == runID, request.rowGhostID == rowChallenge.ghostID,
              request.rowMetres == rowChallenge.line, request.routineID == nil,
              reply.rowReturnsEnabled == true, reply.settings.state == .active, reply.settings.revision == request.revision,
              reply.weekStart == request.weekStart, let meeting = reply.rowMeeting, meeting.runID == runID,
              meeting.ghostID == rowChallenge.ghostID, meeting.line == rowChallenge.line,
              (0.89...1.18).contains(meeting.factor), PaceUnit.per500Metres.range.contains(1_000 / meeting.ghostSpeed)
        else { return false }
        race?.bind(meeting, name: reply.settings.name, season: reply.season)
        return true
    }

    /// Lets the server check the original visit against the saved track. A
    /// local finish alone says nothing about a reward.
    public var winningRowMeetingID: UUID? {
        guard let end = finishPressedAt, let meeting = race?.rowMeeting, meeting.runID == runID,
              activity == .rowing, isIndoor, distanceSource == .machine, unclaimed == nil,
              plannedMetres == meeting.line, race?.race.first?.runID == meeting.ghostID,
              let metres, metres >= meeting.line, !track.isEmpty, rivalResult(at: end)?.youWon == true else { return nil }
        return meeting.meetingID
    }

    mutating func advanceRival(from: Double, at earlier: Double, to: Double, at seconds: Double, active: Double) {
        guard let line = plannedMetres, !clock.isPaused, to >= line / 2 else { return }
        if activity == .rowing {
            guard distanceSource == .machine, race?.allowsRowRival == true else { return }
        } else {
            guard measuresRoadRace, race?.activity == activity,
                  requiresRivalMeeting != true || race?.rivalFactor != nil else { return }
        }
        func crossed(_ mark: Double) -> Double {
            earlier + (seconds - earlier) * (mark - from) / (to - from)
        }
        if from < line / 2, to < line, race?.rival == nil {
            let joined = crossed(line / 2)
            // The race clock never stops. A rest before halfway should not slow Rook down.
            let rival = RowRival(runID: runID, line: line, joined: joined, active: active - (seconds - joined),
                                 ghost: race?.race.first, factor: race?.rivalFactor, meeting: race?.rowMeeting,
                                 pace: JourneyKit.kit(for: activity).pace)
            race?.rival = rival
        }
        let crossing = from < line && to >= line ? crossed(line) : nil
        race?.rival?.reach(to, seconds: seconds, crossing: crossing)
    }

    /// A short or manually entered row has no rival result. Finishing late cannot overturn a win.
    public func rivalResult(at now: Date) -> RowRivalResult? {
        guard typedMetres == nil, let result = race?.rival?.result,
              clock.raceSeconds(at: end(at: now)) >= result.yourSeconds else { return nil }
        return result
    }
}
