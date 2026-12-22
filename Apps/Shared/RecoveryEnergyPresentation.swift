import IronroadCore
import Foundation
import SwiftUI

extension SleepRecoveryConnectionState {
    var title: String {
        switch self {
        case .notEnabled: "Not enabled"
        case .unavailable: "Unavailable"
        case .enabledNoData: "Enabled — no sleep data yet"
        case .active: "Using Apple Health sleep"
        case .needsAttention: "Needs attention"
        }
    }

    var detail: String {
        switch self {
        case .notEnabled:
            "Apple Health sleep is optional. While it is off, Iron Road counts a standard 8-hour night each morning."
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

/// Shared, art-directed recovery marks extracted from the supplied concept
/// sheets. Keeping them in the asset catalogue makes every surface render the
/// same authored sprites instead of approximating them in code.
struct RecoveryEnergyBootIcon: View {
    var body: some View {
        Image("RecoveryEnergyBoot")
            .resizable()
            .renderingMode(.original)
            .interpolation(.none)
            .antialiased(false)
            .scaledToFit()
    }
}

struct RecoverySleepMoonIcon: View {
    var body: some View {
        Image("RecoverySleepMoon")
            .resizable()
            .renderingMode(.original)
            .interpolation(.none)
            .antialiased(false)
            .scaledToFit()
    }
}

struct RecoveryEnergySourceIcon: View {
    let kind: RecoveryEnergyEvent.Kind

    @ViewBuilder
    var body: some View {
        if kind == .sleep {
            RecoverySleepMoonIcon()
        } else {
            RecoveryEnergyBootIcon()
        }
    }
}

extension RecoveryEnergyBand {
    var colour: Color {
        switch self {
        case .energized: IronroadStyle.progress
        case .ready: IronroadStyle.levelUp
        case .recovering: IronroadStyle.lagging
        case .low: IronroadStyle.decay
        }
    }
}

/// How every Energy surface states a balance. Rules v2 lets Energy fall to
/// -25 (Ollie, 10 Oct 2026): debt shows as the negative number in the decay
/// colour. The house face has no U+2212, so its own hyphen is the minus sign.
/// `CountFormat.whole` drops the sign (it formats magnitudes), so Energy never
/// goes through it.
enum RecoveryEnergyBalanceDisplay {
    static func text(_ balance: Int) -> String { String(balance) }

    static func isDebt(_ balance: Int) -> Bool { balance < 0 }

    /// The ring shows reserves from 0 to 100; debt leaves it empty.
    static func ringFraction(_ balance: Int) -> Double {
        Double(min(max(balance, 0), 100)) / 100
    }

    static func colour(_ balance: Int, otherwise colour: Color) -> Color {
        isDebt(balance) ? IronroadStyle.decay : colour
    }
}

extension RecoveryEnergyLedgerEntry {
    var signedAppliedChange: String {
        appliedDelta.formatted(.number.sign(strategy: .always()))
    }

    var sourceDescription: String {
        if isDeepSleepBonus { return "Deep sleep bonus" }
        if isAssumedNight { return "Standard night" }
        return switch kind {
        case .workout: "Workout"
        case .sleep: "Sleep"
        case .passiveRest: "Rest"
        }
    }
}

private enum EnergyReceiptCopy {
    static let registration: Void = {
        DisplayCopyRegistry.register(context: "energyReceipt") {
            [1.10, 1.00, 0.75, 0.25].map { "\u{00D7}" + String(format: "%.2f", $0) }
                + ["\u{00D7}\u{2014}", EnergyExplainer.fullXPForNow]
        }
    }()
}

extension RecoveryEnergyXPOutcomePayload {
    /// A settled immediate award already has its XP total on Home. Keep
    /// processing, provisional evidence and actual Energy adjustments visible.
    var showsHomeEnergyContext: Bool {
        !(finalizationPolicy == .immediateNeutral && status == .neutralUnavailable)
    }

    /// Only recognised new evidence shapes receive the estimate wording.
    /// Absent or future sources keep the saved workout's existing explanation.
    var hasEstimatedOrProvisionalEnergyReceipt: Bool {
        guard finalizationPolicy == .energyEvidence else { return false }
        return (evidenceSource == "cachedSnapshot" && status == .applied)
            || (evidenceSource == "none" && status == .neutralUnavailable)
    }

    var colour: Color {
        switch tier {
        case .freshLegs: IronroadStyle.progress
        case .normal: IronroadStyle.cream
        case .lowEnergy: IronroadStyle.lagging
        case .exhausted: IronroadStyle.decay
        case nil: IronroadStyle.muted
        }
    }

    /// The whole Energy receipt on a workout: just the multiplier that applied.
    /// Pending Energy has no multiplier yet, so it shows a dash.
    var multiplierLabel: String {
        _ = EnergyReceiptCopy.registration
        return receiptCopy.multiplier
    }

    var multiplierColour: Color {
        if status == .pending { return IronroadStyle.muted }
        return tier == nil ? IronroadStyle.cream : colour
    }

    var pendingHistoryExplanation: String? {
        guard status == .pending else { return nil }
        return receiptCopy.explanation
    }
}

extension RecoveryEnergyXPTier {
    /// Uses the live policy when available, falling back to saved workouts.
    func nextWorkoutHeadline(policy: WorkoutXPFinalizationPolicy?, canWrite: Bool = true) -> String? {
        if policy == .energyEvidence && !canWrite { return EnergyExplainer.fullXPForNow }
        return switch policy {
        case .none: nil
        case .immediateNeutral: "NEXT WORKOUT · FULL XP"
        case .energyEvidence:
            switch self {
            case .freshLegs: "FRESH LEGS · 1.10× XP"
            case .normal: "NEXT WORKOUT · FULL XP"
            case .lowEnergy: "LOW ENERGY · 0.75× XP"
            case .exhausted: "EXHAUSTED · 0.25× XP"
            }
        }
    }

    var colour: Color {
        switch self {
        case .freshLegs: IronroadStyle.progress
        case .normal: IronroadStyle.cream
        case .lowEnergy: IronroadStyle.lagging
        case .exhausted: IronroadStyle.decay
        }
    }
}

#if DEBUG
    /// Deterministic, privacy-bounded snapshots shared by the iPhone and Watch
    /// preview matrices. Every fixture is built through the production ledger
    /// replay so boundary previews cannot silently pair a balance with the
    /// wrong band or an internally inconsistent history.
    enum RecoveryEnergyPreviewFixtures {
        static let now = Date(timeIntervalSince1970: 1_788_274_800)

        static let boundaryBalances = [0, 29, 30, 59, 60, 79, 80, 100]

        static let moonRestoration = snapshot(
            events: [
                event(
                    id: "preview:moon:workout",
                    kind: .workout,
                    offset: -10_800,
                    delta: -39,
                    title: "Upper Body"
                ),
                event(
                    id: "preview:moon:sleep",
                    kind: .sleep,
                    offset: -1_800,
                    delta: 27,
                    title: "Sleep recovery",
                    detail: "8h 04m asleep",
                    sleepDurationSeconds: 29_040
                )
            ],
            sleepState: .active
        )

        static let missingSleep = snapshot(
            balance: 59,
            sleepState: .enabledNoData
        )

        static let noHistory = snapshot(
            balance: 100,
            sleepState: .notEnabled
        )

        static let offlineSaved = snapshot(
            balance: 60,
            sleepState: .needsAttention,
            refreshedAt: now.addingTimeInterval(-21_600)
        )

        static let longWorkoutTitle = snapshot(
            events: [
                event(
                    id: "preview:long-title",
                    kind: .workout,
                    offset: -3_600,
                    delta: -21,
                    title: "Barbell Chest and Triceps Strength Session With Paused Repetitions"
                )
            ],
            sleepState: .active
        )

        /// Rules v2 Energy debt: a hard Lower Body session from 77 hits the
        /// -25 floor, then a short night and a six-hour tick bring it to -12.
        static let debt = snapshot(
            events: [
                event(id: "preview:debt:upper", kind: .workout, offset: -187_200, delta: -55, title: "Upper Body"),
                event(id: "preview:debt:sleep-1", kind: .sleep, offset: -151_200, delta: 31,
                      title: "Sleep recovery", detail: "8h 02m asleep", sleepDurationSeconds: 28_920),
                event(id: "preview:debt:passive", kind: .passiveRest, offset: -129_600, delta: 1,
                      title: "Passive recovery", detail: RecoveryEnergyRules.v2.passiveDetail),
                event(id: "preview:debt:lower", kind: .workout, offset: -97_200, delta: -106, title: "Lower Body"),
                event(id: "preview:debt:sleep-2", kind: .sleep, offset: -64_800, delta: 12,
                      title: "Sleep recovery", detail: "4h 01m asleep", sleepDurationSeconds: 14_460),
                event(id: "preview:debt:passive-2", kind: .passiveRest, offset: -43_200, delta: 1,
                      title: "Passive recovery", detail: RecoveryEnergyRules.v2.passiveDetail)
            ],
            sleepState: .active,
            schedule: RecoveryEnergyRulesSchedule(epochs: [
                .init(schemaVersion: 2, effectiveFrom: now.addingTimeInterval(-30 * 86_400))
            ])
        )

        static func boundary(_ balance: Int) -> RecoveryEnergyDeviceSnapshot {
            snapshot(balance: balance, sleepState: .active)
        }

        static func snapshot(
            balance: Int,
            sleepState: SleepRecoveryConnectionState,
            refreshedAt: Date = now
        ) -> RecoveryEnergyDeviceSnapshot {
            precondition((0...100).contains(balance))
            let events: [RecoveryEnergyEvent] = balance == 100 ? [] : [
                event(
                    id: "preview:boundary:\(balance)",
                    kind: .workout,
                    offset: -3_600,
                    delta: balance - 100,
                    title: "Boundary workout"
                )
            ]
            return snapshot(
                events: events,
                sleepState: sleepState,
                refreshedAt: refreshedAt
            )
        }

        private static func snapshot(
            events: [RecoveryEnergyEvent],
            sleepState: SleepRecoveryConnectionState,
            refreshedAt: Date = now,
            schedule: RecoveryEnergyRulesSchedule = .v1Only
        ) -> RecoveryEnergyDeviceSnapshot {
            let projection: RecoveryEnergySnapshot
            do {
                projection = try RecoveryEnergyLedger.replay(events, schedule: schedule)
            } catch {
                preconditionFailure("Invalid Energy preview fixture: \(error)")
            }
            let replica = RecoveryEnergyDeviceSnapshot(
                storeInstanceID: "preview-energy",
                revision: Int64(1 + projection.entries.count),
                balance: projection.balance,
                band: projection.band,
                entries: projection.entries,
                sleepState: sleepState,
                refreshedAt: refreshedAt
            )
            do {
                return try replica.validated()
            } catch {
                preconditionFailure("Invalid Energy preview replica: \(error)")
            }
        }

        private static func event(
            id: String,
            kind: RecoveryEnergyEvent.Kind,
            offset: TimeInterval,
            delta: Int,
            title: String,
            detail: String? = nil,
            sleepDurationSeconds: Int? = nil
        ) -> RecoveryEnergyEvent {
            RecoveryEnergyEvent(
                id: id,
                kind: kind,
                effectiveAt: now.addingTimeInterval(offset),
                requestedDelta: delta,
                title: title,
                detail: detail,
                sleepDurationSeconds: sleepDurationSeconds
            )
        }
    }
#endif

enum EnergyExplainer {
    static let fullXPForNow = "FULL XP FOR NOW"
    static let connectionRequired = "Connect fully in Settings → Connection to use Energy."

    static func effectivePolicy(live: WorkoutXPFinalizationPolicy?,
                                workouts: [WorkoutSummaryPayload]) -> WorkoutXPFinalizationPolicy? {
        live ?? newestSavedPolicy(in: workouts)
    }

    static func forecastHeadline(balance: Int, published: WorkoutXPPolicyPayload?,
                                 fallback: WorkoutXPFinalizationPolicy?, canWrite: Bool) -> String? {
        let table = published.flatMap { $0.isValid ? $0 : nil }
            ?? fallback.map { WorkoutXPPolicyPayload.published(policy: $0) }
        return table?.forecastHeadline(balance: balance, canWrite: canWrite)
    }

    static func registerDisplayCopy() {
        DisplayCopyRegistry.register(context: "energyForecast") {
            [fullXPForNow, connectionRequired, evidenceParagraph]
        }
    }

    /// The policy saved on the newest workout that carries one, from a list
    /// ordered newest first. Health-only entries and older cached rows have
    /// no Energy outcome and are passed over rather than read as "none".
    static func newestSavedPolicy(in workouts: [WorkoutSummaryPayload]) -> WorkoutXPFinalizationPolicy? {
        workouts.lazy.compactMap { $0.recoveryEnergyXP?.finalizationPolicy }.first
    }

    static func howItWorks(policy: WorkoutXPFinalizationPolicy?, canWrite: Bool = true,
                           publishedPolicy: WorkoutXPPolicyPayload? = nil) -> String {
        let policy = publishedPolicy?.finalizationPolicy ?? policy
        if policy == .energyEvidence && !canWrite {
            return "Every workout earns full XP for now. " + connectionRequired
        }
        return switch policy {
        case .immediateNeutral:
            "Energy is your recovery reserve. Workouts spend it; rest and sleep restore it. Energy bonuses are switched off, so every workout earns full XP. Energy never blocks a workout."
        case .energyEvidence:
            recoveryParagraph + " " + (publishedPolicy?.multiplierExplanation
                ?? WorkoutXPPolicyPayload.published(policy: .energyEvidence).multiplierExplanation!)
                + " Energy never blocks a workout."
        case .none:
            "When Energy bonuses are on: " + evidenceParagraph
        }
    }

    static var evidenceParagraph: String {
        recoveryParagraph + " " + WorkoutXPPolicyPayload.published(policy: .energyEvidence).multiplierExplanation!
            + " Energy never blocks a workout."
    }

    static let recoveryParagraph =
        "Completed workouts spend Energy: 8 to 35 points, depending on how long the session lasts. Several long days without rest can take Energy below zero, down to -25. Every three complete hours restores one point, and connected Apple Health sleep can restore more from duration and continuity. With Sleep recovery off, a standard 8-hour night (+24) counts each morning. A canonical night with at least 1h 30m of automatic Deep sleep earns a separate top-up of about 10% of that night’s recovery (for example, +27 then +3)."
}

/// One sign rule for checks and ordinary signed history adjustments.
enum EnergyHistoryDirection: Equatable { case increase, decrease, unchanged }

extension RecoveryEnergyCheckPayload {
    var historyDirection: EnergyHistoryDirection {
        xpChange > 0 ? .increase : xpChange < 0 ? .decrease : .unchanged
    }
    var historyLine: String {
        _ = EnergyHistoryPresentation.registration
        // The rules correction already says what it is, so it skips the prefix.
        let lead = source == "rulesRevision" ? "" : "Energy check · "
        return "\(lead)\(historyComparison) · \(EnergyHistoryPresentation.signedXP(xpChange)) XP"
            + (levelKept ? " · level kept" : "")
    }
    var historyColour: Color { EnergyHistoryPresentation.colour(xpChange) }
}

enum EnergyHistoryPresentation {
    static let registration: Void = {
        DisplayCopyRegistry.register(context: "energyHistory") {
            let samples = [
                RecoveryEnergyCheckPayload(id: "up", checkedAt: .distantPast, source: "phoneAttestation", fromTier: .lowEnergy,
                    toTier: .normal, fromBalance: 22, toBalance: 48, xpChange: 113, levelKept: false),
                RecoveryEnergyCheckPayload(id: "down", checkedAt: .distantPast, source: "phoneAttestation", fromTier: .normal,
                    toTier: .exhausted, fromBalance: 44, fromProvisional: false, toBalance: 7, xpChange: -186, levelKept: true),
                RecoveryEnergyCheckPayload(id: "zero", checkedAt: .distantPast, source: "phoneAttestation", fromTier: nil,
                    toTier: .exhausted, toBalance: 7, xpChange: 0, levelKept: true)
            ]
            return samples.map(\.historyLine) + ["Includes related activity and later progression changes.",
                "This entry was removed. Its original result is preserved here.", "Original result · removed",
                "Original bonus XP", "Energy verified", "Saved balance change", "Muscle memory · +10 XP",
                "Progression adjustment · −10 XP", "Award adjustment · +10 XP", "Decay adjustment · −10 XP",
                "Balance adjustment", "LOAD OLDER HISTORY", "LOADING…", "Older history could not be loaded. Try again."]
        }
    }()
    static func signedXP(_ xp: Double) -> String { XPFormat.signed(xp) }
    /// Follows the figure as written, so "0" is never shown as a loss.
    static func colour(_ xp: Double) -> Color {
        let shown = xp.rounded(.toNearestOrEven)
        return shown > 0 ? IronroadStyle.progress : shown < 0 ? IronroadStyle.decayText : IronroadStyle.muted
    }
}
