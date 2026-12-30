import Foundation

/// How a pace is told and stepped.
public enum PaceUnit: Sendable, Equatable {
    case perKilometre, per500Metres, per100Metres
    /// A ride is told by its speed. Its values are seconds a kilometre too, so that a race knows only one kind.
    case kilometresPerHour

    public static let step = 5.0
    /// Seconds a kilometre, from the quickest pace that can be set to the slowest.
    public static let limits = 150.0...900.0

    /// Seconds a kilometre to one press. A row goes by whole seconds for 500 m.
    private var press: Double {
        switch self {
        case .per500Metres: 2
        case .per100Metres: 10
        case .perKilometre, .kilometresPerHour: Self.step
        }
    }
    /// Of a ride, 5 to 60 km/h.
    public var range: ClosedRange<Double> {
        switch self {
        case .perKilometre: Self.limits
        case .per500Metres: 150...600
        case .per100Metres: 600...3_000
        case .kilometresPerHour: 60...720
        }
    }

    /// To the next multiple of five seconds, as the boards press: 5:38 goes to 5:35 and then 5:30, or to 5:45.
    /// A ride goes to the next half kilometre an hour.
    public func stepped(_ seconds: Double, isFaster: Bool) -> Double {
        guard self != .kilometresPerHour else { return clamped(3_600 / max(0.5, (7_200 / seconds + (isFaster ? 1 : -1)).rounded() / 2)) }
        let next = ((seconds / press).rounded() + (isFaster ? -1 : 1)) * press
        return clamped(next)
    }

    /// The nearest that can be set by presses.
    public func nearest(_ seconds: Double) -> Double {
        clamped(self == .kilometresPerHour ? 3_600 / max(0.5, (7_200 / seconds).rounded() / 2) : (seconds / press).rounded() * press)
    }

    private func clamped(_ seconds: Double) -> Double { min(max(seconds, range.lowerBound), range.upperBound) }

    /// The same, stopping on the way at `own`: the pace of the ghost you were running with, which the Watch's crown must be able to go back to.
    public func stepped(_ seconds: Double, isFaster: Bool, stoppingAt own: Double?) -> Double {
        let next = stepped(seconds, isFaster: isFaster)
        guard let own = own?.rounded(), range.contains(own), min(seconds.rounded(), next) < own, own < max(seconds.rounded(), next) else { return next }
        return own
    }

    public func metresPerSecond(_ seconds: Double) -> Double { 1_000 / seconds }

    /// "5:30", from seconds a kilometre in every unit, or "30.0" for a ride.
    public func figure(_ seconds: Double) -> String {
        switch self {
        case .perKilometre: return DiaryFormat.clock(seconds: seconds.rounded())
        case .per500Metres: return DiaryFormat.clock(seconds: (seconds / 2).rounded())
        case .per100Metres: return DiaryFormat.clock(seconds: (seconds / 10).rounded())
        case .kilometresPerHour:
            // Always with its tenth, so that the figure stands still while it changes.
            let tenths = Int((36_000 / seconds).rounded())
            return "\(tenths / 10).\(tenths % 10)"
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
    /// "5:30 /km", "2:17 /500 m" or "30.0 km/h".
    public func words(_ seconds: Double) -> String { figure(seconds) + " " + unit }
    /// Whether one pace is at least as quick as another, as the two are shown.
    public func isAsQuick(_ seconds: Double, as other: Double) -> Bool {
        self == .kilometresPerHour ? (36_000 / seconds).rounded() >= (36_000 / other).rounded() : seconds.rounded() <= other.rounded()
    }
}

/// What differs between the kinds of outing that can be raced.
public struct JourneyKit: Sendable, Equatable {
    public enum Figure: Sendable {
        case runner, walker, boat, bicycle

        /// On two feet: it stands in a pause and comes in from the side at the end.
        public var isOnFoot: Bool { self == .runner || self == .walker }

        /// Its own picture, in art pixels.
        public var size: (width: Double, height: Double) {
            switch self {
            case .runner, .walker: (72, 56)
            case .boat: (120, 64)
            case .bicycle: (76, 60)
            }
        }
        /// How far right of the middle of its picture the head is, in art pixels. A rower sits forward of the boat's.
        public var head: Double { self == .boat ? 11 : 0 }
        /// How far up from the foot of the road its picture starts, for you and for whoever you run with.
        public var top: (you: Double, ghost: Double) {
            switch self {
            case .runner, .walker: (74, 77)
            case .boat: (65, 81)
            case .bicycle: (77, 82)
            }
        }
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
    /// In one cycle, which is two steps, one stroke or one turn of the pedals.
    public let drawings: Int
    public let metresPerCycle: Double
    public let splitMetres: Double
    /// How far in front of you a changed ghost starts.
    public let headStartMetres: Double
    /// Metres a second, for whoever has no history and for a road with no distance to go by.
    public let usualSpeed: Double
    /// How many metres stand on the road where one does on foot. A ride goes three times as fast, and its gaps grow with it.
    public let metresToOne: Double
    /// Art pixels of the road to a metre. Past a bicycle it goes twice as fast as past a runner, as the boards have it, and not the three times it would.
    public let roadPixels: Double

    private static func onFoot(_ figure: Figure, metresPerCycle: Double, usualSpeed: Double) -> JourneyKit {
        JourneyKit(figure: figure, ground: .road, pace: .perKilometre, drawings: 12, metresPerCycle: metresPerCycle, splitMetres: 1_000,
                   headStartMetres: 9, usualSpeed: usualSpeed)
    }

    public static let running = onFoot(.runner, metresPerCycle: 2.2, usualSpeed: 1_000 / 360)
    /// Shorter strides than a run: tools/art/train_walk_strip.py draws the feet to go this far.
    public static let walking = onFoot(.walker, metresPerCycle: 1.4, usualSpeed: 1_000 / 642)
    /// 2:30 for 500 m.
    public static let rowing = JourneyKit(figure: .boat, ground: .river, pace: .per500Metres, drawings: 12, metresPerCycle: 8.5,
                                          splitMetres: 1_000, headStartMetres: 20, usualSpeed: 500 / 150)
    /// A swim is not drawn on its way. Of this only the speed and the pace's unit are used.
    public static let swimming = JourneyKit(figure: .runner, ground: .road, pace: .per100Metres, drawings: 12, metresPerCycle: 2.2,
                                            splitMetres: 1_000, headStartMetres: 9, usualSpeed: 100 / 150)

    /// 25 km/h. The bicycle is the same indoors and out: a ride on a gym bike is drawn on the road as well.
    public static let cycling = JourneyKit(figure: .bicycle, ground: .road, pace: .kilometresPerHour, drawings: 8, metresPerCycle: 6,
                                           splitMetres: 5_000, headStartMetres: 40, usualSpeed: 25 / 3.6, metresToOne: 4, roadPixels: 18)

    public init(figure: Figure, ground: Ground, pace: PaceUnit, drawings: Int, metresPerCycle: Double, splitMetres: Double,
                headStartMetres: Double, usualSpeed: Double, metresToOne: Double = 1, roadPixels: Double = JourneyFrame.pixelsPerMetre) {
        self.figure = figure
        self.ground = ground
        self.pace = pace
        self.drawings = drawings
        self.metresPerCycle = metresPerCycle
        self.splitMetres = splitMetres
        self.headStartMetres = headStartMetres
        self.usualSpeed = usualSpeed
        self.metresToOne = metresToOne
        self.roadPixels = roadPixels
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
        // The four phases keep their original timing. Each now has two in-between drawings.
        let fraction = max(0, part / Double(drawings))
        let edges = [0.0, 0.22, 0.38, 0.60, 1.0]
        let phase = (0..<4).first { fraction < edges[$0 + 1] } ?? 3
        let progress = (fraction - edges[phase]) / (edges[phase + 1] - edges[phase])
        return min(drawings - 1, Int((Double(phase) + progress) * Double(drawings) / 4))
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
