import Foundation

/// The connection and permission sequence, separate from the deferred artwork.
/// Alerts and Health are useless
/// without a connection, so leaving Connect unconnected goes straight to
/// Ready; Alerts is skipped once iOS has already recorded a decision.
public enum FirstRunStep: CaseIterable, Sendable {
    case welcome, connect, alerts, health, ready
}

public struct FirstRunFlow: Sendable, Equatable {
    public private(set) var step: FirstRunStep

    public init(startingAt step: FirstRunStep = .welcome) { self.step = step }

    public var pipIndex: Int { FirstRunStep.allCases.firstIndex(of: step) ?? 0 }

    public mutating func advance(connected: Bool, alertsUndecided: Bool) {
        switch step {
        case .welcome: step = .connect
        case .connect: step = !connected ? .ready : (alertsUndecided ? .alerts : .health)
        case .alerts: step = .health
        case .health, .ready: step = .ready
        }
    }
}

public enum FirstRunLaunchPolicy {
    public static let completedKey = "ironroad.firstRun.completedVersion"
    public static let currentVersion = 1
    public static let forceArgument = "--ironroad-first-run"
    private static let developmentPrefixes = ["--ironroad-", "--roadwarden-", "--pause-curtain"]

    public enum Decision: Equatable { case present, skip, markCompletedAndSkip }

    public static func shouldPresent(completedVersion: Int, isConnected: Bool, arguments: [String]) -> Decision {
        if arguments.contains(forceArgument) { return .present }
        if arguments.contains(where: { argument in developmentPrefixes.contains { argument.hasPrefix($0) } }) { return .skip }
        if completedVersion >= currentVersion { return .skip }
        // Someone already playing when this version arrives never needed a
        // welcome; recording it keeps a later disconnect from springing one.
        return isConnected ? .markCompletedAndSkip : .present
    }
}
