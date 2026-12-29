import Foundation

/// Ironroad's own five zones: the bands a heart rate is paid by, with
/// everything below the first counted in it.
public enum HeartZones {
    public static func zone(beats: Double, reference: CardioXP.HeartRateReference, constants: CardioXP.Constants) -> Int {
        guard let percent = try? CardioXP.intensityPercent(beatsPerMinute: beats, reference: reference, constants: constants) else { return 1 }
        return max(1, CardioXP.band(atIntensityPercent: percent, constants: constants))
    }

    /// Harder than at rest, by the rule below which a minute of exercise is paid nothing.
    public static func isAtWork(beats: Double, reference: CardioXP.HeartRateReference, constants: CardioXP.Constants) -> Bool {
        guard let percent = try? CardioXP.intensityPercent(beatsPerMinute: beats, reference: reference, constants: constants) else { return false }
        return CardioXP.band(atIntensityPercent: percent, constants: constants) > 0
    }
}

/// Time in each zone. Given every active second from START, the five always add
/// up to the clock: a gap counts in the zone before it, or in the first zone
/// when there was none.
public struct HeartZoneClock: Codable, Sendable, Equatable {
    public private(set) var seconds: [Double]
    private var last: Int?

    public init() { seconds = Array(repeating: 0, count: CardioXP.Constants.bandCount) }

    /// False in a run with no reading at all, which shows no zones.
    public var hasReadings: Bool { last != nil }

    /// `zone` is 1 to 5, or nil with no fresh reading.
    public mutating func add(_ duration: Double, zone: Int?) {
        if let zone, (1...seconds.count).contains(zone) { last = zone }
        guard duration > 0 else { return }
        seconds[(last ?? 1) - 1] += duration
    }

    /// What is over goes: first from the zone that the silence was counted in, and then from the easiest.
    mutating func cut(to duration: Double) {
        var over = seconds.reduce(0, +) - duration
        for zone in [(last ?? 1) - 1] + seconds.indices where over > 0 {
            let part = min(over, seconds[zone])
            seconds[zone] -= part
            over -= part
        }
    }
}
