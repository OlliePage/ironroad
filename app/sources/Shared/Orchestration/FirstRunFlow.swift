import Foundation

/// The screens of the first run, as Ollie approved them on 26 December 2026
/// (`design/concepts/welcome/`). The first four show the game and ask for
/// nothing; the rest set the player up.
public enum FirstRunStep: String, CaseIterable, Sendable {
    case gate, levelUp, loot, rest
    case signIn, waiting, name, weight
    case hevy, hevyRefused, noHevyPro
    case health, alerts, firstSession

    /// The four that show the game, which Settings can play again.
    public static let tour: [FirstRunStep] = [.gate, .levelUp, .loot, .rest]
}

/// What is true of this phone and player at the moment a screen is left. Read
/// afresh each time, because signing in or an Apple sheet can change it.
public struct FirstRunFacts: Sendable, Equatable {
    /// This phone has a player's keys.
    public var isConnected: Bool
    /// The server is taking sign-ins and this build can ask Apple.
    public var offersSignIn: Bool
    /// The player has not chosen what everybody else sees them as.
    public var needsName: Bool
    /// No weight is recorded yet. Lifts are scored against it, so a first
    /// session waits for one.
    public var needsWeight: Bool
    /// The server takes a player's own Hevy key and has none that works.
    public var offersHevy: Bool
    /// Lifts reach Ironroad for this player, so a level-up alert has something
    /// to say.
    public var liftsCount: Bool
    /// iOS has not recorded a yes or a no to notifications.
    public var alertsUndecided: Bool
    /// A scored session is ready to show.
    public var hasSession: Bool

    public init(isConnected: Bool = false, offersSignIn: Bool = false, needsName: Bool = false,
                needsWeight: Bool = false, offersHevy: Bool = false, liftsCount: Bool = false, alertsUndecided: Bool = false,
                hasSession: Bool = false) {
        self.isConnected = isConnected
        self.offersSignIn = offersSignIn
        self.needsName = needsName
        self.needsWeight = needsWeight
        self.offersHevy = offersHevy
        self.liftsCount = liftsCount
        self.alertsUndecided = alertsUndecided
        self.hasSession = hasSession
    }
}

/// Where the first run leaves the player.
public enum FirstRunEnding: Sendable, Equatable {
    case game
    /// Settings › Connectors › Apple account shows why sign-in failed and lets the player retry.
    case connection
    /// Apple's reviewer has a separate account on the test server.
    case review
}

/// Which screen comes next. A step that has nothing to ask is passed over, so
/// nobody meets a screen they cannot use.
public struct FirstRunFlow: Sendable, Equatable {
    public private(set) var step: FirstRunStep
    public private(set) var ending: FirstRunEnding?
    public var isFinished: Bool { ending != nil }
    /// Settings plays only the four screens that show the game.
    public let isTourOnly: Bool
    /// Somebody who has played before, on a device that knows nothing of them.
    /// They are asked for what only the device keeps, which is Apple's permissions.
    public let isReturning: Bool

    public init(startingAt step: FirstRunStep = .gate, isTourOnly: Bool = false, isReturning: Bool = false) {
        self.step = step
        self.isTourOnly = isTourOnly
        self.isReturning = isReturning
    }

    /// The current screen is done with.
    public mutating func next(_ facts: FirstRunFacts) {
        switch step {
        case .gate: step = .levelUp
        case .levelUp: step = .loot
        case .loot: step = .rest
        case .rest: isTourOnly ? finish() : leaveTour(facts)
        // Neither is ever passed without the player's own keys.
        case .signIn, .waiting: if facts.isConnected { leaveSignIn(facts) }
        case .name: leaveName(facts)
        case .weight: leaveWeight(facts)
        case .hevy, .noHevyPro: step = .health
        case .hevyRefused: step = .hevy
        case .health: leaveHealth(facts)
        case .alerts: leaveAlerts()
        case .firstSession: finish()
        }
    }

    /// Apple knows the player and Ollie has not let them in yet. Whoever asks
    /// again from the waiting screen, and still is not, goes to Connection: it
    /// has their words too, and lets them retry.
    public mutating func wait() {
        switch step {
        case .signIn: step = .waiting
        case .waiting: ending = .connection
        default: break
        }
    }

    public mutating func openReview() {
        if step == .signIn { ending = .review }
    }

    /// The server is letting nobody new in.
    public mutating func leaveForConnection() {
        if step == .signIn || step == .waiting { ending = .connection }
    }

    /// Hevy turned the key down.
    public mutating func refuseHevyKey() {
        if step == .hevy { step = .hevyRefused }
    }

    /// Log lifts in Ironroad, from either Hevy screen.
    public mutating func lacksHevyPro() {
        if step == .hevy || step == .hevyRefused { step = .noHevyPro }
    }

    /// Return to the optional Hevy connection.
    public mutating func returnToHevy() {
        if step == .noHevyPro { step = .hevy }
    }

    private mutating func leaveTour(_ facts: FirstRunFacts) {
        if facts.isConnected {
            leaveSignIn(facts)
        } else if facts.offersSignIn {
            step = .signIn
        } else {
            finish()
        }
    }

    private mutating func leaveSignIn(_ facts: FirstRunFacts) {
        if facts.needsName { step = .name } else { leaveName(facts) }
    }

    private mutating func leaveName(_ facts: FirstRunFacts) {
        if facts.needsWeight { step = .weight } else { leaveWeight(facts) }
    }

    private mutating func leaveWeight(_ facts: FirstRunFacts) {
        step = facts.offersHevy ? .hevy : .health
    }

    private mutating func leaveHealth(_ facts: FirstRunFacts) {
        if facts.liftsCount || isReturning, facts.alertsUndecided { step = .alerts } else { leaveAlerts() }
    }

    /// The closing page is for everybody new, with a first session to show or not.
    private mutating func leaveAlerts() {
        if isReturning { finish() } else { step = .firstSession }
    }

    private mutating func finish() { ending = .game }
}

public enum FirstRunLaunchPolicy {
    public static let completedKey = "ironroad.firstRun.completedVersion"
    /// Set while the player has still to be asked about alerts.
    public static let alertsKey = "ironroad.firstRun.asksForAlerts"
    public static let currentVersion = 1
    /// Kept in place of a version once somebody else has signed in on a device
    /// that was played on before, and from signing in on a new one until the
    /// welcome is over: it is new to them, or not finished.
    public static let owedToNewPlayer = -1
    /// The welcome ended in Connection, with nobody signed in: it comes back once
    /// they are, or their name and weight would never be asked for.
    public static let owedOnceSignedIn = -2
    public static let forceArgument = "--ironroad-first-run"
    private static let developmentPrefixes = ["--ironroad-", "--roadwarden-", "--pause-curtain"]

    /// A new install opens on the welcome. The server decides who can join.
    public static let isOpen = true

    /// A test or a review, which asks for the screens it wants.
    public static func isDevelopment(_ arguments: [String]) -> Bool {
        arguments.contains { argument in developmentPrefixes.contains { argument.hasPrefix($0) } }
    }

    public enum Decision: Equatable { case present, skip, markCompletedAndSkip }

    /// - Parameter isUnreadable: A connection was saved on this device and cannot be read just now.
    /// - Parameter isSignedIn: Connected with Apple, and not with a setup code.
    public static func shouldPresent(completedVersion: Int, isConnected: Bool, isSignedIn: Bool = false, isUnreadable: Bool = false,
                                     arguments: [String], isOpen: Bool = FirstRunLaunchPolicy.isOpen) -> Decision {
        if arguments.contains(forceArgument) { return .present }
        if isDevelopment(arguments) { return .skip }
        if completedVersion >= currentVersion { return .skip }
        if completedVersion == owedOnceSignedIn {
            if isUnreadable || !isConnected { return .skip }
            return isSignedIn && isOpen ? .present : .markCompletedAndSkip
        }
        // Someone already playing when this version arrives never needed a
        // welcome; recording it keeps a later disconnect from springing one.
        if isConnected { return completedVersion == owedToNewPlayer && isOpen ? .present : .markCompletedAndSkip }
        // Nothing is recorded: a later launch that can read it decides.
        if isUnreadable { return .skip }
        return isOpen ? .present : .skip
    }
}
