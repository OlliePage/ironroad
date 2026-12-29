import Foundation

/// Fixed-rate forging. XP remains credited to skills; this is a second output.
public enum Kinetics {
    public static let omitFromOutcomeEncoding = CodingUserInfoKey(rawValue: "ironroad.omitKinetics")!
    public static let xpPerCoin = 4_000
    public static let unitsPerXP: Int64 = 1_000
    public static let unitsPerCoin: Int64 = 4_000_000
    public enum Error: Swift.Error { case invalidXP, overflow, invalidReceipt }

    /// Round once per workout, never once per skill. Integer carry avoids drift.
    public static func units(forXP xp: Double) throws -> Int64 {
        let units = (xp * Double(unitsPerXP)).rounded(.down)
        guard xp.isFinite, xp >= 0, units < Double(Int64.max) else { throw Error.invalidXP }
        return Int64(units)
    }

    /// What is carried towards the next Kinetic, as every page writes it: rounded as all XP
    /// is, so that it agrees with the XP beside it, and never the whole of one not made yet.
    public static func wholeXP(carried xp: Double) -> Int {
        Int(min(Double(xpPerCoin - 1), max(0, xp).rounded(.toNearestOrEven)))
    }

    public static func forge(xp: Double, bankedUnits: Int64) throws -> KineticsForgeReceipt {
        guard bankedUnits >= 0 else { throw Error.invalidXP }
        let earned = try units(forXP: xp)
        let (total, overflow) = bankedUnits.addingReportingOverflow(earned)
        guard !overflow else { throw Error.overflow }
        return KineticsForgeReceipt(eligibleUnits: earned,
            forged: total / unitsPerCoin - bankedUnits / unitsPerCoin,
            remainderBefore: bankedUnits % unitsPerCoin,
            remainderAfter: total % unitsPerCoin, balanceAfter: total / unitsPerCoin)
    }
}

public struct KineticsWallet: Codable, Sendable, Equatable {
    public let balance: Int64
    public let remainderUnits: Int64
    public var progressXP: Double { Double(remainderUnits) / Double(Kinetics.unitsPerXP) }
    public var wholeXP: Int { Kinetics.wholeXP(carried: progressXP) }
    public var progress: Double { Double(remainderUnits) / Double(Kinetics.unitsPerCoin) }
    public init(balance: Int64, remainderUnits: Int64) {
        self.balance = balance
        self.remainderUnits = remainderUnits
    }
}

/// Immutable workout reward, even after a later correction adjusts the wallet.
public struct KineticsForgeReceipt: Codable, Sendable, Equatable {
    public let eligibleUnits: Int64
    public let forged: Int64
    public let remainderBefore: Int64
    public let remainderAfter: Int64
    public let balanceAfter: Int64
    public var walletAfter: KineticsWallet { .init(balance: balanceAfter, remainderUnits: remainderAfter) }
    public init(eligibleUnits: Int64, forged: Int64, remainderBefore: Int64,
                remainderAfter: Int64, balanceAfter: Int64) {
        self.eligibleUnits = eligibleUnits
        self.forged = forged
        self.remainderBefore = remainderBefore
        self.remainderAfter = remainderAfter
        self.balanceAfter = balanceAfter
    }
    public func validate() throws {
        let (total, overflow) = eligibleUnits.addingReportingOverflow(remainderBefore)
        guard !overflow, eligibleUnits >= 0, forged >= 0, balanceAfter >= forged,
              (0..<Kinetics.unitsPerCoin).contains(remainderBefore),
              (0..<Kinetics.unitsPerCoin).contains(remainderAfter),
              total / Kinetics.unitsPerCoin == forged,
              total % Kinetics.unitsPerCoin == remainderAfter else { throw Kinetics.Error.invalidReceipt }
    }
}
