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
    /// Absent on the original fixed-pool ledger only. rookStake reserves the maximum payout.
    public let rivalName: String?
    public let terms: Terms?
    public let expiresAt: Date
    public let sets: [Set]
    public let receipt: Receipt?

    public init(id: String, workoutID: String, routineID: String, state: State, winChance: Int,
                yourStake: Int, rookStake: Int, expiresAt: Date, sets: [Set], receipt: Receipt?, terms: Terms? = nil, rivalName: String? = nil) {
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
        self.rivalName = rivalName
        self.terms = terms
    }
}

extension RookWager {
    /// The price is meant to favour whoever takes the wager (Ollie, 2 January 2027): a win pays more than the odds
    /// ask, so that staking beats never staking. Never even it out. What makes a loss hurt is how much is staked.
    public struct Terms: Codable, Equatable, Sendable {
        /// Forty Kinetics, at the most that one size risks.
        public static let largest = 10

        public let baseline: Int
        public let baseWin: Int
        public let risk: Int
        public let chance: Int
        /// How many times the smallest wager at these odds. Absent for one, as it is on every wager from before version 80.
        private let scale: Int?

        /// Whole percent, conditional on a decisive match. Use the best
        /// supported risk tier without rounding a marginal offer upwards.
        public init?(baseline: Int, chance: Int, size: Int = 1) {
            guard (1...10_000_000).contains(baseline), (20...70).contains(chance), (1...Self.largest).contains(size) else { return nil }
            self.baseline = baseline
            self.chance = chance
            scale = size == 1 ? nil : size
            risk = min(4, chance / 10) * size
            // p * (win + risk) >= 1.1 * risk
            baseWin = max(risk + 1, (110 * risk + chance - 1) / chance - risk)
        }

        public var size: Int { scale ?? 1 }
        /// For 5% more than last time. It is twice as much for 10%.
        public var bonus: Int { size }
        public var reserve: Int { baseWin + 2 * bonus }
        public var fivePercent: Int { (105 * baseline + 99) / 100 }
        public var tenPercent: Int { (110 * baseline + 99) / 100 }

        public func transfer(you: Int, rook: Int) -> Int {
            guard you > rook else { return you == rook ? 0 : -risk }
            return baseWin + (you >= tenPercent ? 2 * bonus : you >= fivePercent ? bonus : 0)
        }

        /// The largest wager at these odds that stakes no more than a quarter of what you hold and that Rook can pay.
        /// Both purses are in thousandths. The smallest wager is offered to anybody who can cover it.
        public func raised(yours: Int64, rooks: Int64) -> Self {
            let coin = Kinetics.thousandthsPerCoin
            return (1...Self.largest).reversed().lazy.compactMap { Self(baseline: baseline, chance: chance, size: $0) }
                .first { Int64($0.risk) * coin * 4 <= yours && Int64($0.reserve) * coin <= rooks } ?? self
        }
    }

    public var validTerms: Terms? {
        guard let terms, terms == Terms(baseline: terms.baseline, chance: winChance, size: terms.size),
              terms.risk == yourStake, terms.reserve == rookStake else { return nil }
        return terms
    }
}

/// One Normal die per locked set. Only the persistence snapshot stores these
/// faces. Never give the client the roll, even on recovery, before settlement.
public struct RookDice: Codable, Sendable {
    let dice: [[Int]]
    // Older contracts froze only scores. Their missing lift evidence stays absent.
    private var facesBySet: [[RookLift]]?
    public private(set) var terms: RookWager.Terms

    public init?(baseline: [RookWager.Set], figures: TrainFiguresPayload, at now: Date, conservativeXP: Int? = nil) {
        guard (2...24).contains(baseline.count), let scorer = LiveWorkoutScorer(figures) else { return nil }
        var dice: [[Int]] = []
        var lifts: [[RookLift]] = []
        var total = 0
        for slot in baseline {
            let id = slot.templateID
            guard let lift = slot.lift,
                  let known = figures.exercises.first(where: { $0.templateID == id }),
                  let date = known.lastDoneAt, (0...2_419_200).contains(now.timeIntervalSince(date)),
                  let best = known.rollingBest, best.exerciseID == id,
                  let strength = try? LiftingXP.estimatedOneRepMax(weightKilograms: lift.kilograms,
                                                                  repetitions: Double(lift.reps)),
                  strength >= 0.85 * best.peak, strength <= best.peak * 1.01 else { return nil }
            let last = LoggedSet(kind: "normal", weightKilograms: lift.kilograms, repetitions: lift.reps)
            guard let xp = try? scorer.rivalXP([(id, last)]), xp > 0 else { return nil }
            total += xp
            let draws = RivalMatch.faces(id: id, last: lift, scorer: scorer)
            lifts.append(draws.map(\.lift))
            let faces = draws.map(\.xp)
            guard faces.count >= 4, let low = faces.first, let high = faces.last,
                  low < xp, xp < high else { return nil }
            dice.append(faces)
        }
        let floor = conservativeXP ?? total
        guard floor > 0, floor <= total,
              let chance = Self.decisivePercent(dice, baseline: floor),
              let terms = RookWager.Terms(baseline: total, chance: chance) else { return nil }
        self.dice = dice
        facesBySet = lifts
        self.terms = terms
    }

    /// Before it is offered, and never after: the dice and their odds stay as they are.
    public mutating func raise(yours: Int64, rooks: Int64) { terms = terms.raised(yours: yours, rooks: rooks) }

    /// Convolve all possible totals. Round positive mass down throughout,
    /// including the draw mass removed from the denominator. Bound server
    /// work even on unusually large or fragmented XP distributions.
    static func decisivePercent(_ dice: [[Int]], baseline: Int) -> Int? {
        var totals = [0: 1.0]
        for faces in dice {
            let n = faces.count
            guard n > 0, totals.count <= 4096 else { return nil }
            // Of 4*n*n equally likely triples, 3*n keep the first face
            // at i and (i+1)^2 - i^2 have maximum i for the fourth selector.
            let ordered = totals.sorted { $0.key < $1.key }
            var next: [Int: Double] = [:]
            for (i, xp) in faces.enumerated() {
                let weight = (Double(3*n + 2*i + 1) / Double(4*n*n)).nextDown
                for (sum, mass) in ordered {
                    let key = sum + xp
                    next[key] = (next[key, default: 0] + (weight * mass).nextDown).nextDown
                }
            }
            totals = next
        }
        let draws = totals[baseline, default: 0]
        guard draws < 0.25 else { return nil }
        let wins = totals.keys.sorted().filter { $0 < baseline }.reduce(0.0) { ($0 + totals[$1]!).nextDown }
        return Int(((wins * 100).nextDown / (1 - draws).nextUp).nextDown)
    }

    public func draw<R: RandomNumberGenerator>(using random: inout R) -> Int {
        performance(using: &random).xp
    }

    /// Preserve the exact lifts producing the paid result. A later career
    /// settlement uses the same work with the athlete's own scoring inputs.
    public func performance<R: RandomNumberGenerator>(using random: inout R) -> (xp: Int, lifts: [RookLift]?) {
        var score = 0
        var performed: [RookLift] = []
        for (index, die) in dice.enumerated() {
            let first = Int.random(in: die.indices, using: &random)
            let second = Int.random(in: die.indices, using: &random)
            let selector = Int.random(in: 0..<4, using: &random)
            let face = RivalMatch.normalIndex(first, second, selector)
            score += die[face]
            if let facesBySet, facesBySet.indices.contains(index), facesBySet[index].indices.contains(face) {
                performed.append(facesBySet[index][face])
            }
        }
        return (score, performed.count == dice.count ? performed : nil)
    }
}
