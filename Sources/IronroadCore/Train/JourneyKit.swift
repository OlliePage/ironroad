import Foundation

/// How a pace is told and stepped.
public enum PaceUnit: Sendable, Equatable {
    case perKilometre, per500Metres, per100Metres
    /// A ride is told by its speed.
    case kilometresPerHour

    public static let step = 5.0
    /// Seconds a kilometre, from the quickest pace that can be set to the slowest.
    public static let limits = 150.0...900.0

    /// Seconds a kilometre to one press. A row goes by whole seconds for 500 m.
    /// Nobody races a ghost of a ride or a swim yet.
    private var press: Double { self == .per500Metres ? 2 : Self.step }
    private var range: ClosedRange<Double> { self == .per500Metres ? 150...600 : Self.limits }

    /// To the next multiple of five seconds, as the boards press: 5:38 goes to 5:35 and then 5:30, or to 5:45.
    public func stepped(_ seconds: Double, isFaster: Bool) -> Double {
        let next = ((seconds / press).rounded() + (isFaster ? -1 : 1)) * press
        return min(max(next, range.lowerBound), range.upperBound)
    }

    /// The same, stopping on the way at `own`: the pace of the ghost you were running with, which the Watch's crown must be able to go back to.
    public func stepped(_ seconds: Double, isFaster: Bool, stoppingAt own: Double?) -> Double {
        let next = stepped(seconds, isFaster: isFaster)
        guard let own = own?.rounded(), range.contains(own), min(seconds.rounded(), next) < own, own < max(seconds.rounded(), next) else { return next }
        return own
    }

    public func metresPerSecond(_ seconds: Double) -> Double { 1_000 / seconds }

    /// "5:30", or "28.4", from seconds a kilometre in every unit.
    public func figure(_ seconds: Double) -> String {
        switch self {
        case .perKilometre: DiaryFormat.clock(seconds: seconds.rounded())
        case .per500Metres: DiaryFormat.clock(seconds: (seconds / 2).rounded())
        case .per100Metres: DiaryFormat.clock(seconds: (seconds / 10).rounded())
        case .kilometresPerHour: DiaryFormat.trimmed(3_600 / seconds, maximumDecimals: 1)
        }
    }
    public var unit: String {
        switch self {
        case .perKilometre: "/km"
        case .per500Metres: "/500 m"
        case .per100Metres: "/100 m"
        case .kilometresPerHour: "km/h"
        }
    }
    /// "5:30 /km", "2:17 /500 m" or "28.4 km/h".
    public func words(_ seconds: Double) -> String { figure(seconds) + " " + unit }
}

/// What differs between the kinds of outing that can be raced.
public struct JourneyKit: Sendable, Equatable {
    public enum Figure: Sendable {
        case runner, boat

        /// Its own picture, in art pixels.
        public var size: (width: Double, height: Double) { self == .runner ? (72, 56) : (120, 64) }
    }

    public enum Ground: Sendable {
        case road, river

        /// Its own picture, and how far up from the foot of the scene it starts.
        public var height: Double { self == .road ? 66 : 80 }
        public var top: Double { self == .road ? 63 : 80 }
        /// Where a level's stone stands: in the grass, or on the far bank.
        public var stoneFoot: Double { self == .road ? 31 : 60 }
    }

    public let figure: Figure
    public let ground: Ground
    public let pace: PaceUnit
    /// In one cycle, which is two steps or one stroke.
    public let drawings: Int
    public let metresPerCycle: Double
    public let splitMetres: Double
    /// How far in front of you a changed ghost starts.
    public let headStartMetres: Double
    /// Metres a second, for whoever has no history and for a road with no distance to go by.
    public let usualSpeed: Double

    private static func onFoot(usualSpeed: Double) -> JourneyKit {
        JourneyKit(figure: .runner, ground: .road, pace: .perKilometre, drawings: 12, metresPerCycle: 2.2, splitMetres: 1_000,
                   headStartMetres: 9, usualSpeed: usualSpeed)
    }

    public static let running = onFoot(usualSpeed: 1_000 / 360)
    public static let walking = onFoot(usualSpeed: 1_000 / 642)
    /// 2:30 for 500 m.
    public static let rowing = JourneyKit(figure: .boat, ground: .river, pace: .per500Metres, drawings: 4, metresPerCycle: 8.5,
                                          splitMetres: 1_000, headStartMetres: 20, usualSpeed: 500 / 150)
    /// Neither a ride nor a swim is drawn on its way. Of these only the speed is used.
    public static let cycling = JourneyKit(figure: .runner, ground: .road, pace: .kilometresPerHour, drawings: 12, metresPerCycle: 2.2,
                                           splitMetres: 1_000, headStartMetres: 9, usualSpeed: 20 / 3.6)
    public static let swimming = JourneyKit(figure: .runner, ground: .road, pace: .per100Metres, drawings: 12, metresPerCycle: 2.2,
                                            splitMetres: 1_000, headStartMetres: 9, usualSpeed: 100 / 150)

    public init(figure: Figure, ground: Ground, pace: PaceUnit, drawings: Int, metresPerCycle: Double, splitMetres: Double,
                headStartMetres: Double, usualSpeed: Double) {
        self.figure = figure
        self.ground = ground
        self.pace = pace
        self.drawings = drawings
        self.metresPerCycle = metresPerCycle
        self.splitMetres = splitMetres
        self.headStartMetres = headStartMetres
        self.usualSpeed = usualSpeed
    }

    public static func kit(for activity: ActivityType) -> JourneyKit {
        switch activity {
        case .walking: .walking
        case .rowing: .rowing
        case .cycling: .cycling
        case .swimming: .swimming
        default: .running
        }
    }

    /// Which drawing shows after so many strides or strokes.
    public func drawing(_ cycles: Double) -> Int {
        // A hair more, or 2.2 m lands just short of a whole stride.
        let part = (cycles * Double(drawings) + 1e-6).truncatingRemainder(dividingBy: Double(drawings))
        guard figure == .boat else { return min(max(Int(part), 0), drawings - 1) }
        // Reaching and leaning back are held for longer than the pull, and coming forward again for longest.
        return [0.22, 0.38, 0.6].firstIndex { part / Double(drawings) < $0 } ?? 3
    }

    /// How far a pull pushes the boat on, in art pixels right and up. It eases
    /// back while the blades are out of the water.
    public func surge(_ cycles: Double) -> (x: Double, y: Double) {
        guard figure == .boat else { return (0, 0) }
        let part = max(0, cycles).truncatingRemainder(dividingBy: 1)
        let pushed = part < 0.2 ? 0 : part < 0.45 ? (part - 0.2) / 0.25 : 1 - (part - 0.45) / 0.55
        let eased = pushed * pushed * (3 - 2 * pushed)
        return (4 * eased - 1.5, eased - 1)
    }
}
