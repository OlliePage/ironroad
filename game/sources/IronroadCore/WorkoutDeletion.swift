import Foundation

/// `GET /my-data/workouts/{id}`: exactly what deleting one workout takes. The
/// server finds out by deleting it and then undoing that, so the question and the
/// deed cannot differ. `DELETE` sends the `stamp` back, and is refused when
/// anything has changed since.
///
/// The rule (`docs/product/2026-12-29-deleting-one-workout.md`): whatever the
/// workout gave goes, and what it cost stays spent, but for wear.
public struct WorkoutDeletionPayload: Codable, Sendable, Equatable {
    public struct Item: Codable, Sendable, Equatable {
        public let itemID: String
        public let quantity: Int
        /// What the purse pays for it, in thousandths of a Kinetic, where the bag
        /// no longer has it. Nil for one that comes out of the bag.
        public let thousandths: Int64?

        public init(itemID: String, quantity: Int, thousandths: Int64? = nil) {
            self.itemID = itemID
            self.quantity = quantity
            self.thousandths = thousandths
        }
    }

    public struct LostMedal: Codable, Sendable, Equatable {
        public let medal: Medal
        public let kind: MedalKind
        public let metres: Double
        /// When whoever takes it did theirs. Nil when nobody does.
        public let nextAt: Date?

        public init(medal: Medal, kind: MedalKind, metres: Double, nextAt: Date?) {
            self.medal = medal
            self.kind = kind
            self.metres = metres
            self.nextAt = nextAt
        }
    }

    /// What a lift's best falls to.
    public struct LostRecord: Codable, Sendable, Equatable {
        public enum Kind: String, Codable, Sendable { case heaviest, oneRepMax }

        public let title: String
        public let kind: Kind
        public let kilogramsBefore: Double
        /// Nil when nothing is left to hold a record.
        public let kilogramsAfter: Double?

        public init(title: String, kind: Kind, kilogramsBefore: Double, kilogramsAfter: Double?) {
            self.title = title
            self.kind = kind
            self.kilogramsBefore = kilogramsBefore
            self.kilogramsAfter = kilogramsAfter
        }
    }

    /// The names of the ranks. Nil for none.
    public struct Rank: Codable, Sendable, Equatable {
        public let before: String?
        public let after: String?

        public init(before: String?, after: String?) {
            self.before = before
            self.after = after
        }
    }

    /// Who else has it, and so has to be asked as well.
    public enum Copy: String, Codable, Sendable, CaseIterable { case hevy, health }

    public let schemaVersion: Int
    public let workoutID: String
    public let title: String
    public let endedAt: Date
    public let xpBefore: Double
    public let xpAfter: Double
    /// Only the skills whose level changes.
    public let levels: [PlayerDataDeletionPayload.Level]
    /// What it forged, in thousandths of a Kinetic.
    public let forgedThousandths: Int64
    /// The purse afterwards. It may be below nothing.
    public let balanceThousandths: Int64
    /// What comes out of the bag.
    public let items: [Item]
    /// What has gone from the bag already, and is paid for instead.
    public let charges: [Item]
    /// The skills of the pets that leave.
    public let pets: [String]
    public let medals: [LostMedal]
    public let records: [LostRecord]
    public let achievements: Int
    /// Nil while the rank stays as it is.
    public let rank: Rank?
    /// Clue scrolls it found that nobody has solved.
    public let scrollsLost: Int
    /// Clue scrolls it solved, which are open again.
    public let scrollsReopened: Int
    /// What it cost, which is not given back.
    public let energySpent: Int
    public let copies: [Copy]
    public let stamp: String

    public init(workoutID: String, title: String, endedAt: Date, xpBefore: Double, xpAfter: Double,
                levels: [PlayerDataDeletionPayload.Level] = [], forgedThousandths: Int64 = 0, balanceThousandths: Int64 = 0,
                items: [Item] = [], charges: [Item] = [], pets: [String] = [], medals: [LostMedal] = [],
                records: [LostRecord] = [], achievements: Int = 0, rank: Rank? = nil, scrollsLost: Int = 0, scrollsReopened: Int = 0,
                energySpent: Int = 0, copies: [Copy] = [], stamp: String) {
        schemaVersion = 1
        self.workoutID = workoutID
        self.title = title
        self.endedAt = endedAt
        self.xpBefore = xpBefore
        self.xpAfter = xpAfter
        self.levels = levels
        self.forgedThousandths = forgedThousandths
        self.balanceThousandths = balanceThousandths
        self.items = items
        self.charges = charges
        self.pets = pets
        self.medals = medals
        self.records = records
        self.achievements = achievements
        self.rank = rank
        self.scrollsLost = scrollsLost
        self.scrollsReopened = scrollsReopened
        self.energySpent = energySpent
        self.copies = copies
        self.stamp = stamp
    }
}

/// `GET /my-data/hidden-workouts`: the workouts that the Log's Delete only hid,
/// before it deleted. They stay on the server until the player says otherwise,
/// and deleting them changes nothing else: their XP went when they were hidden.
public struct HiddenWorkoutsPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let count: Int
    public let firstAt: Date
    public let lastAt: Date
    public let stamp: String

    public init(count: Int, firstAt: Date, lastAt: Date, stamp: String) {
        schemaVersion = 1
        self.count = count
        self.firstAt = firstAt
        self.lastAt = lastAt
        self.stamp = stamp
    }
}

/// The addresses of both, after `/my-data`.
public enum WorkoutDeletionPath {
    public static let one = "workouts"
    public static let hidden = "hidden-workouts"
}
