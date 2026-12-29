import Foundation

/// One reason a session paid more XP than its own, as every screen that shows
/// the XP names it: "Comeback bonus", "2× XP". The apps work these out from
/// what a payload already carries, so none of them is sent.
///
/// A comeback's line never says how long the gap was or when it began.
public struct SessionBonus: Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case weekend, comeback

        public var name: String {
            switch self {
            case .weekend: "Bonus weekend"
            case .comeback: "Comeback bonus"
            }
        }
    }

    public let kind: Kind
    public let multiplier: Double

    public var id: Kind { kind }
    public var name: String { kind.name }
    public var figure: String { "\(DiaryFormat.trimmed(multiplier, maximumDecimals: 3))× XP" }

    /// In the order the sum behind an activity's XP takes them, the weekend first.
    public static func earned(weekend: BonusWeekend?, comeback: Comeback?) -> [SessionBonus] {
        var bonuses: [SessionBonus] = []
        if weekend != nil { bonuses.append(SessionBonus(kind: .weekend, multiplier: BonusWeekend.multiplier)) }
        if let comeback { bonuses.append(SessionBonus(kind: .comeback, multiplier: comeback.multiplier)) }
        return bonuses
    }
}

extension WorkoutOutcomePayload {
    public var bonuses: [SessionBonus] { SessionBonus.earned(weekend: bonusWeekend, comeback: comeback) }
}

extension WorkoutSummaryPayload {
    public var bonuses: [SessionBonus] { SessionBonus.earned(weekend: bonusWeekend, comeback: comeback) }
}

extension WorkoutDetailPayload {
    /// None on an activity's own page, where its receipt names them.
    public var bonuses: [SessionBonus] {
        activity == nil ? SessionBonus.earned(weekend: bonusWeekend, comeback: comeback) : []
    }
}

extension ActivityReceiptPayload {
    public var bonuses: [SessionBonus] { SessionBonus.earned(weekend: bonusWeekend, comeback: comeback) }
}
