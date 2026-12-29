import Foundation

/// When pictures were drawn. Only those somebody could see count: the road is
/// dark for a moment in the middle of a long walk.
struct WorldRunFrames: Sendable, Equatable {
    /// Seconds from each picture seen to the next.
    private(set) var gaps: [Double] = []
    /// Seconds in the dark between two that were seen.
    private(set) var darks: [Double] = []
    private var last: Double?
    private var wentDark: Double?

    mutating func drawn(at now: Double, isSeen: Bool) {
        guard isSeen else {
            if let last { wentDark = last }
            last = nil
            return
        }
        if let last { gaps.append(now - last) }
        if let wentDark { darks.append(now - wentDark) }
        (last, wentDark) = (now, nil)
    }

    /// Nothing between the last picture and the next is to count.
    mutating func pause() { (last, wentDark) = (nil, nil) }
}

/// How evenly the pictures came.
struct WorldRunPace: Codable, Sendable, Equatable {
    let pictures: Int
    let seconds: Double
    let medianMS: Double
    /// One picture in a hundred took longer than this.
    let worstPercentMS: Double
    let longestMS: Double
    /// Pictures that should have come and did not.
    let dropped: Int
    let droppedPercent: Double
    /// Apple's measure of a hitch: milliseconds late for each second of motion.
    let lateMSPerSecond: Double

    /// Nil without a picture. Lateness is measured from sixty pictures a
    /// second, or from thirty where that is what the phone has settled on;
    /// whether thirty is allowed is for the median's own limit to say.
    init?(gaps: [Double]) {
        guard !gaps.isEmpty else { return nil }
        let sorted = gaps.sorted()
        let median = sorted[sorted.count / 2]
        let aim = median > 0.025 ? 1.0 / 30 : 1.0 / 60
        // Less than half a picture late is the clock's own unsteadiness.
        let late = gaps.filter { $0 > aim * 1.5 }
        let dropped = late.reduce(0) { $0 + max(1, Int(($1 / aim).rounded()) - 1) }
        seconds = gaps.reduce(0, +)
        pictures = gaps.count
        medianMS = Self.tidy(median * 1_000)
        worstPercentMS = Self.tidy(sorted[Int((Double(sorted.count) * 0.99).rounded(.up)) - 1] * 1_000)
        longestMS = Self.tidy(sorted[sorted.count - 1] * 1_000)
        self.dropped = dropped
        droppedPercent = Self.tidy(Double(dropped) / Double(gaps.count + dropped) * 100)
        lateMSPerSecond = Self.tidy(late.reduce(0) { $0 + $1 - aim } / seconds * 1_000)
    }

    /// Two places are more than any of this can be trusted to.
    static func tidy(_ value: Double) -> Double { (value * 100).rounded() / 100 }
}
