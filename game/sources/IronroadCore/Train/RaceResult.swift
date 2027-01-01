import Foundation

/// How a race against one ghost ended. It is hard on purpose: a tie is the
/// ghost's, and so is a race that you left before its end, for the ghost runs on
/// (Ollie, 29 December 2026: "your ghost can beat you").
public struct RaceResult: Codable, Sendable, Equatable {
    /// You stopped before the distance or the time that was set.
    public struct Stop: Codable, Sendable, Equatable {
        public let metres: Double
        public let activeSeconds: Double
        public let target: WorkoutTarget
        /// How much of it you did, from 0 to 1.
        public let share: Double
    }

    /// Somebody else was put down beside you on the way, so it is not the race that you began, and no win.
    public enum Change: Codable, Sendable, Equatable {
        /// The same runner at another pace. Seconds a kilometre, and more than nothing is slower.
        case pace(from: Double, to: Double)
        case other
    }

    /// Of a race by heart rate alone (`HeartRace`). Its metres are the picture's, and are told to nobody.
    public struct Heart: Codable, Sendable, Equatable {
        /// So far in front is a win, and less is a tie.
        public let needsSeconds: Double
        /// Beats a minute, over the whole of each ride.
        public let yourBeats: Double
        public let itsBeats: Double

        public init(needsSeconds: Double, yourBeats: Double, itsBeats: Double) {
            self.needsSeconds = needsSeconds
            self.yourBeats = yourBeats
            self.itsBeats = itsBeats
        }
    }

    public let ghost: Ghost
    /// The ghost's time less yours, so above nothing you were there first.
    public let gapSeconds: Double
    /// You less the ghost, as everywhere: below nothing it was in front of you.
    public let gapMetres: Double
    /// How long you raced.
    public let raceSeconds: Double
    public let stop: Stop?
    public let change: Change?
    /// Nil where the race was by how far.
    public let heart: Heart?

    public init(ghost: Ghost, gapSeconds: Double, gapMetres: Double, raceSeconds: Double, stop: Stop? = nil, change: Change? = nil, heart: Heart? = nil) {
        self.ghost = ghost
        self.gapSeconds = gapSeconds
        self.gapMetres = gapMetres
        self.raceSeconds = raceSeconds
        self.stop = stop
        self.change = change
        self.heart = heart
    }

    /// Of the race's time, from where the party is as wild as it gets.
    private static let wildest = 0.1

    /// As with the medals: to beat somebody, be faster.
    public var ghostWon: Bool { stop != nil || gapSeconds < wins }
    /// Too close to say, and so the ghost's.
    public var isTie: Bool { stop == nil && abs(gapSeconds) < wins }
    private var wins: Double { heart?.needsSeconds ?? 0.05 }
    /// Only a race run to its end against the ghost you set off with.
    public var counts: Bool { change == nil }
    /// As it stands in the score.
    public var wonBy: RaceWinner { !counts ? .nobody : ghostWon ? .ghost : .you }
    /// How much of the race's time was between you.
    public var share: Double { raceSeconds > 0 ? abs(gapSeconds) / raceSeconds : 0 }

    /// How wild its party is, from 0 to 1. The bigger the gap, or the more of it you left undone, the bigger.
    public var joy: Double {
        min(1, 0.25 + 0.75 * max(min(share / Self.wildest, 1), 1 - (stop?.share ?? 1)))
    }
}

extension RunBody {
    /// How it ended against everybody who ran along: whoever you ran with first,
    /// and then the medals, gold first. Empty with nobody on the road, and with
    /// whoever stays just ahead, who goes at your own pace and cannot be beaten.
    public func raceResults(at now: Date) -> [RaceResult] {
        guard let race, race.isMeasured, let you = distance, you > 0 else { return [] }
        let end = end(at: now), all = clock.raceSeconds(at: end), active = clock.activeSeconds(at: end)
        guard all > 0 else { return [] }
        let stop = stop(metres: you, activeSeconds: active)
        // Past the line you may have walked home, and the race was over by then.
        let line = stop == nil ? plannedMetres.map { min($0, you) } : nil
        let mine = line.map { ownRaceSeconds(at: $0, of: you, in: all) } ?? all

        func result(_ ghost: Ghost, change: RaceResult.Change?) -> RaceResult {
            let metres = line ?? you, its = ghost.raceSeconds(atMetres: metres), gap = its - mine
            let apart = gap < 0 && line != nil ? ownMetres(at: its, of: you, in: all) - metres : metres - ghost.metres(atRaceSeconds: mine, you: metres)
            return RaceResult(ghost: ghost, gapSeconds: gap, gapMetres: apart, raceSeconds: mine, stop: stop, change: change)
        }

        var results: [RaceResult] = [], withYou: String?
        if var main = race.race.used, main.kind != .justAhead {
            withYou = main.runID
            main.medal = main.medal ?? race.medalWithYou
            results.append(result(main, change: change(to: main, from: race.race.first)))
        }
        for medal in race.medals where withYou == nil || medal.ghost.runID != withYou {
            var ghost = medal.ghost
            ghost.medal = medal.medal
            results.append(result(ghost, change: nil))
        }
        return results
    }

    /// Who won, as it is kept with the run and counted in the score.
    public func raceWinner(at now: Date) -> RaceWinner { raceResults(at: now).first?.wonBy ?? .nobody }

    private func stop(metres: Double, activeSeconds: Double) -> RaceResult.Stop? {
        let share: Double
        switch target {
        // What a clock and a satellite round off is nobody's stop.
        case .metres(let planned): share = metres + 0.5 >= planned ? 1 : metres / planned
        case .seconds(let planned): share = activeSeconds + 0.5 >= planned ? 1 : activeSeconds / planned
        case .none: share = 1
        }
        return share < 1 ? RaceResult.Stop(metres: metres, activeSeconds: activeSeconds, target: target, share: share) : nil
    }

    private func change(to ghost: Ghost, from first: Ghost?) -> RaceResult.Change? {
        // One that went back to its own place never stopped running.
        guard ghost.joined != nil else { return nil }
        guard let first, first.kind != .justAhead, ghost.kind == .setPace else { return .other }
        return .pace(from: first.secondsPerKilometre, to: ghost.secondsPerKilometre)
    }

    /// The moments that are known of your own race: every ten seconds, and the end. A distance that was typed has only its end.
    private func ownPoints(_ you: Double, _ all: Double) -> [(seconds: Double, metres: Double)] {
        let step = Double(ActivityTrackSubmission.stepSeconds)
        var points: [(seconds: Double, metres: Double)] = [(seconds: 0, metres: 0)]
        for (index, metres) in track.enumerated() where typedMetres == nil && Double(index + 1) * step < all {
            points.append((seconds: Double(index + 1) * step, metres: min(metres, you)))
        }
        points.append((seconds: all, metres: you))
        return points
    }

    private func ownRaceSeconds(at metres: Double, of you: Double, in all: Double) -> Double {
        let points = ownPoints(you, all)
        for (from, to) in zip(points, points.dropFirst()) where to.metres >= metres {
            return from.seconds + (to.seconds - from.seconds) * max(0, metres - from.metres) / max(to.metres - from.metres, 0.001)
        }
        return all
    }

    private func ownMetres(at seconds: Double, of you: Double, in all: Double) -> Double {
        let points = ownPoints(you, all)
        for (from, to) in zip(points, points.dropFirst()) where to.seconds >= seconds {
            return from.metres + (to.metres - from.metres) * max(0, seconds - from.seconds) / max(to.seconds - from.seconds, 0.001)
        }
        return you
    }
}

/// Who won a run that ended on this device, kept until the server's list of runs says it (`RunHistoryItem.wonBy`).
public struct RacedRun: Codable, Sendable, Equatable {
    public let startedAt: Date
    /// Nil where it was no race: with nobody, or against a ghost that was changed on the way.
    public let ghostWon: Bool?
    /// Those indoors have a score of their own, as they have ghosts of their own.
    public let isIndoor: Bool

    public init(startedAt: Date, isIndoor: Bool = false, wonBy: RaceWinner) {
        self.init(startedAt: startedAt, isIndoor: isIndoor, ghostWon: wonBy == .nobody ? nil : wonBy == .ghost)
    }

    public init(startedAt: Date, isIndoor: Bool = false, ghostWon: Bool?) {
        self.startedAt = startedAt
        self.isIndoor = isIndoor
        self.ghostWon = ghostWon
    }

    public var wonBy: RaceWinner { ghostWon.map { $0 ? .ghost : .you } ?? .nobody }

    public func isOf(_ date: Date) -> Bool { abs(startedAt.timeIntervalSince(date)) < 1 }
}

/// How often each of you has won, at one exercise. "Ghost 3, you 1".
public struct GhostScore: Codable, Sendable, Equatable {
    public var ghost: Int
    public var you: Int

    public init(ghost: Int = 0, you: Int = 0) {
        self.ghost = ghost
        self.you = you
    }

    mutating func add(_ winner: RaceWinner) {
        switch winner {
        case .ghost: ghost += 1
        case .you: you += 1
        case .nobody: break
        }
    }

    /// Worked out from the server's list of runs, the newest first, so that it
    /// is the same on every device. `raced` is only what the server has not said yet.
    /// A run of which nobody knows who won was made in Ironroad before that was
    /// kept. It was against the one before it, as every race is until somebody
    /// else is chosen, and the quicker of the two won.
    public init(_ history: [RunHistoryItem], raced: [RacedRun], before start: Date) {
        self.init()
        let runs = history.filter { $0.startedAt < start.addingTimeInterval(-1) }
        for (index, run) in runs.enumerated() {
            if let winner = run.wonBy ?? raced.first(where: { $0.isOf(run.startedAt) })?.wonBy {
                add(winner)
            } else if run.hasTrack, index + 1 < runs.count {
                add(run.secondsPerKilometre >= runs[index + 1].secondsPerKilometre ? .ghost : .you)
            }
        }
        // Those that the server has not sent back yet.
        for kept in raced where kept.startedAt < start.addingTimeInterval(-1) && !runs.contains(where: { kept.isOf($0.startedAt) }) { add(kept.wonBy) }
    }
}

/// The end of a race as it is told: whose moment it is, who else was on the road, and the score.
public struct RaceEnd: Sendable, Equatable {
    public enum Moment: Sendable, Equatable {
        case ghostWins
        /// You beat a ghost that has beaten you before. That is as loud as its own win.
        case youWin
        /// You were in front of a ghost that you had changed. Nobody has won.
        case noWin
    }

    /// Whose page it is.
    public let result: RaceResult
    /// Everybody else who ran along.
    public let others: [RaceResult]
    /// With this race in it.
    public let score: GhostScore
    /// Nil for an ordinary win, which has a line and no page.
    public let moment: Moment?
    /// It is your ghost's page, and not that of a medal that ran along beside it.
    public let isMain: Bool

    /// `before` is the score as it was. Nil with nobody raced.
    public init?(_ results: [RaceResult], before: GhostScore) {
        guard let rival = results.first else { return nil }
        var score = before
        score.add(rival.wonBy)
        self.score = score
        let own: Moment? = rival.ghostWon ? .ghostWins : !rival.counts ? .noWin : before.ghost > 0 ? .youWin : nil
        // Your ghost is beaten, and a medal was still quicker than you. The first home has the page.
        let home = results.dropFirst().filter(\.ghostWon).min { $0.gapSeconds < $1.gapSeconds }
        if own == nil, let home {
            (result, moment, isMain) = (home, .ghostWins, false)
            others = results.filter { $0 != home }
        } else {
            (result, moment, isMain) = (rival, own, true)
            others = Array(results.dropFirst())
        }
    }
}

/// The next race, against the same ghost and as far. It waits until it is run.
public struct Rematch: Codable, Sendable, Equatable {
    public let kind: WorkoutRecordingKind
    public let target: WorkoutTarget
    /// The run it replays. Nil for a pace.
    public let runID: String?
    /// Seconds a kilometre, for a pace that was set. Nil with a run, and for your usual.
    public let pace: Double?

    /// A ghost that was changed on the way is raced as it was at START.
    public init(_ run: RunBody, against result: RaceResult) {
        let ghost = result.counts ? result.ghost : run.race?.race.first ?? result.ghost
        kind = run.kind
        target = run.target
        runID = ghost.runID
        pace = ghost.runID == nil && ghost.kind == .setPace ? ghost.secondsPerKilometre : nil
    }
}
