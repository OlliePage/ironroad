import Foundation
import IronroadCore

/// The fixed words the Energy card, detail screen and Watch detail show, held
/// here so the app-wide speech rule (`DisplayCopyPolicy`) is checked against
/// them. "Workout" and "session" are banned there, so the screen says
/// "activity" (Ollie, 2026-09-24: reword rather than exempt). The views' own
/// string literals are scanned by `EnergyCopyTests` as well, so a new sentence
/// typed into a view cannot bring the word back.
public enum EnergyCopy {
    /// The badge under the balance.
    public static func tierBadge(_ tier: RecoveryEnergyXPTier) -> String {
        switch tier {
        case .freshLegs: "FRESH LEGS · 1.10× XP"
        case .normal: "NEXT ACTIVITY · FULL XP"
        case .lowEnergy: "LOW ENERGY · 0.75× XP"
        case .exhausted: "EXHAUSTED · 0.25× XP"
        }
    }

    /// The card's corner before any change has been recorded.
    public static let cardEmpty = "REST RESTORES\nACTIVITY SPENDS"
    public static let historyEmpty = "Completed activities, elapsed rest and connected sleep will appear here."
    public static let historyEmptySpoken = "No recent Energy changes. " + historyEmpty
    public static let watchHistoryEmpty = "Rest restores Energy. Activity spends it."
    public static let howItWorksHeading = "HOW ENERGY WORKS"
    public static let howItWorks = "Completed activities spend Energy. Every three complete hours restores one point, "
        + "and connected Apple Health sleep can restore more from duration and continuity. A canonical night "
        + "with at least 1h 30m of automatic Deep sleep earns a separate top-up of about 10% of that night’s "
        + "recovery (for example, +27 then +3). Start at 100 for 1.10× Fresh legs XP; 30–99 earns full XP; "
        + "10–29 earns 0.75×; and below 10 earns 0.25×. Energy never blocks an activity."

    public static var allDisplayStrings: [String] {
        RecoveryEnergyXPTier.allCases.map(tierBadge)
            + [cardEmpty, historyEmpty, historyEmptySpoken, watchHistoryEmpty, howItWorksHeading, howItWorks]
            + SleepRecoveryConnectionState.allStates.flatMap { [$0.title, $0.detail] }
    }

    /// The `fightCopy` precedent: `EnergyCopyTests` registers the table and
    /// checks every entry under the strict instruction tier.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "energyCopy") { allDisplayStrings }
    }
}

extension SleepRecoveryConnectionState {
    /// Every state, for the copy check; the Core enum is not `CaseIterable`.
    public static let allStates: [SleepRecoveryConnectionState] = [
        .notEnabled, .unavailable, .enabledNoData, .active, .needsAttention
    ]

    public var title: String {
        switch self {
        case .notEnabled: "Not enabled"
        case .unavailable: "Unavailable"
        case .enabledNoData: "Enabled — no sleep data yet"
        case .active: "Using Apple Health sleep"
        case .needsAttention: "Needs attention"
        }
    }

    public var detail: String {
        switch self {
        case .notEnabled:
            "Passive recovery still works. Apple Health sleep is optional."
        case .unavailable:
            "Apple Health is not available on this device. Passive recovery still works."
        case .enabledNoData:
            "No sleep contribution is available yet. This never reduces Energy or XP."
        case .active:
            "Sleep duration is reconciled on this iPhone and raw samples stay on-device."
        case .needsAttention:
            "Sleep could not be refreshed. Existing Energy and passive recovery are unchanged."
        }
    }
}
