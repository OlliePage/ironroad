import Foundation

/// The forge as the player watches it: one blow for each skill, and what each
/// blow adds to the channel that fills to make a coin. It only shares out what
/// the receipt already settled, so its coins always come to `receipt.forged`.
public struct ForgeBlow: Equatable, Sendable {
    /// One run of metal along the channel, in the units a Kinetic is made of.
    public struct Fill: Equatable, Sendable {
        public let from: Int64
        public let to: Int64
        /// Coins made as this run ends. More than one when a great many are made
        /// and each run along the channel has to stand for several.
        public let coins: Int64
    }

    /// Which of the workout's awards this is; nil when it names no skill.
    public let award: Int?
    public let xp: Double
    /// How hard it hits, from 0 to 1. Four times the XP is twice the blow.
    public let strength: Double
    public let fills: [Fill]
    public var coins: Int64 { fills.reduce(0) { $0 + $1.coins } }

    /// A skill with this much XP lands the fullest blow. A workout with a larger
    /// skill measures against that one instead, so its blows still differ.
    public static let fullBlowXP = 22_856.0
    /// No blow runs along the channel more often than this.
    static let mostFills = 12

    /// Smallest first, so the workout builds to its biggest skill.
    public static func blows(xp: [Double], receipt: KineticsForgeReceipt) -> [ForgeBlow] {
        guard receipt.eligibleUnits > 0 else { return [] }
        let trained = xp.enumerated().filter { $0.element.isFinite && $0.element > 0 }
            .sorted { ($0.element, $0.offset) < ($1.element, $1.offset) }
        let total = trained.reduce(0) { $0 + $1.element }
        guard let largest = trained.last?.element, total.isFinite else {
            let xp = Double(receipt.eligibleUnits) / Double(Kinetics.unitsPerXP)
            return [ForgeBlow(award: nil, xp: xp, strength: strength(xp, largest: xp),
                              fills: fills(from: receipt.remainderBefore, adding: receipt.eligibleUnits))]
        }
        var channel = receipt.remainderBefore, left = receipt.eligibleUnits
        return trained.enumerated().map { place, skill in
            // The last skill takes what is left, so rounding loses nothing.
            let share = place == trained.count - 1 ? left
                : min(left, Int64((skill.element / total * Double(receipt.eligibleUnits)).rounded(.down)))
            defer { left -= share; channel = (channel + share) % Kinetics.unitsPerCoin }
            return ForgeBlow(award: skill.offset, xp: skill.element, strength: strength(skill.element, largest: largest),
                             fills: fills(from: channel, adding: share))
        }
    }

    private static func strength(_ xp: Double, largest: Double) -> Double {
        (xp / max(fullBlowXP, largest)).squareRoot()
    }

    private static func fills(from start: Int64, adding units: Int64) -> [Fill] {
        let coin = Kinetics.unitsPerCoin, end = start + units, made = end / coin
        guard made > 0 else { return units > 0 ? [Fill(from: start, to: end, coins: 0)] : [] }
        let runs = min(made, Int64(mostFills))
        var fills = (0..<runs).map { run in
            Fill(from: run == 0 ? start : 0, to: coin, coins: made / runs + (run < made % runs ? 1 : 0))
        }
        if end % coin > 0 { fills.append(Fill(from: 0, to: end % coin, coins: 0)) }
        return fills
    }
}
