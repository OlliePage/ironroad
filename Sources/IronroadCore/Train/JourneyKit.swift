import Foundation

/// How a pace is told and stepped.
public enum PaceUnit: Sendable, Equatable {
    case perKilometre

    public static let step = 5.0
    /// Seconds a kilometre, from the quickest pace that can be set to the slowest.
    public static let limits = 150.0...900.0

    /// To the next multiple of five seconds, as the boards press: 5:38 goes to 5:35 and then 5:30, or to 5:45.
    public func stepped(_ seconds: Double, isFaster: Bool) -> Double {
        let next = ((seconds / Self.step).rounded() + (isFaster ? -1 : 1)) * Self.step
        return min(max(next, Self.limits.lowerBound), Self.limits.upperBound)
    }

    /// The same, stopping on the way at `own`: the pace of the ghost you were running with, which the Watch's crown must be able to go back to.
    public func stepped(_ seconds: Double, isFaster: Bool, stoppingAt own: Double?) -> Double {
        let next = stepped(seconds, isFaster: isFaster)
        guard let own = own?.rounded(), Self.limits.contains(own), min(seconds.rounded(), next) < own, own < max(seconds.rounded(), next) else { return next }
        return own
    }

    public func metresPerSecond(_ seconds: Double) -> Double { 1_000 / seconds }

    /// "5:30".
    public func figure(_ seconds: Double) -> String { DiaryFormat.clock(seconds: seconds.rounded()) }
    /// "5:30 /km".
    public func words(_ seconds: Double) -> String { figure(seconds) + " /km" }
}

/// What differs between the kinds of outing that can be raced.
public struct JourneyKit: Sendable, Equatable {
    public enum Figure: Sendable { case runner }
    public enum Ground: Sendable { case road }

    public let figure: Figure
    public let ground: Ground
    public let pace: PaceUnit
    /// In one cycle, which is two steps.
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

    public static func kit(for activity: ActivityType) -> JourneyKit { activity == .walking ? .walking : .running }
}
