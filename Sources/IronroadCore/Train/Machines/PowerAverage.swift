import Foundation

/// A ride's watts over the seconds it was ridden, by which an indoor ride is
/// paid. Coasting is 0 watts and counts. A pause does not, and neither does the
/// time in which the machine said nothing.
public struct PowerAverage: Codable, Equatable, Sendable {
    private static let sampleSeconds = 10.0
    /// A machine tells its watts about once a second. After this long without
    /// a word nobody knows them.
    private static let longestHold = 3.0

    private struct Stretch: Codable, Equatable {
        var joules = 0.0, seconds = 0.0
    }

    private struct Moment: Codable, Equatable {
        let at: Date
        let watts: Double
    }

    private var startedAt: Date?
    /// What was ridden in each ten seconds since then.
    private var tens: [Stretch] = []
    /// The watts of the common standard, which hold until the next ones.
    private var moment: Moment?
    /// Concept2 sends only the average of the piece so far. This is as far as it had got.
    private var piece: Stretch?
    private var isByPiece = false

    public init() {}

    /// Takes every reading, also one with no watts in it.
    public mutating func take(_ reading: MachineReading, at now: Date, paused: Bool) {
        if let watts = reading.watts {
            isByPiece = false
            if let moment {
                let held = min(Self.longestHold, now.timeIntervalSince(moment.at))
                add(Stretch(joules: moment.watts * held, seconds: held), at: moment.at)
            }
            moment = paused ? nil : Moment(at: now, watts: max(0, watts))
        } else if tens.isEmpty && moment == nil || isByPiece, let average = reading.averageWatts, let seconds = reading.machineSeconds {
            isByPiece = true
            let new = Stretch(joules: average * seconds, seconds: seconds)
            // What stood on the monitor before may be the last person's.
            var old = piece ?? new
            // It began again.
            if seconds < old.seconds { old = Stretch() }
            guard piece == nil || seconds > old.seconds else { return }
            piece = new
            if !paused { add(Stretch(joules: new.joules - old.joules, seconds: new.seconds - old.seconds), at: now) }
        }
    }

    private mutating func add(_ stretch: Stretch, at when: Date) {
        guard stretch.seconds > 0 else { return }
        let start = startedAt ?? when
        startedAt = start
        let place = min(max(0, Int(when.timeIntervalSince(start) / Self.sampleSeconds)), ActivityTrackSubmission.maximumPoints - 1)
        while tens.count <= place { tens.append(Stretch()) }
        tens[place].joules += stretch.joules
        tens[place].seconds += stretch.seconds
    }

    /// Nil when nothing was measured. A bike with no meter may say 0 watts from
    /// start to end, and that is no measurement either.
    public var averageWatts: Double? { averageWatts(until: nil) }

    /// Up to the end of a ride that was left going, whose pedals have stood still since.
    func averageWatts(until end: Date?) -> Double? {
        let tens = tens.prefix(count(until: end))
        let joules = tens.reduce(0) { $0 + $1.joules }, seconds = tens.reduce(0) { $0 + $1.seconds }
        return joules > 0 && seconds > 0 ? joules / seconds : nil
    }

    mutating func cut(to end: Date) { tens = Array(tens.prefix(count(until: end))) }

    private func count(until end: Date?) -> Int {
        guard let end, let startedAt else { return tens.count }
        return min(tens.count, max(0, Int((end.timeIntervalSince(startedAt) / Self.sampleSeconds).rounded(.up))))
    }

    /// Ten seconds each, for Apple Health. None is longer than the workout, which ended at `end`.
    public func samples(to end: Date) -> [PowerSample] {
        guard let startedAt, let averageWatts else { return [] }
        return tens.enumerated().compactMap { index, ten in
            let start = startedAt.addingTimeInterval(Double(index) * Self.sampleSeconds)
            guard ten.seconds > 0, start < end else { return nil }
            // An average of a whole piece says nothing about any ten seconds of it.
            return PowerSample(start: start, end: min(end, start.addingTimeInterval(Self.sampleSeconds)), watts: isByPiece ? averageWatts : ten.joules / ten.seconds)
        }
    }
}
