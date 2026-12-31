import Foundation

public struct RookOfferRequest: Codable, Sendable, Equatable {
    /// The same lowercase UUID as the eventual LoggedWorkoutSubmission.
    public let workoutID: String
    public let routineID: String

    public init(workoutID: String, routineID: String) {
        self.workoutID = workoutID
        self.routineID = routineID
    }
}

public struct RookDecisionRequest: Codable, Sendable, Equatable {
    public let id: String
    public let accept: Bool

    public init(id: String, accept: Bool) {
        self.id = id
        self.accept = accept
    }
}

public struct RookWager: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case offered, accepted, declined, expired, void, won, lost, draw
    }

    public struct Set: Codable, Equatable, Sendable {
        public let templateID: String
        /// Zero-based working-set ordinal within this lift. Rook draws only on acceptance.
        public let index: Int
        public let lift: RookLift?

        public init(templateID: String, index: Int, lift: RookLift?) {
            self.templateID = templateID
            self.index = index
            self.lift = lift
        }
    }

    public struct Receipt: Codable, Equatable, Sendable {
        /// Scheduled working-set XP priced on the same frozen figures.
        public let you, rook: Int
        /// Signed whole Kinetics, from the player's perspective.
        public let transfer: Int
        /// Thousandths after each forge and then after the single transfer.
        public let yourBefore, rookBefore, yourAfter, rookAfter: Int64

        public init(you: Int, rook: Int, transfer: Int, yourBefore: Int64, rookBefore: Int64,
                    yourAfter: Int64, rookAfter: Int64) {
            self.you = you
            self.rook = rook
            self.transfer = transfer
            self.yourBefore = yourBefore
            self.rookBefore = rookBefore
            self.yourAfter = yourAfter
            self.rookAfter = rookAfter
        }
    }

    public let id, workoutID, routineID: String
    public let state: State
    /// Decisive outcomes only, as a percentage. Both stakes are whole Kinetics.
    public let winChance, yourStake, rookStake: Int
    public let expiresAt: Date
    public let sets: [Set]
    public let receipt: Receipt?

    public init(id: String, workoutID: String, routineID: String, state: State, winChance: Int,
                yourStake: Int, rookStake: Int, expiresAt: Date, sets: [Set], receipt: Receipt?) {
        self.id = id
        self.workoutID = workoutID
        self.routineID = routineID
        self.state = state
        self.winChance = winChance
        self.yourStake = yourStake
        self.rookStake = rookStake
        self.expiresAt = expiresAt
        self.sets = sets
        self.receipt = receipt
    }
}
