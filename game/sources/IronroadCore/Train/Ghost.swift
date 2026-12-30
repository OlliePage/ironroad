import Foundation

public enum GhostKind: Codable, Sendable, Equatable {
    case lastTime, usual, best, past(id: String), setPace, justAhead
}

/// Somebody to race: an earlier run replayed as it was run, or a pace.
///
/// It lives in race time, which starts at START and never stops, for you or for
/// it (Ollie, 28 December 2026). Where the earlier runner paused or stood at a
/// crossing, it stands; when you pause, it runs on.
public struct Ghost: Codable, Sendable, Equatable {
    /// Where a ghost changed part way through was put down.
    public struct Join: Codable, Sendable, Equatable {
        public let atRaceSeconds: Double
        public let atMetres: Double

        public init(atRaceSeconds: Double, atMetres: Double) {
            self.atRaceSeconds = atRaceSeconds
            self.atMetres = atMetres
        }
    }

    public let kind: GhostKind
    public let name: String
    /// How far it had gone at every ten seconds, or every `stepSeconds`. Empty when
    /// nobody knows, and it then keeps to its average pace.
    public let track: [Double]
    /// Missing in every ghost whose track is a run's own, by tens of seconds.
    private let finerStep: Double?
    public var stepSeconds: Double { finerStep ?? Double(ActivityTrackSubmission.stepSeconds) }
    /// Its whole run, which gives the average.
    public let raceSeconds: Double
    public let distanceMetres: Double
    /// How far in front of you a changed ghost starts, and "Just ahead" stays.
    public let headStartMetres: Double
    public var joined: Join?
    /// The past run it replays, as `RunHistoryItem.id`. Nil for a pace.
    public let runID: String?
    /// The medal that run holds, which its name wears, switched on or not. Missing in a run that an older app began.
    public var medal: Medal?

    public init(kind: GhostKind, name: String, track: [Double] = [], stepSeconds: Double? = nil, raceSeconds: Double, distanceMetres: Double,
                headStartMetres: Double, joined: Join? = nil, runID: String? = nil) {
        self.kind = kind
        self.name = name
        self.track = track
        finerStep = stepSeconds
        self.raceSeconds = raceSeconds
        self.distanceMetres = distanceMetres
        self.headStartMetres = headStartMetres
        self.joined = joined
        self.runID = runID
    }

    public var secondsPerKilometre: Double { raceSeconds / distanceMetres * 1_000 }

    /// Where it is, on the same scale as your own metres.
    public func metres(atRaceSeconds seconds: Double, you: Double) -> Double {
        if kind == .justAhead { return you + headStartMetres }
        guard let joined else { return own(at: seconds) }
        return joined.atMetres + own(at: seconds) - own(at: joined.atRaceSeconds)
    }

    /// When it had gone this far, the first time that it was there. On the same two scales as `metres`.
    public func raceSeconds(atMetres metres: Double) -> Double {
        guard let joined else { return ownSeconds(at: metres) }
        return ownSeconds(at: metres - joined.atMetres + own(at: joined.atRaceSeconds))
    }

    /// Whether it is drawn standing. Slower than half a metre a second is not a
    /// walk; the distance filter counts nothing under it either.
    public func isStanding(atRaceSeconds seconds: Double) -> Bool {
        guard kind != .justAhead, seconds < raceSeconds, let stretch = stretch(at: seconds) else { return false }
        return stretch.to.metres - stretch.from.metres < 0.5 * (stretch.to.seconds - stretch.from.seconds)
    }

    private typealias Point = (seconds: Double, metres: Double)

    /// Its own run, from its own START.
    private func own(at seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        guard seconds < raceSeconds, let (from, to) = stretch(at: seconds) else {
            // Even pace, or past the end of a run shorter than yours.
            return seconds * distanceMetres / raceSeconds
        }
        return from.metres + (to.metres - from.metres) * (seconds - from.seconds) / (to.seconds - from.seconds)
    }

    private func ownSeconds(at metres: Double) -> Double {
        guard metres > 0, distanceMetres > 0 else { return 0 }
        let even = metres * raceSeconds / distanceMetres, step = stepSeconds
        guard metres < distanceMetres, raceSeconds > 0 else { return even }
        for index in 0...track.count {
            guard let (from, to) = stretch(at: Double(index) * step) else { return even }
            // The first stretch that gets there. One it stood through never does.
            if to.metres >= metres { return from.seconds + (to.seconds - from.seconds) * (metres - from.metres) / max(to.metres - from.metres, 0.001) }
        }
        return even
    }

    /// The step this moment falls in, ten seconds or finer. The last stretch ends at the end of
    /// the run, however many seconds that leaves it.
    private func stretch(at seconds: Double) -> (from: Point, to: Point)? {
        let step = stepSeconds
        let count = min(track.count, max(0, Int((raceSeconds / step).rounded(.up)) - 1))
        guard !track.isEmpty, raceSeconds > 0 else { return nil }
        func point(_ index: Int) -> Point {
            if index == 0 { return (0, 0) }
            return index > count ? (raceSeconds, distanceMetres) : (Double(index) * step, min(track[index - 1], distanceMetres))
        }
        let index = min(Int(max(0, seconds) / step), count)
        return (point(index), point(index + 1))
    }
}

extension Ghost {
    /// A track for a run another app recorded, from the distances Apple Health
    /// keeps for it: metres covered between two moments, in any order. Empty
    /// when they do not account for the run, so that it keeps to an even pace
    /// and never races on half a story.
    public static func track(from samples: [(start: Date, end: Date, metres: Double)], startedAt: Date, raceSeconds: Double,
                             distanceMetres: Double) -> [Double] {
        let step = Double(ActivityTrackSubmission.stepSeconds)
        let real = samples.filter { $0.metres.isFinite && $0.metres > 0 && $0.end >= $0.start }
        let total = real.reduce(0) { $0 + $1.metres }
        guard raceSeconds >= step, distanceMetres > 0, abs(total - distanceMetres) <= 0.05 * distanceMetres,
              // A long sample is only an average. A few, such as a slow stretch, do no harm.
              real.filter({ $0.end.timeIntervalSince($0.start) > 120 }).reduce(0, { $0 + $1.metres }) <= 0.1 * total
        else { return [] }
        // Each sample is spread evenly over the ten seconds it touches.
        var covered = Array(repeating: 0.0, count: Int(raceSeconds / step))
        for sample in real {
            let from = sample.start.timeIntervalSince(startedAt), to = sample.end.timeIntervalSince(startedAt)
            for index in covered.indices {
                let opens = Double(index) * step, closes = opens + step
                if to > from {
                    covered[index] += sample.metres * max(0, min(to, closes) - max(from, opens)) / (to - from)
                } else if from >= opens, from < closes {
                    covered[index] += sample.metres
                }
            }
        }
        var gone = 0.0
        return covered.map { gone += $0; return min(gone * distanceMetres / total, distanceMetres) }
    }
}
