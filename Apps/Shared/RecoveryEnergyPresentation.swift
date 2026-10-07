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

extension RecoveryEnergyLedgerEntry {
    var signedAppliedChange: String {
        appliedDelta.formatted(.number.sign(strategy: .always()))
    }

    var sourceDescription: String {
        if isDeepSleepBonus { return "Deep sleep bonus" }
        return switch kind {
        case .workout: "Workout"
        case .sleep: "Sleep"
        case .passiveRest: "Rest"
        }
    }
}

private enum EnergyReceiptCopy {
    static let provisionalExplanation =
        "No Energy reading yet, so you earned full XP. Ironroad checks it next time you open the app."

    static let registration: Void = {
        DisplayCopyRegistry.register(context: "energyReceipt") {
            let estimates = [0, 22, 80, 100].flatMap { balance -> [String] in
                let tier = RecoveryEnergyXPCalculator.tier(for: balance)
                let multiplier = RecoveryEnergyXPCalculator.multiplier(for: tier)
                let sample = RecoveryEnergyXPOutcomePayload(status: .applied,
                    preWorkoutBalance: balance, tier: tier, multiplier: multiplier,
                    formulaVersion: 1, baseXP: 452, awardedXP: multiplier.applying(to: 452),
                    finalizationPolicy: .energyEvidence, evidenceSource: "cachedSnapshot")
                return [sample.headline, sample.explanation, sample.historyHeadline, sample.historyExplanation]
            }
            return estimates + [EnergyExplainer.fullXPForNow, provisionalExplanation,
                "ORIGINAL RESULT · FULL XP", "No Energy reading was available, so you earned full XP."]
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

    var headline: String {
        _ = EnergyReceiptCopy.registration
        if hasEstimatedOrProvisionalEnergyReceipt, status == .neutralUnavailable {
            return EnergyExplainer.fullXPForNow
        }
        if finalizationPolicy == .immediateNeutral {
            if status == .pending { return "WORKOUT XP PROCESSING" }
            if status == .neutralUnavailable { return "WORKOUT XP RECORDED" }
        }
        return switch status {
        case .pending: "ENERGY XP PENDING"
        case .neutralUnavailable: "ENERGY UNAVAILABLE · BASE XP"
        case .applied:
            switch tier {
            case .freshLegs: "FRESH LEGS · 1.10× XP"
            case .normal: "NORMAL ENERGY · 1.00× XP"
            case .lowEnergy: "LOW ENERGY · 0.75× XP"
            case .exhausted: "EXHAUSTED · 0.25× XP"
            case nil: "ENERGY XP"
            }
        }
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

    var explanation: String {
        _ = EnergyReceiptCopy.registration
        if hasEstimatedOrProvisionalEnergyReceipt, status == .neutralUnavailable {
            return EnergyReceiptCopy.provisionalExplanation
        }
        if finalizationPolicy == .immediateNeutral {
            if status == .pending { return "Your workout is being processed." }
            if status == .neutralUnavailable { return "XP was added when this workout arrived." }
        }
        switch status {
        case .pending:
            return "Base XP is safe while the iPhone verifies pre-workout Energy."
        case .neutralUnavailable:
            return "Recovery details were incomplete, so no bonus or reduction was applied."
        case .applied:
            let balance = preWorkoutBalance ?? 0
            let startedAt = hasEstimatedOrProvisionalEnergyReceipt ? "about \(balance)" : "\(balance)"
            let receipt = "Started at \(startedAt)/100 Energy · \(XPFormat.whole(baseXP)) → \(XPFormat.whole(awardedXP)) XP"
            return hasEstimatedOrProvisionalEnergyReceipt
                ? receipt + ". Checked next time you open Ironroad."
                : receipt
        }
    }

    /// History describes the immutable original, never the next phone action.
    /// A server check can still be open; its presence is not confirmation.
    var historyHeadline: String {
        _ = EnergyReceiptCopy.registration
        guard hasEstimatedOrProvisionalEnergyReceipt else { return headline }
        return status == .neutralUnavailable ? "ORIGINAL RESULT · FULL XP" : "ORIGINAL ENERGY ESTIMATE"
    }
    var historyExplanation: String {
        _ = EnergyReceiptCopy.registration
        guard hasEstimatedOrProvisionalEnergyReceipt else { return explanation }
        if status == .neutralUnavailable { return "No Energy reading was available, so you earned full XP." }
        return "Started at about \(preWorkoutBalance ?? 0)/100 Energy · \(XPFormat.whole(baseXP)) → \(XPFormat.whole(awardedXP)) XP"
    }

    var pendingHistoryExplanation: String? {
        guard status == .pending else { return nil }
        return finalizationPolicy == .immediateNeutral
            ? "Your workout is being processed."
            : "Base XP is recorded while Energy finalisation is pending."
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
            refreshedAt: Date = now
        ) -> RecoveryEnergyDeviceSnapshot {
            let projection: RecoveryEnergySnapshot
            do {
                projection = try RecoveryEnergyLedger.replay(events)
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

    static func howItWorks(policy: WorkoutXPFinalizationPolicy?, canWrite: Bool = true) -> String {
        if policy == .energyEvidence && !canWrite {
            return "Every workout earns full XP for now. " + connectionRequired
        }
        return switch policy {
        case .immediateNeutral:
            "Energy is your recovery reserve. Workouts spend it; rest and sleep restore it. Energy bonuses are switched off, so every workout earns full XP. Energy never blocks a workout."
        case .energyEvidence:
            evidenceParagraph
        case .none:
            "When Energy bonuses are on: " + evidenceParagraph
        }
    }

    static let evidenceParagraph =
        "Completed workouts spend Energy. Every three complete hours restores one point, and connected Apple Health sleep can restore more from duration and continuity. A canonical night with at least 1h 30m of automatic Deep sleep earns a separate top-up of about 10% of that night’s recovery (for example, +27 then +3). Start at 100 for 1.10× Fresh legs XP; 30–99 earns full XP; 10–29 earns 0.75×; and below 10 earns 0.25×. Energy never blocks a workout."
}

/// One sign rule for checks and ordinary signed history adjustments.
enum EnergyHistoryDirection: Equatable { case increase, decrease, unchanged }

extension RecoveryEnergyCheckPayload {
    var historyDirection: EnergyHistoryDirection {
        xpChange > 0 ? .increase : xpChange < 0 ? .decrease : .unchanged
    }
    var historyLine: String {
        _ = EnergyHistoryPresentation.registration
        return "Energy check · \(historyComparison) · \(EnergyHistoryPresentation.signedXP(xpChange)) XP"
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
    static func signedXP(_ xp: Double) -> String {
        if xp > 0 { return "+\(XPFormat.whole(xp))" }
        if xp < 0 { return "−\(XPFormat.whole(abs(xp)))" }
        return "0"
    }
    static func colour(_ xp: Double) -> Color {
        xp > 0 ? IronroadStyle.progress : xp < 0 ? IronroadStyle.decayText : IronroadStyle.muted
    }
}
