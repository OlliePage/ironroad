/// The Apple Health plate's four switches (spec §1). Sleep only restores
/// Energy on the phone; the other three record XP or weight on the server,
/// so they need the app write key a read-only setup code lacks.
public enum FirstRunHealthSource: CaseIterable, Sendable {
    case activity, mindful, sleep, weighIns

    public var needsWriteAccess: Bool { self != .sleep }
}

/// All four start off. Health information needs the player's own yes, and a
/// switch that is already on when they see it does not count as one.
public struct FirstRunHealthChoice: Sendable, Equatable {
    private let canWrite: Bool
    public private(set) var chosen: Set<FirstRunHealthSource> = []

    public init(canWrite: Bool) {
        self.canWrite = canWrite
    }

    public func isAvailable(_ source: FirstRunHealthSource) -> Bool {
        canWrite || !source.needsWriteAccess
    }

    public mutating func set(_ source: FirstRunHealthSource, on: Bool) {
        guard isAvailable(source) else { return }
        if on { chosen.insert(source) } else { chosen.remove(source) }
    }

    public var orderedChosen: [FirstRunHealthSource] {
        FirstRunHealthSource.allCases.filter(chosen.contains)
    }
}
