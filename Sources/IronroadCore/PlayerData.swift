import Foundation

/// `pl-data-deletion`: the kinds of information a player can delete on their
/// own, as the privacy policy names them.
public enum PlayerDataKind: String, Codable, CaseIterable, Sendable {
    case weight
    /// What Apple Health brought. A run, ride or row recorded in Ironroad reaches
    /// the server the same way, and is not one of these.
    case healthWorkouts = "health-workouts"
    case mindfulness
    case energy
    /// What was copied from Hevy. A lift logged in Ironroad is not.
    case hevy
}

/// All of one kind, or a single weigh-in.
public enum PlayerDataTarget: Sendable, Hashable {
    case all(PlayerDataKind)
    case weighIn(String)

    public var kind: PlayerDataKind {
        switch self {
        case .all(let kind): kind
        case .weighIn: .weight
        }
    }

    /// The end of its address, after `/my-data`.
    public var path: [String] {
        switch self {
        case .all(let kind): [kind.rawValue]
        case .weighIn(let id): [PlayerDataKind.weight.rawValue, id]
        }
    }
}

/// `GET /my-data/{kind}`: exactly what deleting it would take. The server finds
/// out by deleting it and then undoing that, so the figures cannot differ from
/// what a deletion does. `DELETE` sends the `stamp` back, and is refused when
/// anything has changed since.
public struct PlayerDataDeletionPayload: Codable, Sendable, Equatable {
    public struct Level: Codable, Sendable, Equatable {
        public let skill: String
        public let before: Int
        public let after: Int
        public init(skill: String, before: Int, after: Int) {
            self.skill = skill
            self.before = before
            self.after = after
        }
    }

    public let schemaVersion: Int
    public let kind: PlayerDataKind
    /// Workouts, sittings, weigh-ins or Energy readings.
    public let count: Int
    /// The routines that go with Hevy's workouts. Nil for the other kinds.
    public let routines: Int?
    /// Workouts that stay for now, because an older app sent them lately without
    /// saying whether Ironroad recorded them itself.
    public let unsure: Int
    public let firstAt: Date?
    public let lastAt: Date?
    public let xpBefore: Double
    public let xpAfter: Double
    /// Only the skills whose level changes.
    public let levels: [Level]
    public let stamp: String

    public init(kind: PlayerDataKind, count: Int, routines: Int? = nil, unsure: Int = 0, firstAt: Date?, lastAt: Date?, xpBefore: Double, xpAfter: Double,
                levels: [Level], stamp: String) {
        schemaVersion = 1
        self.kind = kind
        self.count = count
        self.routines = routines
        self.unsure = unsure
        self.firstAt = firstAt
        self.lastAt = lastAt
        self.xpBefore = xpBefore
        self.xpAfter = xpAfter
        self.levels = levels
        self.stamp = stamp
    }
}

/// Why a deletion did not happen, by the code the server gives it. Nothing was
/// deleted.
public enum PlayerDataRefusal: String, Error, Sendable, CaseIterable {
    case nothingThere = "nothing_there"
    /// All there is may be Ironroad's own (`PlayerDataDeletionPayload.unsure`).
    case notSureYet = "not_sure_yet"
    /// Hevy would send its workouts and routines again.
    case hevyIsOn = "hevy_is_on"
    /// Something arrived, or changed, since the player was asked.
    case changedSinceAsked = "changed_since_asked"
    /// Loot would leave the bag in the middle of a fight that counts on it.
    case fightIsOpen = "fight_is_open"
}

/// `GET /weigh-ins`: every weigh-in kept, the newest first.
public struct WeighInsPayload: Codable, Sendable, Equatable {
    public struct WeighIn: Codable, Sendable, Equatable, Identifiable {
        public let readingID: String
        public let kilograms: Double
        public let measuredAt: Date
        public let source: BodyMassSource
        public var id: String { readingID }
        public init(readingID: String, kilograms: Double, measuredAt: Date, source: BodyMassSource) {
            self.readingID = readingID
            self.kilograms = kilograms
            self.measuredAt = measuredAt
            self.source = source
        }
    }

    public let schemaVersion: Int
    public let weighIns: [WeighIn]
    public init(weighIns: [WeighIn]) { schemaVersion = 1; self.weighIns = weighIns }
}
