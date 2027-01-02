import Foundation

/// Why Bluetooth cannot be used.
public enum MachineBlock: String, Sendable { case bluetoothOff, notAllowed, notSupported }

/// Why a machine that was picked is not joined.
public enum MachineMiss: String, Sendable {
    case noAnswer
    /// The same, of one that is not beside the player.
    case noAnswerFromAfar
    /// It is a machine, and not for this exercise.
    case otherKind
    /// It answered, and shares none of its figures.
    case noFigures
}

public enum MachineLinkState: Equatable, Sendable {
    case idle
    case looking(since: Date)
    case joining(UUID, since: Date)
    case joined(UUID)
    /// The machine that was joined, and when it was last asked for.
    case reconnecting(UUID, since: Date)
    case blocked(MachineBlock)
}

public enum MachineLinkInput: Equatable, Sendable {
    /// The list was opened, or closed.
    case open, close
    /// Bluetooth can be used, or cannot. `startRadio` is answered by one of
    /// these every time, also when it was started before.
    case ready, blocked(MachineBlock)
    /// The player's tap.
    case picked(UUID)
    /// A machine nearby is calling out.
    case heard(UUID)
    /// Joined, and its figures are on their way.
    case linked(UUID)
    /// It could not be joined, or has none of the figures.
    case failed(UUID, MachineMiss)
    case dropped(UUID)
    /// The app was opened again part way through a workout with this machine.
    case resume(UUID)
    /// The workout was saved or discarded, or the player carries on without a machine.
    case letGo
    /// About once a second.
    case tick
}

/// What the Bluetooth part is told to do. Asking twice for the same thing does no harm.
public enum MachineLinkCommand: Equatable, Sendable {
    /// Makes the radio, which is when Apple asks the player's permission.
    case startRadio
    /// Looks for every machine there is, for the list.
    case look
    /// Looks for one that was joined, also with the phone locked, where Apple
    /// finds only what says that it is a gym machine.
    case lookAgain
    case stopLooking
    /// Joins a machine that was just heard.
    case join(UUID)
    /// Asks for a machine by its ID, heard or not.
    case rejoin(UUID)
    case leave(UUID)
}

/// When to look, join, wait and let go. No machine is ever joined without a tap,
/// and once one is joined only `letGo` ends it: a workout outlives any drop.
///
/// Closing the list leaves a join that is under way to finish, because the
/// set-up page shows it. To change machine, let go first.
public enum MachineLinkRules {
    public typealias Step = (MachineLinkState, [MachineLinkCommand])

    public static let patienceSeconds = 10.0

    public static func step(_ state: MachineLinkState, _ input: MachineLinkInput, now: Date) -> Step {
        let next: Step? = switch state {
        case .idle: idle(input, now)
        case .looking: looking(input, now)
        case .joining(let id, let since): joining(id, since, input, now)
        case .joined(let id): joined(id, input, now)
        case .reconnecting(let id, let since): reconnecting(id, since, input, now)
        case .blocked: blocked(input, now)
        }
        if let next { return next }
        // One that answered after it was given up, or that nobody picked.
        if case .linked(let id) = input, state != .joined(id) { return (state, [.leave(id)]) }
        return (state, [])
    }

    // Nil from any of these: nothing changes.

    private static func idle(_ input: MachineLinkInput, _ now: Date) -> Step? {
        switch input {
        case .open: (.looking(since: now), [.startRadio])
        case .resume(let id): (.reconnecting(id, since: now), [.startRadio])
        default: nil
        }
    }

    private static func looking(_ input: MachineLinkInput, _ now: Date) -> Step? {
        switch input {
        case .ready: (.looking(since: now), [.look])
        case .blocked(let block): (.blocked(block), [])
        case .picked(let id): (.joining(id, since: now), [.stopLooking, .join(id)])
        case .resume(let id): (.reconnecting(id, since: now), [.rejoin(id), .lookAgain])
        case .close, .letGo: (.idle, [.stopLooking])
        default: nil
        }
    }

    private static func joining(_ mine: UUID, _ since: Date, _ input: MachineLinkInput, _ now: Date) -> Step? {
        switch input {
        case .linked(mine): (.joined(mine), [])
        case .failed(mine, _), .dropped(mine): (.looking(since: now), [.leave(mine), .look])
        case .tick where hasWaited(since, now): (.looking(since: now), [.leave(mine), .look])
        case .blocked(let block): (.blocked(block), [])
        case .letGo: (.idle, [.leave(mine)])
        default: nil
        }
    }

    private static func joined(_ mine: UUID, _ input: MachineLinkInput, _ now: Date) -> Step? {
        switch input {
        // Both at once: a Concept2 monitor can stay silent after a drop, and
        // then looking alone never finds it.
        case .dropped(mine), .failed(mine, _): (.reconnecting(mine, since: now), [.rejoin(mine), .lookAgain])
        case .blocked: (.reconnecting(mine, since: now), [])
        case .letGo: (.idle, [.leave(mine)])
        default: nil
        }
    }

    private static func reconnecting(_ mine: UUID, _ since: Date, _ input: MachineLinkInput, _ now: Date) -> Step? {
        switch input {
        case .linked(mine): (.joined(mine), [.stopLooking])
        case .heard(mine): (.reconnecting(mine, since: since), [.join(mine)])
        // It answered without its figures. Let go of, it can be asked afresh.
        case .failed(mine, let miss) where miss != .noAnswer: (.reconnecting(mine, since: now), [.leave(mine), .lookAgain])
        case .ready: (.reconnecting(mine, since: now), [.rejoin(mine), .lookAgain])
        case .tick where hasWaited(since, now): (.reconnecting(mine, since: now), [.rejoin(mine)])
        case .letGo: (.idle, [.stopLooking, .leave(mine)])
        default: nil
        }
    }

    private static func blocked(_ input: MachineLinkInput, _ now: Date) -> Step? {
        switch input {
        case .open: (.looking(since: now), [.startRadio])
        case .ready: (.looking(since: now), [.look])
        case .blocked(let block): (.blocked(block), [])
        case .resume(let id): (.reconnecting(id, since: now), [.startRadio])
        case .close, .letGo: (.idle, [])
        default: nil
        }
    }

    /// Either way round: a phone's clock can be put back.
    private static func hasWaited(_ since: Date, _ now: Date) -> Bool { abs(now.timeIntervalSince(since)) >= patienceSeconds }
}
