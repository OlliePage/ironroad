import Foundation

/// Fixed-rate forging. XP remains credited to skills; this is a second output.
public enum Kinetics {
    public static let omitFromOutcomeEncoding = CodingUserInfoKey(rawValue: "ironroad.omitKinetics")!
    public static let xpPerCoin = 4_000
    public static let unitsPerXP: Int64 = 1_000
    public static let unitsPerCoin: Int64 = 4_000_000
    /// Prices and spending are whole thousandths of a Kinetic.
    public static let thousandthsPerCoin: Int64 = 1_000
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

    /// `bankedUnits` is everything ever forged and still standing, spent or
    /// not: a purchase must never reach it, or the next workout could not forge.
    /// `ledgerThousandths` is what sales added less what purchases took, and
    /// moves only the balance the receipt reports.
    public static func forge(xp: Double, bankedUnits: Int64, ledgerThousandths: Int64 = 0) throws -> KineticsForgeReceipt {
        guard bankedUnits >= 0 else { throw Error.invalidXP }
        let earned = try units(forXP: xp)
        let (total, overflow) = bankedUnits.addingReportingOverflow(earned)
        guard !overflow else { throw Error.overflow }
        let forged = total / unitsPerCoin - bankedUnits / unitsPerCoin
        // Installed apps, and the table, refuse a balance below what was forged.
        let left = wallet(bankedUnits: total, ledgerThousandths: ledgerThousandths).balance
        return KineticsForgeReceipt(eligibleUnits: earned, forged: forged,
            remainderBefore: bankedUnits % unitsPerCoin,
            remainderAfter: total % unitsPerCoin, balanceAfter: max(forged, left))
    }

    /// What is left to spend. Below zero once a correction takes back coins
    /// that were already spent; nothing can be bought until it is made up.
    public static func balanceThousandths(bankedUnits: Int64, ledgerThousandths: Int64) -> Int64 {
        bankedUnits / unitsPerCoin * thousandthsPerCoin + ledgerThousandths
    }

    /// The balance as a player sees it: never below zero, because installed
    /// phones and Watches refuse the whole skills page over a negative wallet.
    /// What it is short by goes beside that, for the apps that show it.
    public static func wallet(bankedUnits: Int64, ledgerThousandths: Int64) -> KineticsWallet {
        let balance = balanceThousandths(bankedUnits: bankedUnits, ledgerThousandths: ledgerThousandths), left = max(0, balance)
        return KineticsWallet(balance: left / thousandthsPerCoin, remainderUnits: bankedUnits % unitsPerCoin,
                              thousandths: left % thousandthsPerCoin == 0 ? nil : left, shortThousandths: balance < 0 ? -balance : nil)
    }
}

public struct KineticsWallet: Codable, Sendable, Equatable {
    /// Whole Kinetics left to spend, rounded down.
    public let balance: Int64
    /// How far the next one is towards being forged.
    public let remainderUnits: Int64
    /// The whole balance in thousandths, sent only when it is not a whole
    /// number of Kinetics: selling a loaf leaves a quarter.
    public let thousandths: Int64?
    /// How far the purse is below nothing, in thousandths. Nil while it is not.
    public let shortThousandths: Int64?
    public var balanceThousandths: Int64 {
        let (whole, overflowed) = balance.multipliedReportingOverflow(by: Kinetics.thousandthsPerCoin)
        return thousandths ?? (overflowed ? .max : whole)
    }
    /// Whole Kinetics with their sign, for a page with room for one number. It is
    /// rounded down, as `balance` is, so a purse that is a quarter short reads -1.
    public var standing: Int64 {
        shortThousandths.map { -($0 / Kinetics.thousandthsPerCoin + ($0 % Kinetics.thousandthsPerCoin == 0 ? 0 : 1)) } ?? balance
    }
    public var progressXP: Double { Double(remainderUnits) / Double(Kinetics.unitsPerXP) }
    public var wholeXP: Int { Kinetics.wholeXP(carried: progressXP) }
    public var progress: Double { Double(remainderUnits) / Double(Kinetics.unitsPerCoin) }
    public init(balance: Int64, remainderUnits: Int64, thousandths: Int64? = nil, shortThousandths: Int64? = nil) {
        self.balance = balance
        self.remainderUnits = remainderUnits
        self.thousandths = thousandths
        self.shortThousandths = shortThousandths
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
